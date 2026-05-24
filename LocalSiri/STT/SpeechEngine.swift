import Speech
import AVFoundation

enum SpeechEngineError: Error, LocalizedError {
    case formatUnavailable
    case conversionFailed
    case analyzerFailed(Error)

    var errorDescription: String? {
        switch self {
        case .formatUnavailable:   return "No compatible audio format found for speech recognition."
        case .conversionFailed:    return "Audio format conversion setup failed."
        case .analyzerFailed(let e): return "Speech analyzer error: \(e.localizedDescription)"
        }
    }
}

enum SpeechEvent: Sendable {
    case speechDetected
    case speechEnded
    case partialTranscript(String)
    case finalTranscript(String)
    case error(Error)
}

// Captures AVAudioConverter + format for use on nonisolated background tasks.
// AVAudioConverter is not Sendable but is safe for concurrent reads after setup.
private struct ConversionKit: @unchecked Sendable {
    let converter: AVAudioConverter?
    let targetFormat: AVAudioFormat

    func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return input }
        let ratio = targetFormat.sampleRate / input.format.sampleRate
        let frameCount = AVAudioFrameCount(Double(input.frameLength) * ratio)
        guard frameCount > 0,
              let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCount) else { return nil }
        var error: NSError?
        converter.convert(to: output, error: &error) { _, outStatus in
            outStatus.pointee = .haveData
            return input
        }
        return error == nil ? output : nil
    }
}

actor SpeechEngine {
    private let eventContinuation: AsyncStream<SpeechEvent>.Continuation
    let events: AsyncStream<SpeechEvent>

    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzerTask: Task<Void, Never>?
    private var transcribeTask: Task<Void, Never>?
    private var vadTask: Task<Void, Never>?
    private var feedTask: Task<Void, Never>?

    init() {
        var cont: AsyncStream<SpeechEvent>.Continuation!
        events = AsyncStream { cont = $0 }
        eventContinuation = cont
    }

    // MARK: - Start

    func start(ringBuffer: LockFreeRingBuffer, captureFormat: AVAudioFormat) async throws {
        let detector = SpeechDetector()
        let transcriber = SpeechTranscriber(locale: .current, preset: .progressiveTranscription)

        // Get the best audio format for these modules (async in macOS 26)
        let preferred = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [detector, transcriber])
            ?? AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!

        // Build conversion kit (may have no converter if formats already match)
        let rawConverter: AVAudioConverter?
        if captureFormat.sampleRate != preferred.sampleRate || captureFormat.channelCount != preferred.channelCount {
            guard let conv = AVAudioConverter(from: captureFormat, to: preferred) else {
                throw SpeechEngineError.conversionFailed
            }
            rawConverter = conv
        } else {
            rawConverter = nil
        }
        let convKit = ConversionKit(converter: rawConverter, targetFormat: preferred)

        let analyzer = SpeechAnalyzer(modules: [detector, transcriber])
        self.analyzer = analyzer

        let (inputSequence, inputCont) = AsyncStream<AnalyzerInput>.makeStream()
        self.inputContinuation = inputCont

        // Start analyzer (suspends until input stream ends)
        let evtCont = eventContinuation
        analyzerTask = Task.detached(priority: .userInitiated) {
            do {
                try await analyzer.start(inputSequence: inputSequence)
            } catch {
                evtCont.yield(.error(error))
            }
        }

        // Feed ring buffer → convert → input stream (no actor hop needed)
        feedTask = Task.detached(priority: .userInitiated) {
            for await hwBuffer in ringBuffer.makeStream() {
                guard !Task.isCancelled else { break }
                if let sttBuffer = convKit.convert(hwBuffer) {
                    inputCont.yield(AnalyzerInput(buffer: sttBuffer))
                }
            }
        }

        // VAD events from SpeechDetector
        vadTask = Task.detached(priority: .userInitiated) {
            var wasSpeaking = false
            do {
                for try await result in detector.results {
                    guard !Task.isCancelled else { break }
                    if result.speechDetected && !wasSpeaking {
                        wasSpeaking = true
                        evtCont.yield(.speechDetected)
                    } else if !result.speechDetected && result.isFinal && wasSpeaking {
                        wasSpeaking = false
                        evtCont.yield(.speechEnded)
                    }
                }
            } catch {
                evtCont.yield(.error(error))
            }
        }

        // Transcription results
        transcribeTask = Task.detached(priority: .userInitiated) {
            do {
                for try await result in transcriber.results {
                    guard !Task.isCancelled else { break }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    if result.isFinal {
                        evtCont.yield(.finalTranscript(text))
                    } else {
                        evtCont.yield(.partialTranscript(text))
                    }
                }
            } catch {
                evtCont.yield(.error(error))
            }
        }
    }

    // MARK: - Stop

    func stop() async {
        feedTask?.cancel()
        vadTask?.cancel()
        transcribeTask?.cancel()
        analyzerTask?.cancel()
        inputContinuation?.finish()
        await analyzer?.cancelAndFinishNow()
        analyzer = nil
    }
}

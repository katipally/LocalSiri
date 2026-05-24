import AVFoundation
import MLX
@preconcurrency import MLXAudioTTS
@preconcurrency import MLXAudioCore

// All available Kokoro-82M voices
enum KokoroVoice: String, CaseIterable, Sendable {
    // American English — Female
    case af_heart, af_sky, af_bella, af_sarah, af_nicole, af_jessica
    case af_alloy, af_aoede, af_kore, af_nova, af_river
    // American English — Male
    case am_adam, am_echo, am_eric, am_fenrir, am_liam, am_michael
    case am_onyx, am_orion, am_puck
    // British English — Female
    case bf_alice, bf_emma, bf_isabella, bf_lily
    // British English — Male
    case bm_daniel, bm_fable, bm_george, bm_lewis

    var displayName: String {
        let parts = rawValue.split(separator: "_")
        let accent: String
        switch String(parts.first ?? "") {
        case "af": accent = "American Female"
        case "am": accent = "American Male"
        case "bf": accent = "British Female"
        case "bm": accent = "British Male"
        default:   accent = "Unknown"
        }
        let name = parts.last.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? ""
        return "\(name) (\(accent))"
    }

    var accentGroup: String {
        rawValue.prefix(2) == "af" || rawValue.prefix(2) == "am"
            ? "American English" : "British English"
    }
}

enum KokoroError: Error, LocalizedError {
    case modelNotLoaded
    case synthesisFailure(Error)
    case bufferCreationFailed

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded:          return "Kokoro model is not loaded. Please complete setup."
        case .synthesisFailure(let e): return "TTS synthesis failed: \(e.localizedDescription)"
        case .bufferCreationFailed:    return "Failed to create audio buffer for TTS output."
        }
    }
}

actor KokoroEngine {
    // MARK: - AVAudioEngine (owned here to avoid Sendable crossing)
    private let avEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    static let kokoroSampleRate: Double = 24_000
    private let kokoroFormat = AVAudioFormat(
        standardFormatWithSampleRate: kokoroSampleRate,
        channels: 1
    )!

    private let pcmQueue = TTSQueue()
    private var isSchedulingBuffers = false
    // SpeechGenerationModel is not Sendable; the box is safe since the actor serializes all access.
    private struct ModelBox: @unchecked Sendable { let value: any SpeechGenerationModel }
    private var modelBox: ModelBox?
    private var model: (any SpeechGenerationModel)? { modelBox?.value }

    var selectedVoice: KokoroVoice = .af_heart

    // MARK: - Engine lifecycle

    func startEngine() throws {
        avEngine.attach(playerNode)
        avEngine.connect(playerNode, to: avEngine.mainMixerNode, format: kokoroFormat)
        try avEngine.start()
    }

    func stopEngine() {
        playerNode.stop()
        avEngine.stop()
    }

    func pauseEngine() {
        avEngine.pause()
    }

    func resumeEngine() throws {
        avEngine.prepare()
        try avEngine.start()
    }

    // Download (or find cached) model, load weights, warmup Metal shaders.
    func loadAndWarmup(progressHandler: @escaping @Sendable (Double) -> Void) async throws {
        progressHandler(0.1)
        // Downloads to ~/Library/Caches/huggingface on first run (~250MB bf16)
        let loaded = try await TTS.loadModel(modelRepo: "mlx-community/Kokoro-82M-bf16")
        modelBox = ModelBox(value: loaded)
        progressHandler(0.8)
        // Warmup: first inference triggers Metal shader compilation (~2–3s one-time cost)
        _ = try? await loaded.generate(
            text: "Hello.", voice: KokoroVoice.af_heart.rawValue,
            refAudio: nil, refText: nil, language: "en-us",
            generationParameters: loaded.defaultGenerationParameters
        )
        progressHandler(1.0)
    }

    func isModelLoaded() -> Bool { model != nil }

    // MARK: - Synthesis + Playback

    // Synthesizes one sentence and enqueues its PCM buffer for gapless playback.
    func enqueueSentence(_ text: String) async throws {
        guard let model else { throw KokoroError.modelNotLoaded }
        do {
            let stream = model.generateStream(
                text: text,
                voice: selectedVoice.rawValue,
                refAudio: nil,
                refText: nil,
                language: selectedVoice.rawValue.hasPrefix("b") ? "en-gb" : "en-us",
                generationParameters: model.defaultGenerationParameters
            )
            for try await generation in stream {
                if case .audio(let mlxAudio) = generation {
                    let buffer = try mlxArrayToPCMBuffer(mlxAudio)
                    pcmQueue.enqueue(buffer)
                    scheduleNextIfNeeded()
                    break
                }
            }
        } catch {
            throw KokoroError.synthesisFailure(error)
        }
    }

    // Preview a voice without interrupting ongoing conversation.
    func previewVoice(_ voice: KokoroVoice) async throws {
        guard let model else { throw KokoroError.modelNotLoaded }
        let previewText = "Hi, I'm \(voice.displayName.components(separatedBy: " ").first ?? "your assistant")."
        let stream = model.generateStream(
            text: previewText,
            voice: voice.rawValue,
            refAudio: nil,
            refText: nil,
            language: voice.rawValue.hasPrefix("b") ? "en-gb" : "en-us",
            generationParameters: model.defaultGenerationParameters
        )
        do {
            for try await generation in stream {
                if case .audio(let mlxAudio) = generation {
                    let buffer = try mlxArrayToPCMBuffer(mlxAudio)
                    pcmQueue.enqueue(buffer)
                    scheduleNextIfNeeded()
                    break
                }
            }
        } catch {
            throw KokoroError.synthesisFailure(error)
        }
    }

    // Barge-in: immediate stop + clear queue.
    func stop() {
        pcmQueue.clear()
        playerNode.stop()
        isSchedulingBuffers = false
    }

    var isPlaying: Bool { playerNode.isPlaying }

    // MARK: - Gapless buffer chain (.dataPlayedBack keeps audio seamless)

    private func scheduleNextIfNeeded() {
        guard !pcmQueue.isEmpty, !isSchedulingBuffers else { return }
        isSchedulingBuffers = true
        scheduleNextBuffer()
    }

    private func scheduleNextBuffer() {
        guard let buffer = pcmQueue.dequeue() else {
            isSchedulingBuffers = false
            return
        }
        playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { await self?.onBufferConsumed() }
        }
        if !playerNode.isPlaying { playerNode.play() }
    }

    private func onBufferConsumed() {
        scheduleNextBuffer()
    }

    // MARK: - MLXArray → AVAudioPCMBuffer conversion

    private func mlxArrayToPCMBuffer(_ audio: MLXArray) throws -> AVAudioPCMBuffer {
        let samples = audio.asArray(Float.self)
        let frameCount = AVAudioFrameCount(samples.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: kokoroFormat, frameCapacity: frameCount) else {
            throw KokoroError.bufferCreationFailed
        }
        buffer.frameLength = frameCount
        if let channelData = buffer.floatChannelData {
            for i in 0..<samples.count {
                channelData[0][i] = samples[i]
            }
        }
        return buffer
    }
}

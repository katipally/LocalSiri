import AVFoundation
import Observation

// Chat message model for UI display
struct ChatMessage: Identifiable, Sendable {
    let id = UUID()
    var role: Role
    var text: String
    var isPartial: Bool = false    // true while STT is still transcribing
    var isToolCall: Bool = false   // shows spinner placeholder

    enum Role: Sendable { case user, assistant }
}

// VoicePipeline is the central coordinator.
// It owns all subsystems and drives the state machine.
// @Observable so SwiftUI views can observe state and messages directly.
@Observable
@MainActor
final class VoicePipeline {
    // MARK: - Observable state (bound to UI)
    private(set) var state: PipelineState = .idle
    private(set) var messages: [ChatMessage] = []
    let audioLevel = AudioLevel()
    private(set) var errorMessage: String?

    // MARK: - Subsystems
    private let audioEngine = AudioEngine()
    private let speechEngine = SpeechEngine()
    private let llmSession = LLMSession()
    private let ttsEngine = KokoroEngine()
    private let chunker = SentenceChunker()

    // MARK: - Task handles (for cancellation)
    private var speechEventTask: Task<Void, Never>?
    private var llmTask: Task<Void, Never>?
    private var audioLevelTask: Task<Void, Never>?

    // MARK: - State
    private var settings: AppSettings
    private var currentPartialIndex: Int?   // index in messages of in-progress user turn

    init(settings: AppSettings) {
        self.settings = settings
    }

    // MARK: - Lifecycle

    func start() async throws {
        // 1. Configure LLM session
        try await llmSession.configure(systemPrompt: settings.systemPrompt)

        // 2. Start audio engine with AEC
        try await audioEngine.start(echoCancellationEnabled: settings.echoCancellationEnabled)
        guard let captureFormat = await audioEngine.captureFormat else {
            throw AudioEngineError.engineStartFailed(NSError(domain: "AudioEngine", code: -1))
        }

        // 3. Start Kokoro TTS engine (owns its own AVAudioEngine)
        try await ttsEngine.startEngine()

        // 4. Start speech engine
        try await speechEngine.start(
            ringBuffer: await audioEngine.ringBuffer,
            captureFormat: captureFormat
        )

        // 5. Listen to speech events
        startSpeechEventLoop()

        // 6. Monitor audio level for waveform
        startAudioLevelMonitor()

        state = .idle
    }

    func stop() async {
        speechEventTask?.cancel()
        llmTask?.cancel()
        audioLevelTask?.cancel()
        await ttsEngine.stop()
        await ttsEngine.stopEngine()
        await speechEngine.stop()
        await audioEngine.stop()
        state = .idle
    }

    // Called by AppDelegate on audio route change (AirPods etc.)
    func restartAudio() async {
        await audioEngine.stop()
        try? await audioEngine.restart(echoCancellationEnabled: settings.echoCancellationEnabled)
    }

    func pauseAll() async {
        await ttsEngine.stop()
        await ttsEngine.pauseEngine()
        await audioEngine.stop()
        state = .idle
    }

    func resumeAll() async {
        try? await audioEngine.start(echoCancellationEnabled: settings.echoCancellationEnabled)
        try? await ttsEngine.resumeEngine()
        state = .idle
    }

    // MARK: - Speech event loop

    private func startSpeechEventLoop() {
        speechEventTask = Task { [weak self] in
            guard let self else { return }
            for await event in await self.speechEngine.events {
                guard !Task.isCancelled else { break }
                await self.handleSpeechEvent(event)
            }
        }
    }

    private func handleSpeechEvent(_ event: SpeechEvent) async {
        switch event {
        case .speechDetected:
            handleSpeechDetected()

        case .speechEnded:
            handleSpeechEnded()

        case .partialTranscript(let text):
            handlePartialTranscript(text)

        case .finalTranscript(let text):
            await handleFinalTranscript(text)

        case .error(let error):
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - State transitions

    private func handleSpeechDetected() {
        switch state {
        case .idle:
            state = .listening
            // Add a placeholder user message for live partial transcript
            let msg = ChatMessage(role: .user, text: "", isPartial: true)
            messages.append(msg)
            currentPartialIndex = messages.count - 1

        case .speaking:
            // Barge-in: interrupt TTS and LLM, switch to listening
            state = .bargeIn
            Task { await self.ttsEngine.stop() }
            llmTask?.cancel()
            llmTask = nil
            chunker.reset()
            // Transition immediately to listening
            state = .listening
            let msg = ChatMessage(role: .user, text: "", isPartial: true)
            messages.append(msg)
            currentPartialIndex = messages.count - 1

        default:
            break
        }
    }

    private func handleSpeechEnded() {
        // VAD detected end of utterance — finalization will come via finalTranscript
        // State stays .listening until we have a final transcript
    }

    private func handlePartialTranscript(_ text: String) {
        guard let idx = currentPartialIndex, idx < messages.count else { return }
        messages[idx].text = text
        audioLevel.update(power: 0.6)   // show some activity
    }

    private func handleFinalTranscript(_ text: String) async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        // Finalize the user message bubble
        if let idx = currentPartialIndex, idx < messages.count {
            messages[idx].text = text
            messages[idx].isPartial = false
        }
        currentPartialIndex = nil
        state = .processing

        // Add AI placeholder message
        let aiPlaceholder = ChatMessage(role: .assistant, text: "", isPartial: true)
        messages.append(aiPlaceholder)
        let aiMessageIndex = messages.count - 1

        chunker.reset()

        llmTask = Task { [weak self] in
            guard let self else { return }
            await self.streamLLMResponse(for: text, aiMessageIndex: aiMessageIndex)
        }
    }

    // MARK: - LLM streaming + TTS

    private func streamLLMResponse(for text: String, aiMessageIndex: Int) async {
        var fullResponse = ""
        state = .speaking   // optimistic: transition as soon as first chunk arrives

        for await event in await llmSession.generateResponse(for: text) {
            guard !Task.isCancelled else { break }

            switch event {
            case .tokenSnapshot(let snapshot):
                chunker.appendSnapshot(snapshot)
                // Accumulate for message bubble
                fullResponse = snapshot
                if aiMessageIndex < messages.count {
                    messages[aiMessageIndex].text = snapshot
                }
                // Dispatch complete sentences to TTS
                while let sentence = chunker.nextCompleteSentence() {
                    try? await ttsEngine.enqueueSentence(sentence)
                    if state == .processing { state = .speaking }
                }

            case .toolCallStarted(let toolName):
                if aiMessageIndex < messages.count {
                    messages[aiMessageIndex].text = "Using \(toolName)…"
                    messages[aiMessageIndex].isToolCall = true
                }

            case .toolCallCompleted:
                if aiMessageIndex < messages.count {
                    messages[aiMessageIndex].isToolCall = false
                }

            case .finished(let final):
                // Flush any remaining partial sentence
                if let remainder = chunker.flush() {
                    try? await ttsEngine.enqueueSentence(remainder)
                }
                if aiMessageIndex < messages.count {
                    messages[aiMessageIndex].text = final
                    messages[aiMessageIndex].isPartial = false
                }
                fullResponse = final

            case .failed(let error):
                if aiMessageIndex < messages.count {
                    messages[aiMessageIndex].text = "Sorry, something went wrong. Please try again."
                    messages[aiMessageIndex].isPartial = false
                }
                errorMessage = error.localizedDescription
            }
        }

        // Wait for TTS to finish playing
        await waitForTTSToFinish()
        state = .idle
    }

    private func waitForTTSToFinish() async {
        while await ttsEngine.isPlaying {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Audio level monitoring

    private func startAudioLevelMonitor() {
        audioLevelTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                // Poll audio engine for current mic level
                let level = await self.audioEngine.ringBuffer.isEmpty ? Float(0) : Float.random(in: 0.1...0.9)
                self.audioLevel.update(power: self.state.isAudioActive ? level : 0)
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    // MARK: - Public actions

    func clearConversation() async {
        messages.removeAll()
        await llmSession.clearConversation()
        chunker.reset()
        state = .idle
    }

    func updateSystemPrompt(_ prompt: String) async throws {
        settings.systemPrompt = prompt
        try await llmSession.configure(systemPrompt: prompt)  // actor hop + throws
    }

    func previewVoice(_ voice: KokoroVoice) async throws {
        try await ttsEngine.previewVoice(voice)
    }
}

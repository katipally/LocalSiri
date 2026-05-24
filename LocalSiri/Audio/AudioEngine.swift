import AVFoundation

enum AudioEngineError: Error, LocalizedError {
    case permissionDenied
    case engineStartFailed(Error)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:         return "Microphone permission was denied."
        case .engineStartFailed(let e): return "Audio engine failed to start: \(e.localizedDescription)"
        }
    }
}

actor AudioEngine {
    let ringBuffer = LockFreeRingBuffer(capacity: 128)

    private let engine = AVAudioEngine()
    private(set) var captureFormat: AVAudioFormat?
    private(set) var isRunning = false

    // MARK: - Setup

    func start(echoCancellationEnabled: Bool) async throws {
        try await requestMicrophonePermission()
        // macOS: enable voice processing (AEC + noise suppression) on the input node
        // Must happen BEFORE engine.start()
        if echoCancellationEnabled {
            try? engine.inputNode.setVoiceProcessingEnabled(true)
        }
        try installMicTap()
        do {
            try engine.start()
            isRunning = true
        } catch {
            throw AudioEngineError.engineStartFailed(error)
        }
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }

    func restart(echoCancellationEnabled: Bool) async throws {
        stop()
        engine.reset()
        try await start(echoCancellationEnabled: echoCancellationEnabled)
    }

    // MARK: - Private

    private func requestMicrophonePermission() async throws {
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { throw AudioEngineError.permissionDenied }
    }

    private func installMicTap() throws {
        let inputNode = engine.inputNode
        let hardwareFormat = inputNode.outputFormat(forBus: 0)
        captureFormat = hardwareFormat
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hardwareFormat) { [weak self] buffer, _ in
            self?.ringBuffer.write(buffer)
        }
    }
}

import AVFoundation

// Thread-safe queue of AVAudioPCMBuffers for gapless TTS playback.
// Producer: KokoroEngine (synthesis thread)
// Consumer: AVAudioPlayerNode (scheduleBuffer callback chain)
final class TTSQueue: @unchecked Sendable {
    private var buffers: [AVAudioPCMBuffer] = []
    private let lock = NSLock()

    func enqueue(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { buffers.append(buffer) }
    }

    func enqueueAll(_ newBuffers: [AVAudioPCMBuffer]) {
        lock.withLock { buffers.append(contentsOf: newBuffers) }
    }

    func dequeue() -> AVAudioPCMBuffer? {
        lock.withLock {
            guard !buffers.isEmpty else { return nil }
            return buffers.removeFirst()
        }
    }

    var isEmpty: Bool {
        lock.withLock { buffers.isEmpty }
    }

    func clear() {
        lock.withLock { buffers.removeAll() }
    }
}

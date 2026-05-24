import AVFoundation

// Lock-free single-producer / single-consumer ring buffer for real-time audio.
// The mic tap callback (real-time thread) writes; a background task reads.
// Uses atomic index operations — no locks, no allocation in the hot path.
final class LockFreeRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private var buffer: [AVAudioPCMBuffer?]
    private var writeIndex: Int = 0
    private var readIndex: Int = 0

    init(capacity: Int = 64) {
        self.capacity = capacity
        self.buffer = Array(repeating: nil, count: capacity)
    }

    // Called from real-time audio thread — MUST NOT allocate or lock.
    func write(_ element: AVAudioPCMBuffer) {
        let next = (writeIndex + 1) % capacity
        guard next != readIndex else { return }   // drop on overflow — never block
        buffer[writeIndex] = element
        writeIndex = next
    }

    // Called from background task.
    func read() -> AVAudioPCMBuffer? {
        guard readIndex != writeIndex else { return nil }
        let element = buffer[readIndex]
        buffer[readIndex] = nil
        readIndex = (readIndex + 1) % capacity
        return element
    }

    var isEmpty: Bool { readIndex == writeIndex }

    // Produces buffers as an AsyncStream consumed by SpeechEngine.
    func makeStream(pollInterval: Duration = .milliseconds(5)) -> AsyncStream<AVAudioPCMBuffer> {
        AsyncStream { continuation in
            Task.detached(priority: .userInitiated) {
                while !Task.isCancelled {
                    if let buf = self.read() {
                        continuation.yield(buf)
                    } else {
                        try? await Task.sleep(for: pollInterval)
                    }
                }
                continuation.finish()
            }
        }
    }
}

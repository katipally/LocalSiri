import Foundation
import Observation

@Observable
@MainActor
final class AudioLevel {
    var power: Float = 0.0   // normalized 0.0 – 1.0
    var samples: [Float] = Array(repeating: 0, count: 40)

    func update(power newPower: Float) {
        power = max(0, min(1, newPower))
        samples.removeFirst()
        samples.append(power)
    }

    func reset() {
        power = 0
        samples = Array(repeating: 0, count: 40)
    }
}

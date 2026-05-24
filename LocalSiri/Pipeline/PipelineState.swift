import Foundation

enum PipelineState: Equatable, Sendable {
    case idle
    case listening
    case processing
    case speaking
    case bargeIn

    var displayLabel: String {
        switch self {
        case .idle:       return "Ready"
        case .listening:  return "Listening..."
        case .processing: return "Thinking..."
        case .speaking:   return "Speaking..."
        case .bargeIn:    return "Listening..."
        }
    }

    var isAudioActive: Bool {
        self == .listening || self == .bargeIn
    }

    var isTTSPlaying: Bool {
        self == .speaking
    }
}

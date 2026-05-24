import SwiftUI

// Real-time audio waveform shown in the popover while listening.
struct WaveformView: View {
    let samples: [Float]
    let state: PipelineState

    var body: some View {
        Canvas { context, size in
            let barWidth: CGFloat = size.width / CGFloat(samples.count)
            let midY = size.height / 2

            for (i, sample) in samples.enumerated() {
                let x = CGFloat(i) * barWidth + barWidth / 2
                let height = max(2, CGFloat(sample) * size.height * 0.85)
                let rect = CGRect(x: x - 1.5, y: midY - height / 2, width: 3, height: height)
                let bar = Path(roundedRect: rect, cornerRadius: 1.5)
                context.fill(bar, with: .color(barColor))
            }
        }
        .frame(height: 28)
        .opacity(state.isAudioActive || state == .speaking ? 1 : 0.3)
        .animation(.easeInOut(duration: 0.2), value: state)
    }

    private var barColor: Color {
        switch state {
        case .listening, .bargeIn: return .green
        case .speaking:            return .blue
        default:                   return .secondary
        }
    }
}

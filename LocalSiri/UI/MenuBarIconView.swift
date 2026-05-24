import SwiftUI

// The animated menubar icon — changes appearance based on VoicePipeline state.
struct MenuBarIconView: View {
    let state: PipelineState
    let audioLevel: Float

    @State private var animationPhase: Double = 0
    private let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            switch state {
            case .idle:
                Image(systemName: "waveform.badge.mic")
                    .symbolRenderingMode(.hierarchical)

            case .listening, .bargeIn:
                WaveformBarsIcon(samples: normalizedSamples)
                    .frame(width: 22, height: 16)

            case .processing:
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 22, height: 16)

            case .speaking:
                SpeakerWavesIcon(phase: animationPhase)
                    .frame(width: 22, height: 16)
            }
        }
        .onReceive(timer) { _ in
            animationPhase += 0.15
        }
    }

    private var normalizedSamples: [Float] {
        // 5 bars based on current audio level
        let base = audioLevel
        return [base * 0.5, base * 0.8, base, base * 0.7, base * 0.4]
    }
}

private struct WaveformBarsIcon: View {
    let samples: [Float]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(samples.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.primary)
                    .frame(width: 3, height: CGFloat(max(3, samples[i] * 14)))
                    .animation(.easeInOut(duration: 0.1), value: samples[i])
            }
        }
    }
}

private struct SpeakerWavesIcon: View {
    let phase: Double

    var body: some View {
        Canvas { context, size in
            let cx = size.width * 0.35
            let cy = size.height / 2
            // Speaker body
            var path = Path()
            path.move(to: CGPoint(x: cx - 5, y: cy - 5))
            path.addLine(to: CGPoint(x: cx - 2, y: cy - 5))
            path.addLine(to: CGPoint(x: cx + 2, y: cy - 9))
            path.addLine(to: CGPoint(x: cx + 2, y: cy + 9))
            path.addLine(to: CGPoint(x: cx - 2, y: cy + 5))
            path.addLine(to: CGPoint(x: cx - 5, y: cy + 5))
            path.closeSubpath()
            context.fill(path, with: .foreground)

            // Animated waves
            for i in 1...3 {
                let r = Double(i) * 4.5 + sin(phase + Double(i)) * 1.5
                let opacity = 1.0 - Double(i) * 0.25
                context.stroke(
                    Path { p in
                        p.addArc(center: CGPoint(x: cx + 3, y: cy),
                                 radius: r, startAngle: .degrees(-60),
                                 endAngle: .degrees(60), clockwise: false)
                    },
                    with: .color(.primary.opacity(opacity)),
                    lineWidth: 1.5
                )
            }
        }
    }
}

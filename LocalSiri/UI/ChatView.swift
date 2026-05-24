import SwiftUI

struct ChatView: View {
    let pipeline: VoicePipeline

    var body: some View {
        VStack(spacing: 0) {
            TranscriptView(messages: pipeline.messages)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            bottomBar
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            WaveformView(
                samples: pipeline.audioLevel.samples,
                state: pipeline.state
            )
            .frame(maxWidth: .infinity)

            statusDot
            Text(pipeline.state.displayLabel)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(minWidth: 80, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var statusDot: some View {
        Circle()
            .fill(dotColor)
            .frame(width: 7, height: 7)
            .overlay(
                Circle()
                    .stroke(dotColor.opacity(0.4), lineWidth: 4)
                    .scaleEffect(pipeline.state.isAudioActive ? 1.8 : 1)
                    .opacity(pipeline.state.isAudioActive ? 0 : 1)
                    .animation(
                        pipeline.state.isAudioActive
                            ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true)
                            : .default,
                        value: pipeline.state.isAudioActive
                    )
            )
    }

    private var dotColor: Color {
        switch pipeline.state {
        case .idle:                    return .secondary
        case .listening, .bargeIn:     return .green
        case .processing:              return .yellow
        case .speaking:                return .blue
        }
    }
}

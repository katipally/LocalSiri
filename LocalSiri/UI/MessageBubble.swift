import SwiftUI

struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .assistant {
                Image(systemName: "waveform.badge.mic")
                    .foregroundStyle(.blue)
                    .frame(width: 20)
                    .padding(.top, 2)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 2) {
                if message.isToolCall {
                    toolCallBubble
                } else {
                    textBubble
                }
            }
            .frame(maxWidth: 280, alignment: message.role == .user ? .trailing : .leading)

            if message.role == .user {
                Image(systemName: "person.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    private var textBubble: some View {
        Text(message.text.isEmpty ? " " : message.text)
            .font(.system(size: 13))
            .italic(message.isPartial)
            .foregroundStyle(message.isPartial ? .secondary : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .textSelection(.enabled)
    }

    private var toolCallBubble: some View {
        HStack(spacing: 6) {
            ProgressView().scaleEffect(0.7)
            Text(message.text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var bubbleBackground: some ShapeStyle {
        switch message.role {
        case .user:      return AnyShapeStyle(.thinMaterial)
        case .assistant: return AnyShapeStyle(Color.accentColor.opacity(0.15))
        }
    }
}

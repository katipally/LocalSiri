import SwiftUI

struct PopoverView: View {
    @Environment(VoicePipeline.self) var pipeline
    @Environment(AppSettings.self) var settings

    @State private var selectedTab: Tab = .chat

    enum Tab { case chat, settings }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            switch selectedTab {
            case .chat:
                ChatView(pipeline: pipeline)
                    .frame(width: 360, height: 380)
            case .settings:
                SettingsView(settings: settings, pipeline: pipeline)
                    .frame(width: 360)
                    .frame(maxHeight: 480)
            }
        }
        .frame(width: 360)
    }

    private var header: some View {
        HStack {
            Image(systemName: "waveform.badge.mic")
                .foregroundStyle(.blue)
                .font(.system(size: 14, weight: .semibold))

            Text("LocalSiri")
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            Picker("", selection: $selectedTab) {
                Image(systemName: "bubble.left.and.bubble.right").tag(Tab.chat)
                Image(systemName: "gearshape").tag(Tab.settings)
            }
            .pickerStyle(.segmented)
            .frame(width: 64)

            Button {
                // Close popover — the MenuBarExtra handles this automatically
                // when user clicks outside; no explicit action needed.
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let pipeline: VoicePipeline

    @State private var selectedPreset: Preset = .siriLike
    @State private var isPreviewingVoice = false

    enum Preset: String, CaseIterable {
        case siriLike = "Siri-like"
        case minimal  = "Minimal"
        case custom   = "Custom"
    }

    var body: some View {
        Form {
            voiceSection
            personalitySection
            micSection
            appSection
        }
        .formStyle(.grouped)
        .frame(width: 340)
        .padding(.vertical, 4)
    }

    // MARK: - Voice

    private var voiceSection: some View {
        Section("Voice") {
            Picker("Voice", selection: $settings.selectedVoice) {
                ForEach(["American English", "British English"], id: \.self) { group in
                    Section(group) {
                        ForEach(KokoroVoice.allCases.filter { $0.accentGroup == group }, id: \.rawValue) { voice in
                            Text(voice.displayName).tag(voice.rawValue)
                        }
                    }
                }
            }
            .pickerStyle(.menu)

            Button {
                isPreviewingVoice = true
                let voice = KokoroVoice(rawValue: settings.selectedVoice) ?? .af_heart
                Task {
                    try? await pipeline.previewVoice(voice)
                    isPreviewingVoice = false
                }
            } label: {
                Label(isPreviewingVoice ? "Previewing…" : "Preview Voice",
                      systemImage: isPreviewingVoice ? "speaker.wave.2.fill" : "play.circle")
            }
            .disabled(isPreviewingVoice)
        }
    }

    // MARK: - Personality

    private var personalitySection: some View {
        Section("AI Personality") {
            Picker("Preset", selection: $selectedPreset) {
                ForEach(Preset.allCases, id: \.self) { p in
                    Text(p.rawValue).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedPreset) { _, preset in
                switch preset {
                case .siriLike: settings.systemPrompt = AppSettings.Preset.siriLike
                case .minimal:  settings.systemPrompt = AppSettings.Preset.minimal
                case .custom:   break
                }
            }

            TextEditor(text: $settings.systemPrompt)
                .font(.system(size: 12))
                .frame(minHeight: 80)
                .onChange(of: settings.systemPrompt) { _, _ in
                    selectedPreset = .custom
                }

            Button("Apply Changes") {
                Task {
                    try? await pipeline.updateSystemPrompt(settings.systemPrompt)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    // MARK: - Microphone

    private var micSection: some View {
        Section("Microphone") {
            Toggle("Hardware Echo Cancellation", isOn: $settings.echoCancellationEnabled)
                .help("Prevents the AI's voice from triggering its own microphone. Requires compatible hardware.")

            HStack {
                Text("Silence timeout")
                Spacer()
                Slider(value: $settings.silenceTimeout, in: 0.3...3.0, step: 0.1)
                    .frame(width: 120)
                Text(String(format: "%.1fs", settings.silenceTimeout))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 36)
            }
        }
    }

    // MARK: - App

    private var appSection: some View {
        Section("App") {
            Toggle("Launch at Login", isOn: $settings.launchAtLogin)
                .onChange(of: settings.launchAtLogin) { _, enabled in
                    if enabled {
                        try? SMAppService.mainApp.register()
                    } else {
                        try? SMAppService.mainApp.unregister()
                    }
                }
                .onAppear {
                    // Always read from system, not stored value
                    settings.launchAtLogin = (SMAppService.mainApp.status == .enabled)
                }

            Button("Clear Conversation", role: .destructive) {
                Task { await pipeline.clearConversation() }
            }

            Button("Reset All Settings", role: .destructive) {
                settings.resetToDefaults()
            }
        }
    }
}

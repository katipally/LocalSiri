import SwiftUI

@main
struct LocalSiriApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @State private var settings = AppSettings()
    @State private var pipeline: VoicePipeline?
    @State private var ttsEngine = KokoroEngine()
    @State private var showOnboarding = false
    @State private var isReady = false

    var body: some Scene {
        MenuBarExtra {
            if showOnboarding || !settings.hasOnboarded {
                OnboardingView(ttsEngine: ttsEngine) {
                    settings.hasOnboarded = true
                    showOnboarding = false
                    Task { await startPipeline() }
                }
            } else if let pipeline {
                PopoverView()
                    .environment(pipeline)
                    .environment(settings)
            } else {
                ProgressView("Starting…")
                    .padding(24)
                    .task { await startPipeline() }
            }
        } label: {
            MenuBarIconView(
                state: pipeline?.state ?? .idle,
                audioLevel: pipeline?.audioLevel.power ?? 0
            )
        }
        .menuBarExtraStyle(.window)
    }

    private func startPipeline() async {
        let p = VoicePipeline(settings: settings)
        appDelegate.pipeline = p
        do {
            try await p.start()
            pipeline = p
        } catch {
            // Onboarding will handle permission/AI availability errors;
            // surface other errors via alert
            showOnboarding = true
        }
    }
}

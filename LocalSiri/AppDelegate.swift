import AppKit
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var pipeline: VoicePipeline?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS: watch for audio device changes (AirPods, USB audio, etc.)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEngineConfigChange(_:)),
            name: .AVAudioEngineConfigurationChange,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleSleep),
            name: NSWorkspace.willSleepNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleWake),
            name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    @objc private func handleEngineConfigChange(_ notification: Notification) {
        Task { @MainActor in
            await pipeline?.restartAudio()
        }
    }

    @objc private func handleSleep() {
        Task { @MainActor in await pipeline?.pauseAll() }
    }

    @objc private func handleWake() {
        Task { @MainActor in await pipeline?.resumeAll() }
    }
}

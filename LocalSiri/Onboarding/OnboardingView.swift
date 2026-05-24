import SwiftUI
import Speech
import FoundationModels
import AVFoundation

@Observable
@MainActor
final class OnboardingViewModel {
    enum Step: Equatable {
        case aiCheck
        case micPermission
        case speechPermission
        case modelDownload(progress: Double)
        case ready
        case failed(String)
    }

    private(set) var step: Step = .aiCheck
    private(set) var downloadProgress: Double = 0

    @MainActor
    func begin(ttsEngine: KokoroEngine) async {
        // Step 1: Apple Intelligence check
        step = .aiCheck
        guard SystemLanguageModel.default.isAvailable else {
            step = .failed("Apple Intelligence is not available.\n\nPlease enable it in:\nSystem Settings → Apple Intelligence & Siri")
            return
        }

        // Step 2: Microphone permission
        step = .micPermission
        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            step = .failed("Microphone access was denied.\n\nPlease grant it in:\nSystem Settings → Privacy & Security → Microphone")
            return
        }

        // Step 3: Speech recognition permission
        step = .speechPermission
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            step = .failed("Speech recognition was denied.\n\nPlease grant it in:\nSystem Settings → Privacy & Security → Speech Recognition")
            return
        }

        // Step 4: Load Kokoro model
        step = .modelDownload(progress: 0)
        do {
            try await ttsEngine.loadAndWarmup { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.downloadProgress = progress
                    self?.step = .modelDownload(progress: progress)
                }
            }
        } catch {
            step = .failed("Failed to load voice model:\n\(error.localizedDescription)")
            return
        }

        step = .ready
    }
}

struct OnboardingView: View {
    let ttsEngine: KokoroEngine
    let onComplete: () -> Void

    @State private var vm = OnboardingViewModel()

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 48))
                .foregroundStyle(.blue)

            Text("LocalSiri")
                .font(.system(size: 24, weight: .bold))

            Group {
                switch vm.step {
                case .aiCheck:
                    stepView("Checking Apple Intelligence…", systemImage: "cpu.fill", showProgress: true)

                case .micPermission:
                    stepView("Requesting Microphone Access…", systemImage: "mic.fill", showProgress: true)

                case .speechPermission:
                    stepView("Requesting Speech Recognition…", systemImage: "waveform", showProgress: true)

                case .modelDownload(let p):
                    VStack(spacing: 12) {
                        stepView("Loading Voice Model…", systemImage: "arrow.down.circle.fill", showProgress: false)
                        ProgressView(value: p)
                            .progressViewStyle(.linear)
                            .frame(width: 220)
                        Text("\(Int(p * 100))%")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                case .ready:
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.green)
                        Text("All set!")
                            .font(.system(size: 16, weight: .semibold))
                        Text("LocalSiri is ready. Start talking!")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }

                case .failed(let message):
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.orange)
                        Text("Setup Required")
                            .font(.system(size: 16, weight: .semibold))
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 260)
                        Button("Open System Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(minHeight: 100)

            if case .ready = vm.step {
                Button("Get Started") { onComplete() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .padding(32)
        .frame(width: 360)
        .task { await vm.begin(ttsEngine: ttsEngine) }
    }

    private func stepView(_ label: String, systemImage: String, showProgress: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.blue)
            Text(label)
                .font(.system(size: 13))
            if showProgress { ProgressView().scaleEffect(0.7) }
        }
    }
}

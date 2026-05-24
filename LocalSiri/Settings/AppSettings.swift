import Foundation
import SwiftUI

// Siri-like default system prompt
private let defaultSystemPrompt = """
You are LocalSiri, a friendly and witty personal voice assistant running entirely on this Mac. \
Be warm, conversational, and concise — keep responses to 1–3 sentences unless the user asks for more. \
Use natural spoken language; never use markdown, bullet points, numbered lists, or code blocks. \
You have tools to open apps, search the web, and retrieve system info — use them when helpful.
"""

@Observable
final class AppSettings {
    // MARK: - Persisted via AppStorage (read on init, write on change)
    var selectedVoice: String {
        didSet { UserDefaults.standard.set(selectedVoice, forKey: "selectedVoice") }
    }
    var systemPrompt: String {
        didSet { UserDefaults.standard.set(systemPrompt, forKey: "systemPrompt") }
    }
    var silenceTimeout: Double {
        didSet { UserDefaults.standard.set(silenceTimeout, forKey: "silenceTimeout") }
    }
    var launchAtLogin: Bool {
        didSet { UserDefaults.standard.set(launchAtLogin, forKey: "launchAtLogin") }
    }
    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: "hasOnboarded") }
    }
    var echoCancellationEnabled: Bool {
        didSet { UserDefaults.standard.set(echoCancellationEnabled, forKey: "echoCancellationEnabled") }
    }

    init() {
        selectedVoice            = UserDefaults.standard.string(forKey: "selectedVoice") ?? "af_heart"
        systemPrompt             = UserDefaults.standard.string(forKey: "systemPrompt") ?? defaultSystemPrompt
        silenceTimeout           = UserDefaults.standard.object(forKey: "silenceTimeout") as? Double ?? 0.8
        launchAtLogin            = UserDefaults.standard.bool(forKey: "launchAtLogin")
        hasOnboarded             = UserDefaults.standard.bool(forKey: "hasOnboarded")
        echoCancellationEnabled  = UserDefaults.standard.object(forKey: "echoCancellationEnabled") as? Bool ?? true
    }

    func resetToDefaults() {
        systemPrompt            = defaultSystemPrompt
        selectedVoice           = "af_heart"
        silenceTimeout          = 0.8
        echoCancellationEnabled = true
    }

    // Personality presets
    enum Preset {
        static let siriLike = defaultSystemPrompt
        static let minimal = "You are a helpful voice assistant. Keep responses short and conversational. Never use markdown or lists."
    }
}

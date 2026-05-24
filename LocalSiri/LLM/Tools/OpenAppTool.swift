import AppKit
import FoundationModels

struct OpenAppTool: Tool {
    let name = "openApplication"
    let description = "Opens a macOS application by name. Use this when the user asks to open or launch an app."

    @Generable
    struct Arguments {
        @Guide(description: "The name of the macOS application to open, e.g. 'Safari', 'Spotify', 'Finder'")
        var applicationName: String
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        let appName = arguments.applicationName
        let opened = await MainActor.run { NSWorkspace.shared.launchApplication(appName) }
        if opened { return "Opened \(appName) successfully." }
        let lowered = appName.lowercased().replacingOccurrences(of: " ", with: "")
        if let url = URL(string: "\(lowered)://") {
            let urlOpened = await MainActor.run { NSWorkspace.shared.open(url) }
            if urlOpened { return "Opened \(appName)." }
        }
        return "Could not find an application named '\(appName)'. Make sure it's installed."
    }
}

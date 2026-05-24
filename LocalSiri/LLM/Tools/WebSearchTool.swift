import AppKit
import FoundationModels

struct WebSearchTool: Tool {
    let name = "searchWeb"
    let description = "Opens Safari to search the web for a given query. Use this when the user asks you to search for something online."

    @Generable
    struct Arguments {
        @Guide(description: "The search query to look up")
        var query: String
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        let encoded = arguments.query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? arguments.query
        let urlString = "https://www.google.com/search?q=\(encoded)"
        guard let url = URL(string: urlString) else {
            return "Could not construct search URL for: \(arguments.query)"
        }
        await MainActor.run { NSWorkspace.shared.open(url) }
        return "Opened Safari with search results for '\(arguments.query)'."
    }
}

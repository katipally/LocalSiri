import Foundation

// Strips markdown formatting so text sounds natural when spoken by TTS.
enum Sanitizer {
    static func stripMarkdown(_ text: String) -> String {
        var result = text

        // Bold / italic — **text**, *text*, __text__, _text_
        result = result.replacingOccurrences(of: "\\*{1,3}(.+?)\\*{1,3}",
                                              with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "_{1,3}(.+?)_{1,3}",
                                              with: "$1", options: .regularExpression)

        // Headers — ## Heading  ((?m) enables multiline ^ matching)
        result = result.replacingOccurrences(of: "(?m)^#{1,6}\\s+",
                                              with: "", options: .regularExpression)

        // Unordered list markers — "- item", "* item", "• item"
        result = result.replacingOccurrences(of: "(?m)^[\\-\\*•]\\s+",
                                              with: "", options: .regularExpression)

        // Ordered list markers — "1. item"
        result = result.replacingOccurrences(of: "(?m)^\\d+\\.\\s+",
                                              with: "", options: .regularExpression)

        // Inline code — `code`
        result = result.replacingOccurrences(of: "`([^`]+)`",
                                              with: "$1", options: .regularExpression)

        // Code blocks — ```...```
        result = result.replacingOccurrences(of: "```[\\s\\S]*?```",
                                              with: "", options: .regularExpression)

        // Links — [text](url) → text
        result = result.replacingOccurrences(of: "\\[(.+?)\\]\\(.+?\\)",
                                              with: "$1", options: .regularExpression)

        // Blockquotes — "> text"
        result = result.replacingOccurrences(of: "(?m)^>\\s*",
                                              with: "", options: .regularExpression)

        // Horizontal rules — --- or ***
        result = result.replacingOccurrences(of: "(?m)^[-*]{3,}$",
                                              with: "", options: .regularExpression)

        // Collapse multiple blank lines to one
        result = result.replacingOccurrences(of: "\\n{3,}",
                                              with: "\n\n", options: .regularExpression)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

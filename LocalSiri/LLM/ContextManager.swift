import FoundationModels

// Tracks token usage and triggers auto-summarization when approaching the 4096 limit.
actor ContextManager {
    private let summarizeThreshold = 3000   // trigger before hitting the 4096 hard limit
    private(set) var messageHistory: [ConversationMessage] = []

    struct ConversationMessage: Sendable {
        let role: Role
        var content: String

        enum Role: String, Sendable { case user, assistant, summary }
    }

    // Add a message and return whether summarization is needed.
    func addMessage(role: ConversationMessage.Role, content: String) {
        messageHistory.append(ConversationMessage(role: role, content: content))
    }

    // Rough token estimate: ~0.75 tokens per character (conservative)
    var estimatedTokenCount: Int {
        let charCount = messageHistory.reduce(0) { $0 + $1.content.count }
        return Int(Double(charCount) * 0.75)
    }

    var needsSummarization: Bool {
        estimatedTokenCount > summarizeThreshold
    }

    // Returns the oldest half of messages formatted for summarization.
    func messagesForSummarization() -> String {
        let half = messageHistory.count / 2
        return messageHistory.prefix(half).map { msg in
            "\(msg.role.rawValue.capitalized): \(msg.content)"
        }.joined(separator: "\n")
    }

    // Replace the oldest half of messages with a summary.
    func applySummary(_ summaryText: String) {
        let half = messageHistory.count / 2
        messageHistory.removeFirst(half)
        messageHistory.insert(
            ConversationMessage(role: .summary, content: "[Earlier conversation summary: \(summaryText)]"),
            at: 0
        )
    }

    // Formats the full history as a prompt prefix for the LLM session.
    // FoundationModels maintains its own transcript; we use this for manual context injection if needed.
    func formattedHistory() -> String {
        messageHistory.map { "\($0.role.rawValue.capitalized): \($0.content)" }.joined(separator: "\n")
    }

    func clearHistory() {
        messageHistory = []
    }
}

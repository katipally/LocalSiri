import NaturalLanguage

// Splits a streaming LLM text snapshot into speakable sentence chunks.
// Uses NLTokenizer for robust boundary detection (handles Dr., Mr., 3.14, etc.).
// The LLM streaming API yields progressively longer snapshots (not individual tokens).
// We diff each snapshot against the last to get new text, then detect sentence ends.
final class SentenceChunker: @unchecked Sendable {
    private var buffer = ""
    private var lastSnapshot = ""
    private let tokenizer = NLTokenizer(unit: .sentence)

    // Feed incremental NEW text (diff already applied by caller, or call appendSnapshot).
    func append(_ newText: String) {
        buffer += newText
    }

    // Feed a full growing snapshot — automatically diffs to extract new text.
    func appendSnapshot(_ snapshot: String) {
        guard snapshot.count > lastSnapshot.count else { return }
        let newText = String(snapshot.dropFirst(lastSnapshot.count))
        lastSnapshot = snapshot
        buffer += newText
    }

    // Returns the next complete sentence if one is available, nil otherwise.
    func nextCompleteSentence() -> String? {
        guard buffer.count > 3 else { return nil }
        tokenizer.string = buffer
        var completedSentences: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: buffer.startIndex..<buffer.endIndex) { range, _ in
            completedSentences.append(range)
            return true
        }
        // Need at least 2 tokens: one complete + one in-progress
        guard completedSentences.count >= 2 else { return nil }
        let completeRanges = completedSentences.dropLast()
        let endIndex = completeRanges.last!.upperBound
        let sentence = String(buffer[buffer.startIndex..<endIndex])
        buffer = String(buffer[endIndex...])
        return sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Flush any remaining text at end of LLM stream.
    func flush() -> String? {
        defer {
            buffer = ""
            lastSnapshot = ""
        }
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func reset() {
        buffer = ""
        lastSnapshot = ""
    }
}

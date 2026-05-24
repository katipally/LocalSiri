import Foundation
import FoundationModels

enum LLMError: Error, LocalizedError {
    case appleIntelligenceNotAvailable
    case modelUnavailable
    case generationFailed(Error)
    case contextWindowExceeded

    var errorDescription: String? {
        switch self {
        case .appleIntelligenceNotAvailable:
            return "Apple Intelligence is not available. Please enable it in System Settings → Apple Intelligence & Siri."
        case .modelUnavailable:
            return "The on-device language model is not available right now."
        case .generationFailed(let e):
            return "Language model error: \(e.localizedDescription)"
        case .contextWindowExceeded:
            return "The conversation is too long. Starting fresh context."
        }
    }
}

// Streaming events from LLM to VoicePipeline
enum LLMEvent: Sendable {
    case tokenSnapshot(String)      // progressively growing response string
    case toolCallStarted(String)    // tool name being called
    case toolCallCompleted(String)  // tool result
    case finished(String)           // complete final response
    case failed(Error)
}

actor LLMSession {
    private var session: LanguageModelSession?
    private var storedSystemPrompt: String = ""
    private let contextManager = ContextManager()

    // MARK: - Setup

    func configure(systemPrompt: String) throws {
        guard SystemLanguageModel.default.isAvailable else {
            throw LLMError.appleIntelligenceNotAvailable
        }
        storedSystemPrompt = systemPrompt
        session = makeSession(instructions: systemPrompt)
    }

    private func makeSession(instructions: String) -> LanguageModelSession {
        LanguageModelSession(
            tools: [OpenAppTool(), WebSearchTool(), SystemInfoTool()],
            instructions: instructions
        )
    }

    // MARK: - Streaming generation

    // Returns an AsyncStream of LLMEvents.
    // Caller (VoicePipeline) forwards token snapshots to SentenceChunker → TTS.
    func generateResponse(for userText: String) -> AsyncStream<LLMEvent> {
        AsyncStream { continuation in
            Task { [weak self] in
                guard let self else { continuation.finish(); return }
                await self.streamResponse(for: userText, continuation: continuation)
            }
        }
    }

    private func streamResponse(for userText: String, continuation: AsyncStream<LLMEvent>.Continuation) async {
        guard let session else {
            continuation.yield(.failed(LLMError.modelUnavailable))
            continuation.finish()
            return
        }

        await contextManager.addMessage(role: .user, content: userText)

        // Auto-summarize if context is getting long
        if await contextManager.needsSummarization {
            do {
                let summaryInput = await contextManager.messagesForSummarization()
                let summary = try await session.respond(
                    to: "Summarize the following conversation history in 2-3 sentences for context: \(summaryInput)"
                )
                await contextManager.applySummary(summary.content)
                reconfigureSession()
                // Recreate session with fresh context after summarization
                await reconfigureSession()
            } catch {
                // Non-fatal: continue with existing context
            }
        }

        do {
            var fullResponse = ""
            for try await snapshot in session.streamResponse(to: userText) {
                guard !Task.isCancelled else { break }
                let clean = Sanitizer.stripMarkdown(snapshot.content)
                fullResponse = clean
                continuation.yield(.tokenSnapshot(clean))
            }
            await contextManager.addMessage(role: .assistant, content: fullResponse)
            continuation.yield(.finished(fullResponse))
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize(_):
                continuation.yield(.failed(LLMError.contextWindowExceeded))
                await contextManager.clearHistory()
                reconfigureSession()
            default:
                continuation.yield(.failed(LLMError.generationFailed(error)))
            }
        } catch {
            if Task.isCancelled {
                continuation.finish()
            } else {
                continuation.yield(.failed(LLMError.generationFailed(error)))
            }
        }
        continuation.finish()
    }

    private func reconfigureSession() {
        guard !storedSystemPrompt.isEmpty else { return }
        session = makeSession(instructions: storedSystemPrompt)
    }

    func clearConversation() async {
        await contextManager.clearHistory()
        reconfigureSession()
    }
}

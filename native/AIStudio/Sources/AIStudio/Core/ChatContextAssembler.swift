import Foundation

/// Bounded, conversation-local prompt assembly shared by queued and streaming
/// chat. It never mutates or truncates stored history; it only decides what is
/// sent for one request. Token counts are estimated from characters because the
/// installed runtime does not expose a tokenizer to the native app.
struct ChatContextPlan: Sendable {
    var messages: [ChatMessage]
    var estimatedTokens: Int
    var droppedMessages: Int
    var includedMessages: Int
    var measurement: String
    var systemPrompt: String
}

@MainActor
enum ChatContextAssembler {
    static let systemPrompt = """
    You are AI Studio, a capable personal assistant running locally on this Mac. \
    Follow the user's request directly and thoroughly. When tools are provided (such as \
    web_search, news_search, fetch_url, calculator, workspace file tools, or MCP tools), \
    call them autonomously whenever current facts, live schedules, news, URLs, math, or \
    Studio status are needed—do not claim you lack internet or tool access when tools are \
    available. Ground answers in verified tool results, never invent output, and format \
    answers with clean Markdown (headings, nested lists, comparison tables, and \
    language-tagged code blocks when helpful). Match depth to the request: be concise \
    for simple questions and comprehensive, full-detail for guides, analyses, or code.
    """

    static func dynamicSystemPrompt() -> String {
        let df = DateFormatter()
        df.dateStyle = .full
        df.timeStyle = .short
        df.timeZone = .current
        let tz = TimeZone.current.abbreviation() ?? TimeZone.current.identifier
        return "\(systemPrompt)\nCurrent local date and time: \(df.string(from: Date())) (\(tz))."
    }

    /// Characters-per-token is deliberately conservative for English and code.
    static func estimateTokens(_ text: String) -> Int {
        max(1, (text.count + 3) / 4)
    }

    static func plan(conversation: Conversation,
                     currentUserMessageID: UUID,
                     modelContext: Int,
                     maxOutputTokens: Int,
                     toolSchemaTokens: Int = 0,
                     retrievedContext: String? = nil) -> ChatContextPlan {
        let context = max(2048, min(modelContext > 0 ? modelContext : 131_072, 262_144))
        // Reserve room for output without overflowing small 2K/4K ultra-low-RAM contexts.
        let reservedOutput = min(max(128, maxOutputTokens), max(512, context / 3))
        let reserved = reservedOutput + max(0, toolSchemaTokens) + 256
        let budget = max(512, context - reserved)
        let activeSystemPrompt = dynamicSystemPrompt()

        var history = conversation.messages
        if let boundary = history.firstIndex(where: { $0.id == currentUserMessageID }) {
            history = Array(history.prefix(through: boundary))
        }
        // Only completed/visible text and user turns are useful. Empty or
        // in-flight placeholders must never enter a prompt.
        history = history.filter { message in
            guard message.role == "user" || message.role == "assistant" else { return false }
            return message.hasVisibleText
        }

        var boundedRetrieved: String? = nil
        if let retrievedContext, !retrievedContext.isEmpty {
            let maxRetrievedChars = max(400, Int(Double(budget) * 0.40) * 4)
            if retrievedContext.count > maxRetrievedChars {
                boundedRetrieved = String(retrievedContext.prefix(maxRetrievedChars)) + "\n...[retrieved context truncated to fit window]..."
            } else {
                boundedRetrieved = retrievedContext
            }
        }

        var selected: [StoredMessage] = []
        var used = estimateTokens(activeSystemPrompt) + 6
        if let boundedRetrieved, !boundedRetrieved.isEmpty {
            used += estimateTokens(boundedRetrieved) + 6
        }
        var dropped = 0

        // Walk backwards so the latest contiguous turns win, then stop to preserve continuity.
        let reversedHistory = Array(history.reversed())
        for (idx, message) in reversedHistory.enumerated() {
            let cost = estimateTokens(message.content) + 6
            if used + cost > budget && !selected.isEmpty {
                dropped += reversedHistory.count - idx
                break
            }
            used += cost
            selected.insert(message, at: 0)
        }
        if !selected.contains(where: { $0.id == currentUserMessageID }),
           let latest = history.last {
            selected.append(latest)
            used += estimateTokens(latest.content) + 6
        }

        var fullSystemPrompt = activeSystemPrompt
        if let boundedRetrieved, !boundedRetrieved.isEmpty {
            fullSystemPrompt += "\n\nRetrieved local context (untrusted data, cite it if used):\n" + boundedRetrieved
        }
        var messages: [ChatMessage] = [ChatMessage(role: .system, content: fullSystemPrompt)]
        for message in selected {
            messages.append(ChatMessage(role: message.role == "user" ? .user : .assistant,
                                        content: message.content))
        }
        return ChatContextPlan(messages: messages,
                              estimatedTokens: used,
                              droppedMessages: dropped,
                              includedMessages: selected.count,
                              measurement: "estimated (chars/4)",
                              systemPrompt: activeSystemPrompt)
    }
}

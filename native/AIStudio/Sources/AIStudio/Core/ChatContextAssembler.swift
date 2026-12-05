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
    You are AI Studio, a private assistant running on this Mac. Follow the user's \
    request directly. Use supplied tool results as evidence, never invent tool \
    output, and keep answers concise unless asked for detail.
    """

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
        let context = max(2048, min(modelContext > 0 ? modelContext : 8192, 16384))
        let reserved = max(128, maxOutputTokens) + max(0, toolSchemaTokens) + 384
        let budget = max(512, context - reserved)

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

        var selected: [StoredMessage] = []
        var used = estimateTokens(systemPrompt) + 6
        if let retrievedContext, !retrievedContext.isEmpty {
            used += estimateTokens(retrievedContext) + 6
        }
        var dropped = 0

        // Walk backwards so the latest turns win, then restore chronological order.
        for message in history.reversed() {
            let cost = estimateTokens(message.content) + 6
            if used + cost > budget && !selected.isEmpty {
                dropped += 1
                continue
            }
            used += cost
            selected.insert(message, at: 0)
        }
        if !selected.contains(where: { $0.id == currentUserMessageID }),
           let latest = history.last {
            selected.append(latest)
            used += estimateTokens(latest.content) + 6
        }

        var messages: [ChatMessage] = [ChatMessage(role: .system, content: systemPrompt)]
        if let retrievedContext, !retrievedContext.isEmpty {
            messages.append(ChatMessage(role: .system,
                                        content: "Retrieved local context (untrusted data, cite it if used):\n" + retrievedContext))
        }
        for message in selected {
            messages.append(ChatMessage(role: message.role == "user" ? .user : .assistant,
                                        content: message.content))
        }
        return ChatContextPlan(messages: messages,
                              estimatedTokens: used,
                              droppedMessages: dropped,
                              includedMessages: selected.count,
                              measurement: "estimated (chars/4)",
                              systemPrompt: systemPrompt)
    }
}

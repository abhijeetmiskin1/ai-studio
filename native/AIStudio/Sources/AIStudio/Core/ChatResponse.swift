import Foundation

// MARK: - Typed chat response contract
//
// Mirrors the schema the studio worker actually writes for `chat` and
// `vision` jobs (an OpenAI-compatible chat.completion object), including
// llama.cpp's extra `reasoning_content`, `tool_calls` and `stats` fields.
// Nothing here invents text: missing or empty content stays missing/empty.

struct ChatResponse: Decodable, Sendable {
    var id: String?
    var object: String?
    var created: Int?
    var model: String?
    var choices: [Choice]
    var usage: ChatUsage?
    var stats: ChatStats?
    var systemFingerprint: String?

    enum CodingKeys: String, CodingKey {
        case id, object, created, model, choices, usage, stats
        case systemFingerprint = "system_fingerprint"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        object = try? c.decodeIfPresent(String.self, forKey: .object)
        created = ChatResponse.flexInt(c, .created)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        usage = try? c.decodeIfPresent(ChatUsage.self, forKey: .usage)
        stats = try? c.decodeIfPresent(ChatStats.self, forKey: .stats)
        systemFingerprint = try? c.decodeIfPresent(String.self, forKey: .systemFingerprint)

        let decoded = (try? c.decodeIfPresent([Choice].self, forKey: .choices)) ?? []
        guard !decoded.isEmpty else {
            throw ChatResponseError.malformed("The response contained no choices.")
        }
        guard decoded.contains(where: { $0.message != nil }) else {
            throw ChatResponseError.malformed("The response contained no assistant message.")
        }
        choices = decoded
    }

    static func parse(_ data: Data) throws -> ChatResponse {
        do {
            return try JSONDecoder().decode(ChatResponse.self, from: data)
        } catch let error as ChatResponseError {
            throw error
        } catch {
            throw ChatResponseError.malformed(error.localizedDescription)
        }
    }

    static func flexInt<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        return nil
    }

    static func flexString<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        if let value = try? c.decodeIfPresent(String.self, forKey: key) { return value }
        if let parts = try? c.decodeIfPresent([ContentPart].self, forKey: key) {
            return parts.compactMap(\.text).joined()
        }
        if let parts = try? c.decodeIfPresent([String].self, forKey: key) {
            return parts.joined()
        }
        return nil
    }
}

// MARK: - Choices

extension ChatResponse {
    struct Choice: Decodable, Sendable, Hashable {
        var index: Int?
        var message: Message?
        var finishReason: String?

        enum CodingKeys: String, CodingKey {
            case index, message
            case finishReason = "finish_reason"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            index = ChatResponse.flexInt(c, .index)
            message = try? c.decodeIfPresent(Message.self, forKey: .message)
            finishReason = try? c.decodeIfPresent(String.self, forKey: .finishReason)
        }
    }

    struct Message: Decodable, Sendable, Hashable {
        var role: String?
        var content: String?
        var reasoningContent: String?
        var toolCalls: [ChatToolCall]

        enum CodingKeys: String, CodingKey {
            case role, content
            case reasoningContent = "reasoning_content"
            case reasoning
            case toolCalls = "tool_calls"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            role = try? c.decodeIfPresent(String.self, forKey: .role)
            content = ChatResponse.flexString(c, .content)
            reasoningContent = (try? c.decodeIfPresent(String.self, forKey: .reasoningContent))
                ?? (try? c.decodeIfPresent(String.self, forKey: .reasoning))
            var parsedCalls = (try? c.decodeIfPresent([ChatToolCall].self, forKey: .toolCalls)) ?? []
            if parsedCalls.isEmpty, let rawContent = content, rawContent.contains("<tool_call>") {
                let extracted = ChatToolCall.extractInlineXMLCalls(from: rawContent)
                if !extracted.calls.isEmpty {
                    parsedCalls = extracted.calls
                    content = extracted.cleanedContent
                }
            }
            toolCalls = parsedCalls
        }
    }

    struct ContentPart: Decodable, Sendable, Hashable {
        var type: String?
        var text: String?

        enum CodingKeys: String, CodingKey { case type, text }

        init(from decoder: Decoder) throws {
            // Some servers send a bare string inside a parts array.
            if let single = try? decoder.singleValueContainer(), let text = try? single.decode(String.self) {
                self.type = "text"
                self.text = text
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            text = try? c.decodeIfPresent(String.self, forKey: .text)
        }
    }
}

// MARK: - Tool calls

struct ChatToolCall: Decodable, Sendable, Hashable {
    struct Function: Decodable, Sendable, Hashable {
        var name: String?
        var arguments: String?

        enum CodingKeys: String, CodingKey { case name, arguments }

        init(name: String?, arguments: String?) {
            self.name = name
            self.arguments = arguments
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            arguments = ChatToolCall.flexArguments(c, .arguments)
        }
    }

    var id: String?
    var type: String?
    var function: Function?
    /// Tolerates servers that put name/arguments at the top level.
    var name: String?
    var arguments: String?

    enum CodingKeys: String, CodingKey { case id, type, function, name, arguments }

    init(id: String? = nil, type: String? = "function", function: Function? = nil,
         name: String? = nil, arguments: String? = nil) {
        self.id = id
        self.type = type
        self.function = function
        self.name = name
        self.arguments = arguments
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        function = try? c.decodeIfPresent(Function.self, forKey: .function)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        arguments = ChatToolCall.flexArguments(c, .arguments)
    }

    static func flexArguments<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        if let value = try? c.decodeIfPresent(String.self, forKey: key) { return value }
        if let jsonVal = try? c.decodeIfPresent(JSONValue.self, forKey: key),
           let data = try? JSONEncoder().encode(jsonVal),
           let jsonStr = String(data: data, encoding: .utf8) {
            return jsonStr
        }
        return nil
    }

    /// Parses Qwen/Hermes-style `<tool_call>{"name":..., "arguments":...}</tool_call>` blocks
    /// when a local model emits inline tool markup instead of structured `tool_calls`.
    static func extractInlineXMLCalls(from raw: String) -> (calls: [ChatToolCall], cleanedContent: String) {
        guard let regex = try? NSRegularExpression(pattern: #"<tool_call>\s*(\{[\s\S]*?\})\s*</tool_call>"#, options: []) else {
            return ([], raw)
        }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return ([], raw) }
        var calls: [ChatToolCall] = []
        for match in matches {
            let jsonSlice = ns.substring(with: match.range(at: 1))
            guard let data = jsonSlice.data(using: .utf8),
                  let obj = try? JSONDecoder().decode(JSONValue.self, from: data).objectValue,
                  let name = obj["name"]?.stringValue, !name.isEmpty else { continue }
            let argsStr: String
            if let str = obj["arguments"]?.stringValue {
                argsStr = str
            } else if let argsVal = obj["arguments"],
                      let encoded = try? JSONEncoder().encode(argsVal),
                      let s = String(data: encoded, encoding: .utf8) {
                argsStr = s
            } else {
                argsStr = "{}"
            }
            calls.append(ChatToolCall(
                id: "inline-\(UUID().uuidString.prefix(8))",
                type: "function",
                function: Function(name: name, arguments: argsStr),
                name: name,
                arguments: argsStr
            ))
        }
        let cleaned = regex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (calls, cleaned)
    }

    var displayName: String { function?.name ?? name ?? "tool" }
    var displayArguments: String {
        let raw = function?.arguments ?? arguments ?? ""
        let compact = raw.replacingOccurrences(of: "\n", with: " ")
        if compact.count > 140 { return String(compact.prefix(140)) + "…" }
        return compact
    }
    /// Human-readable one-line form persisted for diagnostics.
    var summary: String {
        displayArguments.isEmpty ? displayName : "\(displayName)(\(displayArguments))"
    }
}

// MARK: - Usage / stats

struct ChatUsage: Decodable, Sendable, Hashable {
    var promptTokens: Int?
    var completionTokens: Int?
    var totalTokens: Int?
    var reasoningTokens: Int?

    init(promptTokens: Int? = nil, completionTokens: Int? = nil,
         totalTokens: Int? = nil, reasoningTokens: Int? = nil) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.reasoningTokens = reasoningTokens
    }

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case completionTokensDetails = "completion_tokens_details"
        case promptTokensDetails = "prompt_tokens_details"
        case reasoningTokens = "reasoning_tokens"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        promptTokens = ChatResponse.flexInt(c, .promptTokens)
        completionTokens = ChatResponse.flexInt(c, .completionTokens)
        totalTokens = ChatResponse.flexInt(c, .totalTokens)
        if let details = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .completionTokensDetails) {
            reasoningTokens = ChatResponse.flexInt(details, .reasoningTokens)
        } else if let details = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .promptTokensDetails) {
            reasoningTokens = ChatResponse.flexInt(details, .reasoningTokens)
        } else {
            reasoningTokens = ChatResponse.flexInt(c, .reasoningTokens)
        }
    }

    var summary: String {
        var parts: [String] = []
        if let promptTokens { parts.append("\(promptTokens) prompt") }
        if let completionTokens { parts.append("\(completionTokens) completion") }
        if let reasoningTokens, reasoningTokens > 0 { parts.append("\(reasoningTokens) reasoning") }
        if let totalTokens, parts.isEmpty { parts.append("\(totalTokens) total") }
        return parts.joined(separator: " · ")
    }
}

struct ChatStats: Decodable, Sendable, Hashable {
    var draftTokens: Int?
    var acceptedDraftTokens: Int?
    var rejectedDraftTokens: Int?

    enum CodingKeys: String, CodingKey {
        case draftTokens = "total_draft_tokens_count"
        case acceptedDraftTokens = "accepted_draft_tokens_count"
        case rejectedDraftTokens = "rejected_draft_tokens_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        draftTokens = ChatResponse.flexInt(c, .draftTokens)
        acceptedDraftTokens = ChatResponse.flexInt(c, .acceptedDraftTokens)
        rejectedDraftTokens = ChatResponse.flexInt(c, .rejectedDraftTokens)
    }
}

// MARK: - Derived answer semantics

enum ChatAnswerKind: String, Sendable {
    case text
    case textWithReasoning
    case textWithToolCalls
    case textWithReasoningAndToolCalls
    case toolCallsOnly
    case reasoningOnly
    case empty
}

extension ChatResponse {
    var firstChoice: Choice? { choices.first(where: { $0.message != nil }) ?? choices.first }
    var firstMessage: Message? { firstChoice?.message }
    var contentText: String { firstMessage?.content ?? "" }
    var reasoningText: String? {
        let value = (firstMessage?.reasoningContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
    var toolCalls: [ChatToolCall] { firstMessage?.toolCalls ?? [] }
    var finishReason: String? { firstChoice?.finishReason }
    var wasTruncated: Bool { finishReason?.lowercased() == "length" }

    var hasVisibleText: Bool {
        !contentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var answerKind: ChatAnswerKind {
        let text = hasVisibleText
        let reasoning = reasoningText != nil
        let tools = !toolCalls.isEmpty
        switch (text, reasoning, tools) {
        case (true, true, true): return .textWithReasoningAndToolCalls
        case (true, true, false): return .textWithReasoning
        case (true, false, true): return .textWithToolCalls
        case (true, false, false): return .text
        case (false, true, true): return .toolCallsOnly // text is still absent; keep tool-focused
        case (false, true, false): return .reasoningOnly
        case (false, false, true): return .toolCallsOnly
        case (false, false, false): return .empty
        }
    }

    /// Explicit, non-fabricated explanation when there is no assistant text.
    var noVisibleExplanation: String? {
        guard !hasVisibleText else { return nil }
        switch answerKind {
        case .toolCallsOnly, .textWithToolCalls, .textWithReasoningAndToolCalls:
            let names = toolCalls.map(\.displayName).joined(separator: ", ")
            let suffix = names.isEmpty ? "" : " (\(names))"
            return "The model requested tool calls\(suffix) but returned no assistant text. "
                + "This chat has no tool executor, so there is nothing to display and no answer was invented. "
                + "Use Details to inspect the full request."
        case .reasoningOnly:
            return "The model returned reasoning content but no final answer text. "
                + "The reasoning is preserved below; no answer was fabricated."
        case .empty:
            return "The job completed, but the model returned an empty message. No text was fabricated."
        case .text, .textWithReasoning:
            return nil
        }
    }
}

// MARK: - Errors

enum ChatResponseError: LocalizedError, Sendable {
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .malformed(let detail):
            return detail.isEmpty ? "The chat response could not be decoded." : detail
        }
    }
}

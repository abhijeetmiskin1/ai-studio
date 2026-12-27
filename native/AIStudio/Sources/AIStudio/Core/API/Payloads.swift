import Foundation

// MARK: - Chat

struct ChatMessage: Codable, Sendable, Identifiable, Hashable {
    enum Role: String, Codable, Sendable { case system, user, assistant, tool }
    var role: Role
    var content: String
    var imagePath: String?
    var toolCalls: [ChatWireToolCall]?
    var toolCallID: String?
    var name: String?
    var id = UUID()
    enum CodingKeys: String, CodingKey {
        case role, content, name
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
    }
    init(role: Role, content: String, imagePath: String? = nil,
         toolCalls: [ChatWireToolCall]? = nil, toolCallID: String? = nil,
         name: String? = nil) {
        self.role = role; self.content = content; self.imagePath = imagePath
        self.toolCalls = toolCalls; self.toolCallID = toolCallID; self.name = name
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decode(Role.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        imagePath = nil
        toolCalls = try c.decodeIfPresent([ChatWireToolCall].self, forKey: .toolCalls)
        toolCallID = try c.decodeIfPresent(String.self, forKey: .toolCallID)
        name = try c.decodeIfPresent(String.self, forKey: .name)
    }
}

/// Minimal JSON value used for tool schemas and arguments.
enum JSONValue: Codable, Sendable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "unsupported JSON") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
}

struct ChatTool: Codable, Sendable, Hashable {
    struct Function: Codable, Sendable, Hashable {
        var name: String
        var description: String
        var parameters: JSONValue
    }
    var type = "function"
    var function: Function
}

struct ChatWireToolCall: Codable, Sendable, Hashable {
    struct Function: Codable, Sendable, Hashable {
        var name: String
        var arguments: String
    }
    var id: String
    var type = "function"
    var function: Function
}

struct ChatPayload: Codable, Sendable {    var messages: [ChatMessage]
    var max_tokens: Int
    var reasoning_effort: String
    var calc_expr: String?
    var tools: [ChatTool]?
    var tool_choice: String?
    var context_tokens: Int?
    var context_dropped: Int?
    var context_source: String?

    init(messages: [ChatMessage], max_tokens: Int, reasoning_effort: String,
         calc_expr: String? = nil, tools: [ChatTool]? = nil,
         tool_choice: String? = nil, context_tokens: Int? = nil,
         context_dropped: Int? = nil, context_source: String? = nil) {
        self.messages = messages
        self.max_tokens = max_tokens
        self.reasoning_effort = reasoning_effort
        self.calc_expr = calc_expr
        self.tools = tools
        self.tool_choice = tool_choice
        self.context_tokens = context_tokens
        self.context_dropped = context_dropped
        self.context_source = context_source
    }
}

struct RAGQueryPayload: Codable, Sendable {
    var query: String
    var collection: String
    var k: Int
    var tool_execution: Bool? = nil
}

// MARK: - Creative

struct ImagePayload: Codable, Sendable {
    var prompt: String
    var width: Int
    var height: Int
    var steps: Int
    var seed: Int
}

struct ImageEditPayload: Codable, Sendable {
    var image: String
    var prompt: String
    var steps: Int
    var seed: Int
}

struct TTSPayload: Codable, Sendable {
    var text: String
    var voice: String
    var lang_code: String
}

struct STTPayload: Codable, Sendable {
    var audio: String
    var language: String
}

struct MusicPayload: Codable, Sendable {
    var caption: String
    var duration: Int
    var steps: Int
    var lyrics: String?
}

struct AudioOpPayload: Codable, Sendable {
    var op: String
    var input: String?
    var format: String?
    var rate: Int?
    var at: Int?
    var inputs: [String]?
}

struct RAGPayload: Codable, Sendable {
    var query: String?
    var path: String?
    var collection: String
    var k: Int?
    var model: String?
}

struct CodegenPayload: Codable, Sendable {
    var task: String
    var tests: String?
    var rounds: Int
}

struct VisionPayload: Codable, Sendable {
    var image: String
    var prompt: String
}

struct ModePayload: Codable, Sendable { var mode: String }
struct LoadPayload: Codable, Sendable {
    var context: Int
    var parallel: Int
    var ttl: Int
    var low_ram: Bool? = nil
    var power_profile: String? = nil
    var flash_attention: Bool? = nil
    var eval_batch_size: Int? = nil
    var offload_kv_cache_to_gpu: Bool? = nil
    var kv_cache_quantization: String? = nil
    var unload_others: Bool? = nil
}
struct EmptyPayload: Codable, Sendable {}

struct JobRequest<P: Encodable & Sendable>: Encodable, Sendable {
    var capability: String
    var model: String
    var payload: P
}

// MARK: - Calculator

struct CalcRequest: Codable, Sendable {
    var op: String
    var expr: String? = nil
    var value: String? = nil
    var from: String? = nil
    var to: String? = nil
    var from_base: Int? = nil
    var to_base: Int? = nil
    var values: [Double]? = nil
    var metrics: [String]? = nil
    var action: String? = nil
    var symbol: String? = nil
    var a: [[Double]]? = nil
    var b: [[Double]]? = nil
    var claimed: String? = nil
    var tolerance: Double? = nil
}

// MARK: - OpenAI-compatible (gateway)

struct OAIMessage: Codable, Sendable {
    enum Role: String, Codable, Sendable { case system, user, assistant }
    struct ContentPart: Codable, Sendable {
        var type: String
        var text: String?
        var image_url: ImageURL?
        struct ImageURL: Codable, Sendable { var url: String }
    }
    var role: Role
    var content: String
}

struct OAIRequest: Codable, Sendable {
    var model: String
    var messages: [OAIMessage]
    var max_tokens: Int
    var temperature: Double
    var reasoning_effort: String
    var stream: Bool
}

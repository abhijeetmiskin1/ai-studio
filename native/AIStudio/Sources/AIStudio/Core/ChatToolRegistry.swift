import Foundation

/// Deterministic tool selection + strict argument validation. Only read-only
/// tools are exposed here; execution stays in ChatRuntime and never runs shell
/// text produced by the model.
struct ToolSelection: Sendable {
    var specs: [ChatTool]
    var names: Set<String>
    var reason: String
    var schemaTokenEstimate: Int
}

struct ToolOutcome: Sendable {
    var name: String
    var content: String
    var durationMs: Int
    var citations: [String]
    var artifactPath: String? = nil
    var artifactType: String? = nil
    var artifactID: String? = nil
}

enum ChatToolRegistry {
    static let maxRounds = 6
    static let maxRepairs = 1

    private static func string(_ value: String) -> JSONValue { .string(value) }

    private static var calculator: ChatTool {
        ChatTool(function: .init(
            name: "calculator",
            description: "Evaluate one deterministic arithmetic expression. Use for exact math instead of mental arithmetic.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "expression": .object([
                        "type": string("string"),
                        "description": string("Arithmetic expression using digits, parentheses and + - * / % ^."),
                    ]),
                ]),
                "required": .array([.string("expression")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var knowledgeSearch: ChatTool {
        ChatTool(function: .init(
            name: "knowledge_search",
            description: "Search the user's locally indexed notes and return numbered cited passages. Use when the answer may be in their documents.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "query": .object([
                        "type": string("string"),
                        "description": string("Specific search query."),
                    ]),
                    "collection": .object([
                        "type": string("string"),
                        "description": string("Optional local collection name; defaults to 'studio'."),
                    ]),
                    "k": .object([
                        "type": string("integer"),
                        "description": string("Number of passages, 1-8; defaults to 4."),
                    ]),
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static func creativeTool(name: String, description: String, properties: [String: JSONValue], required: [String]) -> ChatTool {
        var props: [String: JSONValue] = [
            "type": string("object"),
            "properties": .object(properties),
            "required": .array(required.map { .string($0) }),
            "additionalProperties": .bool(false),
        ]
        props["idempotency_key"] = .object(["type": string("string"), "description": string("Optional retry-safe key.")])
        return ChatTool(function: .init(name: name, description: description, parameters: .object(props)))
    }

    private static var generateImage: ChatTool {
        creativeTool(name: "generate_image", description: "Generate an image with the local Z-Image Turbo runtime. Returns an artifact reference.",
            properties: [
                "prompt": .object(["type": string("string"), "description": string("Image description.")]),
                "width": .object(["type": string("integer"), "description": string("128-1536; default 768.")]),
                "height": .object(["type": string("integer"), "description": string("128-1536; default 768.")]),
                "steps": .object(["type": string("integer"), "description": string("1-50; default 8.")]),
                "seed": .object(["type": string("integer"), "description": string("Optional integer seed.")]),
            ], required: ["prompt"])
    }
    private static var editImage: ChatTool {
        creativeTool(name: "edit_image", description: "Edit a studio-authorised image with FLUX.2 Klein. Returns an artifact reference.",
            properties: [
                "image": .object(["type": string("string"), "description": string("Studio-owned image path.")]),
                "prompt": .object(["type": string("string"), "description": string("Edit instruction.")]),
                "steps": .object(["type": string("integer"), "description": string("1-50; default 8.")]),
                "seed": .object(["type": string("integer"), "description": string("Optional integer seed.")]),
            ], required: ["image", "prompt"])
    }
    private static var generateSpeech: ChatTool {
        creativeTool(name: "generate_speech", description: "Generate speech locally with Qwen3-TTS or Kokoro. Returns an audio artifact.",
            properties: [
                "text": .object(["type": string("string"), "description": string("Text to speak.")]),
                "model": .object(["type": string("string"), "description": string("qwen3-tts or kokoro.")]),
                "voice": .object(["type": string("string"), "description": string("Voice name; Kokoro defaults to af_bella.")]),
                "lang_code": .object(["type": string("string"), "description": string("Language code; default en.")]),
            ], required: ["text"])
    }
    private static var generateMusic: ChatTool {
        creativeTool(name: "generate_music", description: "Generate a short instrumental with ACE-Step. Returns an audio artifact.",
            properties: [
                "caption": .object(["type": string("string"), "description": string("Music description.")]),
                "duration": .object(["type": string("integer"), "description": string("3-60 seconds; default 10.")]),
                "steps": .object(["type": string("integer"), "description": string("1-50; default 8.")]),
            ], required: ["caption"])
    }
    private static var transcribeAudio: ChatTool {
        creativeTool(name: "transcribe_audio", description: "Transcribe studio-authorised audio with Whisper. Returns a transcript artifact.",
            properties: [
                "audio": .object(["type": string("string"), "description": string("Studio-owned audio path.")]),
                "language": .object(["type": string("string"), "description": string("Language code; default en.")]),
            ], required: ["audio"])
    }

    static let gatewayToolNames: Set<String> = [
        "fetch_url", "extract_links", "web_search", "news_search",
        "fs_list_dir", "fs_read_file", "fs_search_files", "github_repo_info",
    ]

    private static var fetchURLTool: ChatTool {
        ChatTool(function: .init(
            name: "fetch_url",
            description: "Fetch a public HTTP(S) webpage or PDF URL with SSRF protection and extract readable text/Markdown.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "url": .object(["type": string("string"), "description": string("Public http:// or https:// URL to fetch.")]),
                    "max_chars": .object(["type": string("integer"), "description": string("Optional max characters (500-40000; default 12000).")]),
                ]),
                "required": .array([.string("url")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var extractLinksTool: ChatTool {
        ChatTool(function: .init(
            name: "extract_links",
            description: "Fetch a public HTTP(S) webpage and return its extracted outbound HTTP(S) links and headings.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "url": .object(["type": string("string"), "description": string("Public http:// or https:// URL.")]),
                ]),
                "required": .array([.string("url")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var webSearchTool: ChatTool {
        ChatTool(function: .init(
            name: "web_search",
            description: "Search the live web for current information, documentation, facts, or URLs.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "query": .object(["type": string("string"), "description": string("Web search query.")]),
                    "count": .object(["type": string("integer"), "description": string("Number of results (1-10; default 5).")]),
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var newsSearchTool: ChatTool {
        ChatTool(function: .init(
            name: "news_search",
            description: "Search recent news articles on a topic.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "query": .object(["type": string("string"), "description": string("News search query.")]),
                    "count": .object(["type": string("integer"), "description": string("Number of results (1-10; default 5).")]),
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var fsListDirTool: ChatTool {
        ChatTool(function: .init(
            name: "fs_list_dir",
            description: "List files and subdirectories inside an approved local workspace path.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "path": .object(["type": string("string"), "description": string("Directory path inside the AI Studio workspace.")]),
                    "limit": .object(["type": string("integer"), "description": string("Max entries (default 100).")]),
                ]),
                "required": .array([.string("path")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var fsReadFileTool: ChatTool {
        ChatTool(function: .init(
            name: "fs_read_file",
            description: "Read a UTF-8 text file inside an approved local workspace path.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "path": .object(["type": string("string"), "description": string("File path inside the AI Studio workspace.")]),
                    "max_chars": .object(["type": string("integer"), "description": string("Max characters (default 12000).")]),
                ]),
                "required": .array([.string("path")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var fsSearchFilesTool: ChatTool {
        ChatTool(function: .init(
            name: "fs_search_files",
            description: "Search for files matching a glob pattern inside an approved local workspace directory.",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "root": .object(["type": string("string"), "description": string("Root directory path to search.")]),
                    "pattern": .object(["type": string("string"), "description": string("Glob pattern like '*.py' or '*.swift'.")]),
                    "limit": .object(["type": string("integer"), "description": string("Max matches (default 50).")]),
                ]),
                "required": .array([.string("root"), .string("pattern")]),
                "additionalProperties": .bool(false),
            ])))
    }

    private static var githubRepoInfoTool: ChatTool {
        ChatTool(function: .init(
            name: "github_repo_info",
            description: "Fetch public GitHub repository metadata (stars, language, description, default branch).",
            parameters: .object([
                "type": string("object"),
                "properties": .object([
                    "owner": .object(["type": string("string"), "description": string("GitHub organization or username.")]),
                    "repo": .object(["type": string("string"), "description": string("Repository name.")]),
                ]),
                "required": .array([.string("owner"), .string("repo")]),
                "additionalProperties": .bool(false),
            ])))
    }

    /// Autonomous Gemini/ChatGPT-style tool selection: attaches relevant
    /// built-in ToolGateway tools and ranked MCP tools whenever the prompt
    /// references URLs, live web facts, files, GitHub, media, math, or Studio MCPs,
    /// or when the user toggles Web Search on.
    static func select(for text: String, forceWebSearch: Bool = false) -> ToolSelection {
        let lower = text.lowercased()
        let asksMath = containsAny(lower, ["calculate", "compute", "arithmetic", "calculator tool",
                                           "use the calculator", "sum of", "product of", "exact math"])
        let asksKnowledge = containsAny(lower, ["knowledge", "document", "documents", "notes", "notebook",
                                                "look up", "lookup", "search my", "according to", "cite",
                                                "citation", "rag", "local files", "readme", "setup guide"])
        let asksURL = containsAny(lower, ["http://", "https://", "www.", ".pdf", "fetch ", "download ",
                                          "webpage", "web page", "website", "open link", "read link",
                                          "extract links", "from this url", "this url", "the url"])
        let asksWeb = forceWebSearch || containsAny(lower, [
            "deep research", "research ", "investigate", "look up online", "find sources", "with sources",
            "web search", "search the web", "search online", "search google", "google ",
            "latest news", "today's news", "breaking news", "weather", "forecast",
            "stock price", "share price", "live score", "match score",
            "upcoming match", "fixture", "today's", "yesterday's",
            "who won", "what happened today", "latest release",
            "recent ", "current ", "latest ", "up to date", "2025", "2026", "compare ", "benchmark",
            "cricket score", "ipl ", "world cup", "fifa", "nba ", "nfl ",
            "points table", "standings", "election result", "bitcoin price", "btc price",
            "gold rate", "nifty", "sensex", "exchange rate", "box office",
            "current ceo of", "current president of", "current prime minister"
        ])
        let asksFS = containsAny(lower, ["list files", "list dir", "read file", "inspect file", "search files",
                                         "find files", "workspace files"])
        let asksGitHub = containsAny(lower, ["github repo", "github repository", "github.com/"])
        let asksImage = containsAny(lower, ["generate an image", "generate image", "draw an image", "create an image", "make an image"])
        let asksEdit = containsAny(lower, ["edit this image", "edit the image", "edit image", "modify this image"])
        let asksSpeech = containsAny(lower, ["say this aloud", "speak this", "read this aloud", "generate speech", "text to speech"])
        let asksMusic = containsAny(lower, ["generate music", "make music", "compose music", "generate a song"])
        let asksTranscribe = containsAny(lower, ["transcribe this", "transcription of", "speech to text"])
        let asksMCP = containsAny(lower, ["mcp", "tool server", "use a tool", "call a tool",
                                          "studio capabilities", "model status", "loaded models", "available models",
                                          "studio status", "resource status", "shuttrr", "colab", "my jobs", "my artifacts"])
        var specs: [ChatTool] = []
        var reason: [String] = []
        if asksWeb {
            specs.append(webSearchTool)
            specs.append(newsSearchTool)
            reason.append("web search")
        }
        if asksURL || asksWeb {
            specs.append(fetchURLTool)
            if asksURL { specs.append(extractLinksTool) }
            reason.append("web fetch")
        }
        if asksFS {
            specs.append(fsListDirTool)
            specs.append(fsReadFileTool)
            specs.append(fsSearchFilesTool)
            reason.append("workspace files")
        }
        if asksGitHub {
            specs.append(githubRepoInfoTool)
            reason.append("github")
        }
        if asksMath { specs.append(calculator); reason.append("arithmetic") }
        if asksKnowledge { specs.append(knowledgeSearch); reason.append("local knowledge") }
        if asksEdit { specs.append(editImage); reason.append("image edit") } else if asksImage { specs.append(generateImage); reason.append("image generation") }
        if asksMusic { specs.append(generateMusic); reason.append("music") } else if asksSpeech { specs.append(generateSpeech); reason.append("speech") }
        if asksTranscribe { specs.append(transcribeAudio); reason.append("transcription") }

        let shouldAttachMCP = asksMCP || asksURL || asksWeb || asksKnowledge || asksMath || asksImage || asksSpeech || asksMusic || asksTranscribe
        if shouldAttachMCP {
            let promptTokens = Set(lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 })
            let allMCP = MCPRegistry.shared.toolSpecs()
            let priorityTools = Set(["list_capabilities", "get_model_status", "get_resource_status", "list_unified_models", "list_providers"])
            let ranked = allMCP.sorted { lhs, rhs in
                func score(_ spec: MCPToolSpec) -> Int {
                    var s = priorityTools.contains(spec.toolName) ? 5 : 0
                    let hay = "\(spec.serverName) \(spec.toolName) \(spec.description)".lowercased()
                    for tok in promptTokens where hay.contains(tok) { s += 3 }
                    return s
                }
                let ls = score(lhs), rs = score(rhs)
                if ls != rs { return ls > rs }
                return lhs.qualifiedName < rhs.qualifiedName
            }
            let mcp = ranked.prefix(6).map {
                ChatTool(function: .init(
                    name: $0.qualifiedName,
                    description: $0.description.isEmpty ? "MCP tool on \($0.serverName)." : $0.description,
                    parameters: .object($0.inputSchema)
                ))
            }
            specs.append(contentsOf: mcp)
            if !mcp.isEmpty { reason.append("MCP tools") }
        }
        if specs.count > 8 { specs = Array(specs.prefix(8)) }
        let names = Set(specs.map(\.function.name))
        return ToolSelection(specs: specs, names: names,
                             reason: reason.isEmpty ? "no tool needed" : reason.joined(separator: " + "),
                             schemaTokenEstimate: specs.count * 220)
    }

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private static func intArg(_ value: JSONValue?, default def: Int, min lo: Int, max hi: Int) -> Int? {
        guard let value else { return def }
        guard case .number(let number) = value else { return nil }
        let n = Int(number)
        return (lo...hi).contains(n) ? n : nil
    }

    static func parseArguments(_ raw: String) -> [String: JSONValue]? {
        guard let data = raw.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              let object = value.objectValue else { return nil }
        return object
    }

    enum Validation: Sendable {
        case valid(name: String, args: [String: JSONValue], canonical: String)
        case invalid(String)
    }

    /// BUG-0006 fix: Reject relative traversals, home tilde, null bytes, and absolute paths
    /// outside the studio-authorised workspace directories.
    static func isSafeStudioPath(_ rawPath: String) -> Bool {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(".."),
              !trimmed.contains("\0"),
              !trimmed.hasPrefix("~") else {
            return false
        }
        if trimmed.hasPrefix("/") {
            let std = URL(fileURLWithPath: trimmed).standardizedFileURL.path
            let home = NSHomeDirectory()
            let allowedPrefixes = [
                StudioPaths.dataRoot.path + "/",
                home + "/AppData/Ai studio/",
                home + "/AI-Studio/",
            ]
            return allowedPrefixes.contains { std.hasPrefix($0) }
        }
        return true
    }

    static func validate(
        callName: String,
        rawArguments: String,
        allowed: Set<String>,
        mcpSpecs: [MCPToolSpec]? = nil
    ) -> Validation {
        guard allowed.contains(callName) else {
            return .invalid("Unknown or unauthorised tool '\(callName)'.")
        }
        guard let args = parseArguments(rawArguments) else {
            return .invalid("Tool arguments were not a JSON object.")
        }
        // BUG-0004 fix: Validate advertised mcp__* tools against registered specs & required schema keys.
        if callName.hasPrefix("mcp__") {
            let specs = mcpSpecs ?? MCPRegistry.shared.toolSpecs()
            guard let spec = specs.first(where: { $0.qualifiedName == callName }) else {
                return .invalid("MCP tool '\(callName)' is not registered or its server is not approved.")
            }
            if case .array(let reqArr) = spec.inputSchema["required"] {
                let requiredKeys = reqArr.compactMap(\.stringValue)
                for reqKey in requiredKeys where args[reqKey] == nil {
                    return .invalid("MCP tool '\(callName)' requires argument '\(reqKey)'.")
                }
            }
            let sortedKeys = args.keys.sorted().map { "\($0)=\(args[$0]!)" }.joined(separator: "&")
            return .valid(name: callName, args: args, canonical: "\(callName)|\(sortedKeys)")
        }
        switch callName {
        case "calculator":
            guard args.keys.allSatisfy({ $0 == "expression" }),
                  let expression = args["expression"]?.stringValue else {
                return .invalid("calculator requires exactly one string 'expression'.")
            }
            let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 160,
                  trimmed.range(of: #"^[0-9eE+\-*/%^().\s]+$"#, options: .regularExpression) != nil else {
                return .invalid("calculator expression contains unsupported characters or is too long.")
            }
            return .valid(name: callName, args: ["expression": .string(trimmed)],
                          canonical: "calculator|" + trimmed)
        case "knowledge_search":
            guard args.keys.allSatisfy({ ["query", "collection", "k"].contains($0) }),
                  let query = args["query"]?.stringValue else {
                return .invalid("knowledge_search requires a string 'query'.")
            }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 500 else {
                return .invalid("knowledge_search query must be 1-500 characters.")
            }
            if let collection = args["collection"], collection.stringValue == nil {
                return .invalid("knowledge_search 'collection' must be a string.")
            }
            if let k = args["k"] {
                guard case .number(let number) = k, (1...8).contains(Int(number)) else {
                    return .invalid("knowledge_search 'k' must be an integer from 1 to 8.")
                }
            }
            let collection = args["collection"]?.stringValue ?? "studio"
            let k = args["k"].flatMap { value -> Int? in
                if case .number(let n) = value { return Int(n) }
                return nil
            } ?? 4
            let canonical = "knowledge_search|\(collection)|\(k)|\(trimmed)"
            return .valid(name: callName,
                          args: ["query": .string(trimmed), "collection": .string(collection), "k": .number(Double(k))],
                          canonical: canonical)
        case "generate_image":
            guard args.keys.allSatisfy({ ["prompt", "width", "height", "steps", "seed", "idempotency_key"].contains($0) }),
                  let prompt = args["prompt"]?.stringValue else {
                return .invalid("generate_image requires a string 'prompt'.")
            }
            let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 1000 else { return .invalid("Image prompt must be 1-1000 characters.") }
            let width = intArg(args["width"], default: 768, min: 128, max: 1536)
            let height = intArg(args["height"], default: 768, min: 128, max: 1536)
            let steps = intArg(args["steps"], default: 8, min: 1, max: 50)
            let seed = intArg(args["seed"], default: 42, min: 0, max: 2_000_000_000)
            guard width != nil, height != nil, steps != nil, seed != nil else {
                return .invalid("Image dimensions, steps or seed are out of range.")
            }
            return .valid(name: callName, args: [
                "prompt": .string(text), "width": .number(Double(width!)),
                "height": .number(Double(height!)), "steps": .number(Double(steps!)),
                "seed": .number(Double(seed!))],
                canonical: "generate_image|\(width!)|\(height!)|\(steps!)|\(seed!)|\(text)")
        case "edit_image":
            guard args.keys.allSatisfy({ ["image", "prompt", "steps", "seed", "idempotency_key"].contains($0) }),
                  let image = args["image"]?.stringValue, let prompt = args["prompt"]?.stringValue else {
                return .invalid("edit_image requires 'image' and 'prompt' strings.")
            }
            guard Self.isSafeStudioPath(image), !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .invalid("edit_image requires a safe studio image path and a non-empty prompt.")
            }
            let steps = intArg(args["steps"], default: 8, min: 1, max: 50)
            let seed = intArg(args["seed"], default: 42, min: 0, max: 2_000_000_000)
            guard steps != nil, seed != nil else { return .invalid("Image edit steps or seed are out of range.") }
            return .valid(name: callName, args: ["image": .string(image), "prompt": .string(prompt),
                "steps": .number(Double(steps!)), "seed": .number(Double(seed!))],
                canonical: "edit_image|\(image)|\(steps!)|\(seed!)|\(prompt)")
        case "generate_speech":
            guard args.keys.allSatisfy({ ["text", "model", "voice", "lang_code", "idempotency_key"].contains($0) }),
                  let text = args["text"]?.stringValue else {
                return .invalid("generate_speech requires a string 'text'.")
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 4000 else {
                return .invalid("Speech text must be 1-4000 characters.")
            }
            let model = args["model"]?.stringValue ?? "qwen3-tts"
            guard ["qwen3-tts", "kokoro"].contains(model) else { return .invalid("Speech model must be qwen3-tts or kokoro.") }
            let voice = args["voice"]?.stringValue ?? (model == "kokoro" ? "af_bella" : "serena")
            let lang = args["lang_code"]?.stringValue ?? "en"
            guard lang.count == 2 else { return .invalid("Language code must be two letters.") }
            return .valid(name: callName, args: ["text": .string(text), "model": .string(model),
                "voice": .string(voice), "lang_code": .string(lang)],
                canonical: "generate_speech|\(model)|\(voice)|\(lang)|\(text)")
        case "generate_music":
            guard args.keys.allSatisfy({ ["caption", "duration", "steps", "idempotency_key"].contains($0) }),
                  let caption = args["caption"]?.stringValue else {
                return .invalid("generate_music requires a string 'caption'.")
            }
            guard !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, caption.count <= 1000 else {
                return .invalid("Music caption must be 1-1000 characters.")
            }
            let duration = intArg(args["duration"], default: 10, min: 3, max: 60)
            let steps = intArg(args["steps"], default: 8, min: 1, max: 50)
            guard duration != nil, steps != nil else { return .invalid("Music duration or steps are out of range.") }
            return .valid(name: callName, args: ["caption": .string(caption),
                "duration": .number(Double(duration!)), "steps": .number(Double(steps!))],
                canonical: "generate_music|\(duration!)|\(steps!)|\(caption)")
        case "transcribe_audio":
            guard args.keys.allSatisfy({ ["audio", "language", "idempotency_key"].contains($0) }),
                  let audio = args["audio"]?.stringValue else {
                return .invalid("transcribe_audio requires an 'audio' string.")
            }
            guard Self.isSafeStudioPath(audio) else { return .invalid("Audio path is outside the studio workspace.") }
            let language = args["language"]?.stringValue ?? "en"
            guard language.count == 2 else { return .invalid("Language code must be two letters.") }
            return .valid(name: callName, args: ["audio": .string(audio), "language": .string(language)],
                          canonical: "transcribe_audio|\(language)|\(audio)")
        case "fetch_url", "extract_links":
            guard let url = args["url"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  url.hasPrefix("http://") || url.hasPrefix("https://") else {
                return .invalid("\(callName) requires a public http:// or https:// 'url'.")
            }
            var clean: [String: JSONValue] = ["url": .string(url)]
            if callName == "fetch_url", let maxC = intArg(args["max_chars"], default: 12000, min: 500, max: 40000) {
                clean["max_chars"] = .number(Double(maxC))
            }
            return .valid(name: callName, args: clean, canonical: "\(callName)|\(url)")
        case "web_search", "news_search":
            guard let query = args["query"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !query.isEmpty, query.count <= 400 else {
                return .invalid("\(callName) requires a non-empty string 'query'.")
            }
            let count = intArg(args["count"], default: 5, min: 1, max: 10) ?? 5
            return .valid(name: callName,
                          args: ["query": .string(query), "count": .number(Double(count))],
                          canonical: "\(callName)|\(count)|\(query)")
        case "fs_list_dir", "fs_read_file":
            guard let path = args["path"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  Self.isSafeStudioPath(path) else {
                return .invalid("\(callName) requires a safe studio workspace 'path'.")
            }
            var clean: [String: JSONValue] = ["path": .string(path)]
            if callName == "fs_list_dir", let lim = intArg(args["limit"], default: 100, min: 1, max: 500) {
                clean["limit"] = .number(Double(lim))
            } else if callName == "fs_read_file", let maxC = intArg(args["max_chars"], default: 12000, min: 100, max: 40000) {
                clean["max_chars"] = .number(Double(maxC))
            }
            return .valid(name: callName, args: clean, canonical: "\(callName)|\(path)")
        case "fs_search_files":
            guard let root = args["root"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  Self.isSafeStudioPath(root),
                  let pattern = args["pattern"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pattern.isEmpty else {
                return .invalid("fs_search_files requires a safe 'root' and non-empty 'pattern'.")
            }
            let lim = intArg(args["limit"], default: 50, min: 1, max: 200) ?? 50
            return .valid(name: callName,
                          args: ["root": .string(root), "pattern": .string(pattern), "limit": .number(Double(lim))],
                          canonical: "fs_search_files|\(root)|\(pattern)")
        case "github_repo_info":
            guard let owner = args["owner"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !owner.isEmpty,
                  let repo = args["repo"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !repo.isEmpty else {
                return .invalid("github_repo_info requires non-empty 'owner' and 'repo'.")
            }
            return .valid(name: callName,
                          args: ["owner": .string(owner), "repo": .string(repo)],
                          canonical: "github_repo_info|\(owner)/\(repo)")
        default:
            return .invalid("Tool '\(callName)' is not implemented.")
        }
    }
}

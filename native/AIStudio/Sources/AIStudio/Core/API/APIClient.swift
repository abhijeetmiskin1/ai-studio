import Foundation

enum APIError: LocalizedError {
    case unauthorized
    case http(Int, String)
    case decoding(String)
    case transport(String)
    case backendUnavailable

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Authentication failed. The studio token is missing or stale."
        case .http(let code, let detail):
            return detail.isEmpty ? "The studio API returned HTTP \(code)." : detail
        case .decoding(let detail): return "Unexpected response from the studio: \(detail)"
        case .transport(let detail): return "Cannot reach the studio API: \(detail)"
        case .backendUnavailable: return "The Studio backend is not running."
        }
    }
}

/// Typed client for the existing V4 management API. The backend remains the
/// source of truth; this client never launches inference directly.
actor APIClient {
    static let shared = APIClient()

    let base: URL
    private let gateway: URL
    private let session: URLSession
    private let streamSession: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(ports: StudioPortConfig = .shared) {
        self.base = ports.apiBaseURL
        self.gateway = ports.gatewayBaseURL
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)

        let streamCfg = URLSessionConfiguration.ephemeral
        streamCfg.timeoutIntervalForRequest = 180
        streamCfg.timeoutIntervalForResource = 1800
        streamCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        streamSession = URLSession(configuration: streamCfg)
    }

    // MARK: Core

    private func makeRequest(_ url: URL, method: String = "GET", body: Data? = nil,
                             token: String?) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Studio-Request")
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        req.setValue("AI Studio \(appVersion)", forHTTPHeaderField: "X-Studio-Client")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body
        return req
    }

    func send(_ url: URL, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let token = TokenStore.token() else { throw APIError.unauthorized }
        var (data, response) = try await perform(url, method: method, body: body, token: token)
        if (response as? HTTPURLResponse)?.statusCode == 401,
           let refreshed = TokenStore.refreshFromFile() {
            (data, response) = try await perform(url, method: method, body: body, token: refreshed)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.backendUnavailable }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            if http.statusCode == 401 { throw APIError.unauthorized }
            throw APIError.http(http.statusCode, Self.shortError(text))
        }
        return data
    }

    private func perform(_ url: URL, method: String, body: Data?, token: String)
        async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: makeRequest(url, method: method, body: body, token: token))
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    private static func shortError(_ text: String) -> String {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String { return err }
        return String(text.prefix(180))
    }

    func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try decoder.decode(type, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        try await decode(type, send(base.appendingPathComponent(path)))
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B, as type: T.Type) async throws -> T {
        let data = try encoder.encode(body)
        return try await decode(type, send(base.appendingPathComponent(path), method: "POST", body: data))
    }

    private func postData(_ path: String, body: Data) async throws -> Data {
        try await send(base.appendingPathComponent(path), method: "POST", body: body)
    }

    // MARK: Reads

    func status() async throws -> StudioStatus {
        let env: StatusEnvelope = try await get("api/status", as: StatusEnvelope.self)
        guard let s = env.status else { throw APIError.decoding("missing status") }
        return s
    }

    func models() async throws -> [StudioModel] {
        let env: ModelsEnvelope = try await get("api/models", as: ModelsEnvelope.self)
        return env.models ?? []
    }

    func jobs(limit: Int = 80) async throws -> [Job] {
        let env: JobsEnvelope = try await get("api/jobs", as: JobsEnvelope.self)
        return env.jobs ?? []
    }

    func job(_ id: String) async throws -> JobDetailEnvelope {
        try await get("api/jobs/\(id)", as: JobDetailEnvelope.self)
    }

    func leases() async throws -> [Lease] {
        let env: LeasesEnvelope = try await get("api/leases", as: LeasesEnvelope.self)
        return env.leases ?? []
    }

    func usage() async throws -> [ModelUsage] {
        let env: UsageEnvelope = try await get("api/usage", as: UsageEnvelope.self)
        return env.usage ?? []
    }

    func memory() async throws -> MemoryEnvelope {
        try await get("api/memory", as: MemoryEnvelope.self)
    }

    func outputs() async throws -> [OutputItem] {
        let env: OutputsEnvelope = try await get("api/outputs", as: OutputsEnvelope.self)
        return env.outputs ?? []
    }

    func storage() async throws -> StorageEnvelope {
        try await get("api/storage", as: StorageEnvelope.self)
    }

    func downloads() async throws -> DownloadsEnvelope {
        try await get("api/downloads", as: DownloadsEnvelope.self)
    }

    func security() async throws -> SecurityEnvelope {
        try await get("api/security", as: SecurityEnvelope.self)
    }

    func benchmarks() async throws -> [BenchmarksEnvelope.Entry] {
        let env: BenchmarksEnvelope = try await get("api/benchmarks", as: BenchmarksEnvelope.self)
        return env.benchmarks ?? []
    }

    // MARK: Mutations

    func submit<P: Encodable & Sendable>(capability: String, model: String = "",
                                         payload: P) async throws -> String {
        let body = JobRequest(capability: capability, model: model, payload: payload)
        let env: SimpleOK = try await post("api/jobs", body: body, as: SimpleOK.self)
        guard let id = env.id else { throw APIError.decoding("missing job id") }
        return id
    }

    func submitRaw(capability: String, model: String, payload: [String: JSONValue]) async throws -> SimpleOK {
        let req = JobRequest(capability: capability, model: model, payload: payload)
        let data = try encoder.encode(req)
        let response = try await postData("api/jobs", body: data)
        return try decoder.decode(SimpleOK.self, from: response)
    }

    func cancel(_ id: String) async throws {
        _ = try await postData("api/jobs/\(id)/cancel", body: Data("{}".utf8))
    }

    func load(
        model: String,
        context: Int,
        parallel: Int = 1,
        ttl: Int = 300,
        lowRam: Bool = true,
        powerProfile: String = "balanced",
        flashAttention: Bool = true,
        evalBatchSize: Int? = nil,
        unloadOthers: Bool? = nil
    ) async throws -> String {
        let resolvedBatch = evalBatchSize ?? (powerProfile == "eco" ? 128 : (lowRam ? 256 : 512))
        let body = LoadPayload(
            context: context,
            parallel: parallel,
            ttl: ttl,
            low_ram: lowRam,
            power_profile: powerProfile,
            flash_attention: flashAttention,
            eval_batch_size: resolvedBatch,
            offload_kv_cache_to_gpu: true,
            unload_others: unloadOthers ?? (lowRam || powerProfile == "eco")
        )
        let data = try encoder.encode(body)
        let response = try await postData("api/models/\(model)/load", body: data)
        let obj = try? JSONSerialization.jsonObject(with: response) as? [String: Any]
        return (obj?["id"] as? String) ?? ""
    }

    func unload(force: Bool = false) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["force": force])
        _ = try await postData("api/models/all/unload", body: body)
    }

    func unload(model: String, force: Bool = false) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["force": force])
        let data = try await postData("api/models/\(model)/unload", body: body)
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (obj?["id"] as? String) ?? ""
    }

    struct JobWait: Sendable {
        var state: String
        var reason: String
        var error: String = ""
    }

    struct ModelLease: Sendable, Decodable {
        let id: String
        let jobID: String
        let owner: String
        let acquiredAt: String
        let expiresAt: String
        enum CodingKeys: String, CodingKey {
            case id, owner
            case jobID = "job_id"
            case acquiredAt = "acquired_at"
            case expiresAt = "expires_at"
        }
    }
    struct ModelUser: Sendable, Decodable {
        let id: String
        let capability: String
        let state: String
        let client: String
        let owner: String
        let createdAt: String
        enum CodingKeys: String, CodingKey {
            case id, capability, state, client, owner
            case createdAt = "created_at"
        }
    }
    struct ModelActivity: Sendable, Decodable {
        let leases: [ModelLease]
        let users: [ModelUser]
        let lastUsedAt: String?
        let studioOwned: Bool
        enum CodingKeys: String, CodingKey {
            case leases, users
            case lastUsedAt = "last_used_at"
            case studioOwned = "studio_owned"
        }
    }

    func activity(model: String) async throws -> ModelActivity {
        let data = try await postData("api/models/\(model)/activity", body: Data("{}".utf8))
        return try decoder.decode(ModelActivity.self, from: data)
    }

    func waitJob(_ id: String, timeout: Int = 25) async throws -> JobWait {
        guard !id.isEmpty else { return JobWait(state: "", reason: "", error: "") }
        var comps = URLComponents(url: base.appendingPathComponent("api/jobs/\(id)/wait"),
                                  resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "timeout", value: String(timeout))]
        guard let url = comps?.url else { return JobWait(state: "", reason: "", error: "") }
        let data = try await send(url)
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let job = (root?["job"] as? [String: Any]) ?? root
        return JobWait(state: (job?["state"] as? String) ?? "",
                       reason: (job?["wait_reason"] as? String) ?? "",
                       error: (job?["error"] as? String) ?? "")
    }

    func setMode(_ mode: String) async throws {
        _ = try await postData("api/mode", body: try encoder.encode(ModePayload(mode: mode)))
    }

    func route(task: String) async throws -> RouteDecision {
        var comps = URLComponents(url: base.appendingPathComponent("api/route"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "task", value: task)]
        guard let url = comps?.url else { throw APIError.transport("bad route url") }
        let env: RouteEnvelope = try await decode(RouteEnvelope.self, send(url))
        guard let decision = env.decision else { throw APIError.decoding("missing decision") }
        return decision
    }

    func diagnostics(export: Bool = false, probe: Bool = true) async throws -> DiagnosticsEnvelope {
        var comps = URLComponents(url: base.appendingPathComponent("api/diagnostics"), resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [URLQueryItem(name: "probe", value: probe ? "1" : "0")]
        if export { items.append(URLQueryItem(name: "export", value: "1")) }
        comps?.queryItems = items
        guard let url = comps?.url else { throw APIError.transport("bad diagnostics url") }
        return try await decode(DiagnosticsEnvelope.self, send(url))
    }

    func calc(_ request: CalcRequest) async throws -> CalcResult {
        let data = try encoder.encode(request)
        return try await decode(CalcResult.self, postData("api/calc", body: data))
    }

    // MARK: Central ToolGateway Execution (PK-SEC-001)

    struct ToolGatewayExecuteResponse: Sendable {
        let httpStatus: Int
        let ok: Bool
        let code: String?
        let status: String?
        let error: String?
        let approvalID: String?
        let approvalToken: String?
        let requestID: String?
        let activityID: String?
        let resultText: String?
    }

    /// Executes an MCP or native tool through the single authoritative Python ToolGateway
    /// (`POST /api/v1/tools/execute`). Decodes structured gateway responses on all HTTP
    /// statuses (200/202/4xx/5xx) and fails closed on transport or auth failure.
    func executeToolViaGateway(
        toolName: String,
        arguments: [String: JSONValue],
        conversationID: String = "",
        modelID: String = "",
        compatMode: String = "native",
        approvalID: String? = nil,
        approvalToken: String? = nil
    ) async throws -> ToolGatewayExecuteResponse {
        guard let token = TokenStore.token() else { throw APIError.unauthorized }
        var payloadObj: [String: JSONValue] = [
            "tool_name": .string(toolName),
            "arguments": .object(arguments),
            "conversation_id": .string(conversationID),
            "model_id": .string(modelID),
            "compat_mode": .string(compatMode),
        ]
        if let approvalID, !approvalID.isEmpty {
            payloadObj["approval_id"] = .string(approvalID)
        }
        if let approvalToken, !approvalToken.isEmpty {
            payloadObj["approval_token"] = .string(approvalToken)
        }
        let body = try encoder.encode(payloadObj)
        let url = base.appendingPathComponent("api/v1/tools/execute")
        var (data, response) = try await perform(url, method: "POST", body: body, token: token)
        if (response as? HTTPURLResponse)?.statusCode == 401,
           let refreshed = TokenStore.refreshFromFile() {
            (data, response) = try await perform(url, method: "POST", body: body, token: refreshed)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.backendUnavailable
        }
        if http.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let snippet = String(data: data, encoding: .utf8)?.prefix(180) ?? ""
            throw APIError.http(http.statusCode, String(snippet))
        }
        let ok = (json["ok"] as? Bool) ?? false
        let code = json["code"] as? String
        let status = json["status"] as? String
        let err = (json["error"] as? String) ?? (json["message"] as? String)
        let appID = json["approval_id"] as? String
        let appTok = json["approval_token"] as? String
        let reqID = json["request_id"] as? String
        let actID = json["activity_id"] as? String

        var resultText: String?
        if let resObj = json["result"] as? [String: Any] {
            if let content = resObj["content"] as? [[String: Any]] {
                let texts = content.compactMap { $0["text"] as? String }
                if !texts.isEmpty {
                    resultText = texts.joined(separator: "\n")
                }
            }
            if resultText == nil,
               let serialized = try? JSONSerialization.data(withJSONObject: resObj, options: [.sortedKeys]),
               let str = String(data: serialized, encoding: .utf8) {
                resultText = str
            }
        } else if let resStr = json["result"] as? String {
            resultText = resStr
        }

        return ToolGatewayExecuteResponse(
            httpStatus: http.statusCode,
            ok: ok,
            code: code,
            status: status,
            error: err,
            approvalID: appID,
            approvalToken: appTok,
            requestID: reqID,
            activityID: actID,
            resultText: resultText
        )
    }

    // MARK: Outputs

    func jobOutputData(_ id: String) async throws -> Data {
        try await send(base.appendingPathComponent("api/job-output/\(id)"))
    }

    func outputData(group: String, name: String) async throws -> Data {
        try await send(base.appendingPathComponent("api/outputs/\(name)"))
    }

    static func fileURL(group: String, name: String) -> URL {
        StudioPaths.outputsRoot.appendingPathComponent("\(group)/\(name)")
    }

    // MARK: Gateway streaming

    func gatewayHealthy() async -> Bool {
        do {
            let (_, resp) = try await session.data(from: gateway.appendingPathComponent("healthz"))
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    /// Streams chat tokens from either the managed gateway or the local
    /// tiered Model Optimization engine (`127.0.0.1:10100/inference/v1`).
    func streamChat(model: String, messages: [ChatMessage], maxTokens: Int,
                    reasoning: String,
                    useOptimizedEngine: Bool = false,
                    onUsage: (@Sendable (ChatUsage) -> Void)? = nil,
                    onFinish: (@Sendable (String?) -> Void)? = nil,
                    onReasoning: (@Sendable (String) -> Void)? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let endpoint: URL
                    let authToken: String
                    if useOptimizedEngine {
                        endpoint = StudioPortConfig.shared.magnitudeOpenAIURL
                            .appendingPathComponent("chat/completions")
                        authToken = await ServiceManager.shared.magnitudeAPIKey() ?? "local"
                    } else {
                        guard let token = TokenStore.token() else { throw APIError.unauthorized }
                        endpoint = gateway.appendingPathComponent("v1/chat/completions")
                        authToken = token
                    }
                    let body: Data
                    if useOptimizedEngine {
                        var dict: [String: Any] = [
                            "model": model,
                            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
                            "max_tokens": maxTokens,
                            "temperature": 0.2,
                            "stream": true,
                        ]
                        if ["low", "medium", "high"].contains(reasoning.lowercased()) {
                            dict["reasoning_effort"] = reasoning.lowercased()
                        }
                        body = try JSONSerialization.data(withJSONObject: dict)
                    } else {
                        let payload = OAIRequest(
                            model: model,
                            messages: messages.map { .init(role: OAIMessage.Role(rawValue: $0.role.rawValue) ?? .user,
                                                           content: $0.content) },
                            max_tokens: maxTokens,
                            temperature: 0.2,
                            reasoning_effort: reasoning,
                            stream: true)
                        body = try self.encoder.encode(payload)
                    }
                    var req = URLRequest(url: endpoint)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
                    req.httpBody = body
                    let (bytes, response) = try await streamSession.bytes(for: req)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        var errSnippet = ""
                        for try await line in bytes.lines {
                            errSnippet += line
                            if errSnippet.count >= 400 { break }
                        }
                        let detail = Self.shortError(errSnippet)
                        let fallback = useOptimizedEngine
                            ? "Optimization engine rejected the request"
                            : "Gateway rejected the request"
                        throw APIError.http((response as? HTTPURLResponse)?.statusCode ?? 0,
                                            detail.isEmpty ? fallback : detail)
                    }
                    for try await line in bytes.lines {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        guard trimmed.hasPrefix("data:") else { continue }
                        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        if let data = payload.data(using: .utf8),
                           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                            if let usageObject = obj["usage"] as? [String: Any],
                               let usageData = try? JSONSerialization.data(withJSONObject: usageObject),
                               let usage = try? self.decoder.decode(ChatUsage.self, from: usageData) {
                                onUsage?(usage)
                            }
                            if let choices = obj["choices"] as? [[String: Any]] {
                                if let finish = choices.first?["finish_reason"] as? String {
                                    onFinish?(finish)
                                }
                                if let delta = choices.first?["delta"] as? [String: Any] {
                                    if let reasoningChunk = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String),
                                       !reasoningChunk.isEmpty {
                                        onReasoning?(reasoningChunk)
                                    }
                                    if let content = delta["content"] as? String, !content.isEmpty {
                                        continuation.yield(content)
                                    }
                                }
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

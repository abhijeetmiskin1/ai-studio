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

    init(ports: StudioPortConfig = .shared) {
        self.base = ports.apiBaseURL
        self.gateway = ports.gatewayBaseURL
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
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
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw APIError.decoding(String(describing: error)) }
    }

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        try await decode(type, send(base.appendingPathComponent(path)))
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B, as type: T.Type) async throws -> T {
        let data = try JSONEncoder().encode(body)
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
        let data = try JSONEncoder().encode(req)
        let response = try await postData("api/jobs", body: data)
        return try JSONDecoder().decode(SimpleOK.self, from: response)
    }

    func cancel(_ id: String) async throws {
        _ = try await postData("api/jobs/\(id)/cancel", body: Data("{}".utf8))
    }

    func load(model: String, context: Int, parallel: Int = 2, ttl: Int = 600) async throws -> String {
        let body = LoadPayload(context: context, parallel: parallel, ttl: ttl)
        let data = try JSONEncoder().encode(body)
        _ = try await postData("api/models/\(model)/load", body: data)
        return "queued"
    }

    func unload() async throws {
        _ = try await postData("api/models/all/unload", body: Data("{}".utf8))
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
        return try JSONDecoder().decode(ModelActivity.self, from: data)
    }

    func waitJob(_ id: String, timeout: Int = 25) async throws -> JobWait {
        guard !id.isEmpty else { return JobWait(state: "", reason: "") }
        var comps = URLComponents(url: base.appendingPathComponent("api/jobs/\(id)/wait"),
                                  resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "timeout", value: String(timeout))]
        guard let url = comps?.url else { return JobWait(state: "", reason: "") }
        let data = try await send(url)
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return JobWait(state: (obj?["state"] as? String) ?? "",
                       reason: (obj?["wait_reason"] as? String) ?? "")
    }

    func setMode(_ mode: String) async throws {
        _ = try await postData("api/mode", body: try JSONEncoder().encode(ModePayload(mode: mode)))
    }

    func route(task: String) async throws -> RouteDecision {
        var comps = URLComponents(url: base.appendingPathComponent("api/route"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "task", value: task)]
        guard let url = comps?.url else { throw APIError.transport("bad route url") }
        let env: RouteEnvelope = try await decode(RouteEnvelope.self, send(url))
        guard let decision = env.decision else { throw APIError.decoding("missing decision") }
        return decision
    }

    func calc(_ request: CalcRequest) async throws -> CalcResult {
        let data = try JSONEncoder().encode(request)
        return try await decode(CalcResult.self, postData("api/calc", body: data))
    }

    // MARK: Outputs

    func jobOutputData(_ id: String) async throws -> Data {
        try await send(base.appendingPathComponent("api/job-output/\(id)"))
    }

    func outputData(group: String, name: String) async throws -> Data {
        try await send(base.appendingPathComponent("api/outputs/\(name)"))
    }

    static func fileURL(group: String, name: String) -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/candidate/outputs/\(group)/\(name)")
    }

    // MARK: Gateway streaming

    func gatewayHealthy() async -> Bool {
        do {
            let (_, resp) = try await session.data(from: gateway.appendingPathComponent("healthz"))
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    /// Streams chat tokens from the managed gateway (scheduler-aware).
    func streamChat(model: String, messages: [ChatMessage], maxTokens: Int,
                    reasoning: String,
                    onUsage: (@Sendable (ChatUsage) -> Void)? = nil,
                    onFinish: (@Sendable (String?) -> Void)? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let token = TokenStore.token() else { throw APIError.unauthorized }
                    let payload = OAIRequest(
                        model: model,
                        messages: messages.map { .init(role: OAIMessage.Role(rawValue: $0.role.rawValue) ?? .user,
                                                       content: $0.content) },
                        max_tokens: maxTokens,
                        temperature: 0.2,
                        reasoning_effort: reasoning,
                        stream: true)
                    let body = try JSONEncoder().encode(payload)
                    var req = URLRequest(url: gateway.appendingPathComponent("v1/chat/completions"))
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    req.httpBody = body
                    let (bytes, response) = try await session.bytes(for: req)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        throw APIError.http((response as? HTTPURLResponse)?.statusCode ?? 0,
                                            "Gateway rejected the request")
                    }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst(6))
                        if payload == "[DONE]" { break }
                        if let data = payload.data(using: .utf8),
                           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                            if let usageObject = obj["usage"] as? [String: Any],
                               let usageData = try? JSONSerialization.data(withJSONObject: usageObject),
                               let usage = try? JSONDecoder().decode(ChatUsage.self, from: usageData) {
                                onUsage?(usage)
                            }
                            if let choices = obj["choices"] as? [[String: Any]] {
                                if let finish = choices.first?["finish_reason"] as? String {
                                    onFinish?(finish)
                                }
                                if let delta = choices.first?["delta"] as? [String: Any],
                                   let content = delta["content"] as? String, !content.isEmpty {
                                    continuation.yield(content)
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

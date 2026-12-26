import Foundation

// MARK: - Usage payloads

struct UsageSummary: Codable, Sendable {
    var requests: Int?
    var completed: Int?
    var failed: Int?
    var cancelled: Int?
    var inputTokens: Int?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var totalTokens: Int?
    var inferMs: Int?
    var queueMs: Int?
    var loadMs: Int?
    var avgTps: Double?
    var p50Ms: Int?
    var p95Ms: Int?
    var activeDays: Int?
    var topModel: String?
    var topClient: String?
    enum CodingKeys: String, CodingKey {
        case requests, completed, failed, cancelled
        case inputTokens = "input_tokens", outputTokens = "output_tokens"
        case reasoningTokens = "reasoning_tokens", totalTokens = "total_tokens"
        case inferMs = "infer_ms", queueMs = "queue_ms", loadMs = "load_ms"
        case avgTps = "avg_tps", p50Ms = "p50_ms", p95Ms = "p95_ms"
        case activeDays = "active_days", topModel = "top_model", topClient = "top_client"
    }
}
struct UsageSummaryEnvelope: Codable, Sendable { var ok: Bool?; var summary: UsageSummary? }

struct UsagePoint: Codable, Sendable, Identifiable {
    var bucket: String
    var requests: Int?
    var inputTokens: Int?
    var outputTokens: Int?
    var avgMs: Int?
    var avgTps: Double?
    var failed: Int?
    var id: String { bucket }
    enum CodingKeys: String, CodingKey {
        case bucket, requests, failed
        case inputTokens = "input_tokens", outputTokens = "output_tokens"
        case avgMs = "avg_ms", avgTps = "avg_tps"
    }
}
struct UsageSeriesEnvelope: Codable, Sendable {
    var ok: Bool?; var bucket: String?; var points: [UsagePoint]?
}

struct UsageModelRow: Codable, Sendable, Identifiable {
    var model: String
    var requests: Int?
    var completed: Int?
    var inputTokens: Int?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var totalTokens: Int?
    var avgMs: Int?
    var avgTps: Double?
    var inferMs: Int?
    var successRate: Double?
    var id: String { model }
    enum CodingKeys: String, CodingKey {
        case model, requests, completed
        case inputTokens = "input_tokens", outputTokens = "output_tokens"
        case reasoningTokens = "reasoning_tokens", totalTokens = "total_tokens"
        case avgMs = "avg_ms", avgTps = "avg_tps", inferMs = "infer_ms"
        case successRate = "success_rate"
    }
}
struct UsageModelsEnvelope: Codable, Sendable { var ok: Bool?; var models: [UsageModelRow]? }

struct UsageCapabilityRow: Codable, Sendable, Identifiable {
    var capability: String
    var requests: Int?
    var completed: Int?
    var inputTokens: Int?
    var outputTokens: Int?
    var inferMs: Int?
    var id: String { capability }
    enum CodingKeys: String, CodingKey {
        case capability, requests, completed
        case inputTokens = "input_tokens", outputTokens = "output_tokens"
        case inferMs = "infer_ms"
    }
}
struct UsageCapabilitiesEnvelope: Codable, Sendable {
    var ok: Bool?; var capabilities: [UsageCapabilityRow]?
}

struct UsageEventRow: Codable, Sendable, Identifiable {
    var id: String
    var jobId: String?
    var startedAt: String?
    var completedAt: String?
    var model: String?
    var runtime: String?
    var capability: String?
    var client: String?
    var source: String?
    var status: String?
    var inputTokens: Int?
    var outputTokens: Int?
    var reasoningTokens: Int?
    var totalTokens: Int?
    var ttftMs: Int?
    var queueMs: Int?
    var inferMs: Int?
    var e2eMs: Int?
    var tps: Double?
    var measurement: String?
    enum CodingKeys: String, CodingKey {
        case id, model, runtime, capability, client, source, status, measurement, tps
        case jobId = "job_id", startedAt = "started_at", completedAt = "completed_at"
        case inputTokens = "input_tokens", outputTokens = "output_tokens"
        case reasoningTokens = "reasoning_tokens", totalTokens = "total_tokens"
        case ttftMs = "ttft_ms", queueMs = "queue_ms", inferMs = "infer_ms"
        case e2eMs = "e2e_ms"
    }
}
struct UsageEventsEnvelope: Codable, Sendable {
    var ok: Bool?; var events: [UsageEventRow]?; var limit: Int?; var offset: Int?
}

struct UsageCoverage: Codable, Sendable {
    var events: Int?
    var firstAt: String?
    var lastAt: String?
    enum CodingKeys: String, CodingKey {
        case events, firstAt = "first_at", lastAt = "last_at"
    }
}
struct UsageCoverageEnvelope: Codable, Sendable { var ok: Bool?; var coverage: UsageCoverage? }

// MARK: - Clients

struct APIClientInfo: Codable, Sendable, Identifiable {
    var id: String
    var name: String
    var createdAt: String?
    var lastUsedAt: String?
    var revoked: Int?
    var note: String?
    var scopes: String?
    enum CodingKeys: String, CodingKey {
        case id, name, revoked, note, scopes
        case createdAt = "created_at", lastUsedAt = "last_used_at"
    }
}
struct APIClientsEnvelope: Codable, Sendable { var ok: Bool?; var clients: [APIClientInfo]? }
struct APIClientCreated: Codable, Sendable {
    var ok: Bool?; var id: String?; var name: String?; var token: String?; var scopes: String?
}

struct CapabilityInfo: Codable, Sendable, Identifiable {
    var id: String
    var name: String
    var method: String?
    var endpoint: String?
    var scope: String?
    var models: [String]?
    var job: Bool?
    var cancel: Bool?
    var verified: Bool?
    var estimateMb: Int?
    var note: String?
    var ops: [String]?
    var input: JSONValue?
    var output: JSONValue?
    enum CodingKeys: String, CodingKey {
        case id, name, method, endpoint, scope, models, job, cancel, verified, note, ops, input, output
        case estimateMb = "estimate_mb"
    }
}
struct CapabilitiesEnvelope: Codable, Sendable {
    var ok: Bool?; var capabilities: [CapabilityInfo]?; var version: String?; var allCapabilities: Int?
    enum CodingKeys: String, CodingKey { case ok, capabilities, version; case allCapabilities = "all_capabilities" }
}

struct WhoAmI: Codable, Sendable {
    var ok: Bool?; var name: String?; var scopes: [String]?; var master: Bool?
}

struct ArtifactInfo: Codable, Sendable, Identifiable {
    var artifactId: String
    var jobId: String?
    var capability: String?
    var model: String?
    var client: String?
    var status: String?
    var contentType: String?
    var sizeBytes: Int?
    var localPath: String?
    var sha256: String?
    var url: String?
    var available: Bool?
    var id: String { artifactId }
    enum CodingKeys: String, CodingKey {
        case capability, model, client, status, sha256, url, available
        case artifactId = "artifact_id", jobId = "job_id", contentType = "content_type"
        case sizeBytes = "size_bytes", localPath = "local_path"
    }
}
struct ArtifactsEnvelope: Codable, Sendable { var ok: Bool?; var artifacts: [ArtifactInfo]? }
struct ArtifactEnvelope: Codable, Sendable { var ok: Bool?; var artifact: ArtifactInfo? }

// MARK: - Client extensions

extension APIClient {
    private func usageURL(_ path: String, _ query: [String: String]) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        comps?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps?.url ?? base.appendingPathComponent(path)
    }

    func usageSummary(_ query: [String: String]) async throws -> UsageSummary {
        let env: UsageSummaryEnvelope = try await decode(UsageSummaryEnvelope.self,
                                                         send(usageURL("api/usage/summary", query)))
        return env.summary ?? UsageSummary()
    }

    func usageSeries(_ query: [String: String]) async throws -> [UsagePoint] {
        let env: UsageSeriesEnvelope = try await decode(UsageSeriesEnvelope.self,
                                                        send(usageURL("api/usage/series", query)))
        return env.points ?? []
    }

    func usageModels(_ query: [String: String]) async throws -> [UsageModelRow] {
        let env: UsageModelsEnvelope = try await decode(UsageModelsEnvelope.self,
                                                        send(usageURL("api/usage/models", query)))
        return env.models ?? []
    }

    func usageCapabilities(_ query: [String: String]) async throws -> [UsageCapabilityRow] {
        let env: UsageCapabilitiesEnvelope = try await decode(UsageCapabilitiesEnvelope.self,
                                                              send(usageURL("api/usage/capabilities", query)))
        return env.capabilities ?? []
    }

    func usageEvents(_ query: [String: String]) async throws -> [UsageEventRow] {
        let env: UsageEventsEnvelope = try await decode(UsageEventsEnvelope.self,
                                                        send(usageURL("api/usage/events", query)))
        return env.events ?? []
    }

    func usageCoverage() async throws -> UsageCoverage {
        let env: UsageCoverageEnvelope = try await decode(UsageCoverageEnvelope.self,
                                                          send(base.appendingPathComponent("api/usage/coverage")))
        return env.coverage ?? UsageCoverage()
    }

    func clients() async throws -> [APIClientInfo] {
        let env: APIClientsEnvelope = try await decode(APIClientsEnvelope.self,
                                                       send(base.appendingPathComponent("api/clients")))
        return env.clients ?? []
    }

    func createClient(name: String, scopes: [String] = ["status:read", "jobs:read", "artifacts:read"]) async throws -> APIClientCreated {
        let body: [String: JSONValue] = ["name": .string(name), "scopes": .array(scopes.map { .string($0) })]
        let data = try JSONEncoder().encode(body)
        return try await decode(APIClientCreated.self,
                                send(base.appendingPathComponent("api/clients"), method: "POST", body: data))
    }

    func capabilities() async throws -> [CapabilityInfo] {
        let env: CapabilitiesEnvelope = try await decode(CapabilitiesEnvelope.self,
                                                         send(base.appendingPathComponent("api/capabilities")))
        return env.capabilities ?? []
    }

    func whoami() async throws -> WhoAmI {
        try await decode(WhoAmI.self, send(base.appendingPathComponent("api/whoami")))
    }

    func artifacts() async throws -> [ArtifactInfo] {
        let env: ArtifactsEnvelope = try await decode(ArtifactsEnvelope.self,
                                                      send(base.appendingPathComponent("api/artifacts")))
        return env.artifacts ?? []
    }

    func revokeClient(id: String) async throws {
        _ = try await send(base.appendingPathComponent("api/clients/\(id)/revoke"),
                           method: "POST", body: Data("{}".utf8))
    }

    func createPairing(deviceName: String, platform: String, appName: String, scopes: [String], rateLimitRpm: Int = 60) async throws -> DevicePairingCreated {
        let body: [String: JSONValue] = [
            "device_name": .string(deviceName),
            "platform": .string(platform),
            "app_name": .string(appName),
            "scopes": .array(scopes.map { .string($0) }),
            "rate_limit_rpm": .number(Double(rateLimitRpm)),
        ]
        let data = try JSONEncoder().encode(body)
        return try await decode(DevicePairingCreated.self,
                                send(base.appendingPathComponent("api/v1/pairing/create"), method: "POST", body: data))
    }

    func rotateClientToken(id: String) async throws -> RotatedClientToken {
        return try await decode(RotatedClientToken.self,
                                send(base.appendingPathComponent("api/v1/devices/\(id)/rotate"), method: "POST", body: Data("{}".utf8)))
    }

    func requestLogs(status: String? = nil, limit: Int = 30) async throws -> [RequestAttributionLog] {
        var q: [String: String] = ["limit": String(limit)]
        if let status, !status.isEmpty, status != "all" {
            q["status"] = status
        }
        let env: RequestLogsEnvelope = try await decode(RequestLogsEnvelope.self,
                                                        send(usageURL("api/v1/requests", q)))
        return env.requests ?? []
    }

    func switchModel(id: String, context: Int = 32_768, force: Bool = false) async throws -> ModelSwitchResponse {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let body: [String: JSONValue] = [
            "context": .number(Double(context)),
            "force": .bool(force),
        ]
        let data = try JSONEncoder().encode(body)
        return try await decode(
            ModelSwitchResponse.self,
            send(base.appendingPathComponent("api/v1/models/\(encoded)/switch"), method: "POST", body: data)
        )
    }
}

struct ModelSwitchResponse: Codable, Sendable {
    var ok: Bool?
    var action: String?
    var targetModel: String?
    var loadJobId: String?
    var error: String?
    enum CodingKeys: String, CodingKey {
        case ok, action, error
        case targetModel = "target_model"
        case loadJobId = "load_job_id"
    }
}

struct RequestAttributionLog: Codable, Sendable, Identifiable {
    var requestId: String
    var clientId: String?
    var clientName: String?
    var deviceId: String?
    var appName: String?
    var platform: String?
    var method: String?
    var endpoint: String?
    var selectedModel: String?
    var requestedModel: String?
    var provider: String?
    var taskType: String?
    var jobId: String?
    var statusCode: Int?
    var status: String?
    var execMs: Int?
    var errorCode: String?
    var startedAt: String?
    var id: String { requestId }

    enum CodingKeys: String, CodingKey {
        case method, endpoint, provider, status, platform
        case requestId = "request_id"
        case clientId = "client_id"
        case clientName = "client_name"
        case deviceId = "device_id"
        case appName = "app_name"
        case selectedModel = "selected_model"
        case requestedModel = "requested_model"
        case taskType = "task_type"
        case jobId = "job_id"
        case statusCode = "status_code"
        case execMs = "exec_ms"
        case errorCode = "error_code"
        case startedAt = "started_at"
    }
}

struct RequestLogsEnvelope: Codable, Sendable {
    var ok: Bool?
    var requests: [RequestAttributionLog]?
    var total: Int?
}

struct DevicePairingCreated: Codable, Sendable {
    var ok: Bool?
    var pairingId: String?
    var pairingCode: String?
    var deviceName: String?
    var platform: String?
    var appName: String?
    var scopes: String?
    var expiresAt: String?
    enum CodingKeys: String, CodingKey {
        case ok, platform, scopes
        case pairingId = "pairing_id", pairingCode = "pairing_code"
        case deviceName = "device_name", appName = "app_name", expiresAt = "expires_at"
    }
}

struct RotatedClientToken: Codable, Sendable {
    var ok: Bool?
    var clientId: String?
    var credentialId: String?
    var token: String?
    var rotatedAt: String?
    enum CodingKeys: String, CodingKey {
        case ok, token
        case clientId = "client_id", credentialId = "credential_id", rotatedAt = "rotated_at"
    }
}

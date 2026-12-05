import Foundation

// MARK: - Compute Fabric models

struct ComputeProvider: Codable, Identifiable, Hashable {
    let id: String
    let kind: String
    let displayName: String
    let status: String
    let verification: String
    let baseURL: String?
    let credentialRef: String?
    let notes: String?
    let executionEnvironment: String?
    let connectionMethod: String?

    enum CodingKeys: String, CodingKey {
        case id, kind
        case displayName = "display_name"
        case status, verification
        case baseURL = "base_url"
        case credentialRef = "credential_ref"
        case notes
        case executionEnvironment = "execution_environment"
        case connectionMethod = "connection_method"
    }
}

struct ComputeNode: Codable, Identifiable, Hashable {
    let id: String
    let providerId: String
    let displayName: String
    let status: String
    let verification: String
    let gpuName: String?
    let vramMb: Int?
    let allowedCapabilities: [String]
    // Optional imported / last-heartbeat measurements. Nothing here is live
    // telemetry: values are only what the service registry recorded.
    let executionEnvironment: String?
    let os: String?
    let cpuArch: String?
    let cpuCount: Int?
    let systemRamMb: Int?
    let gpuVendor: String?
    let persistentStorage: String?
    let quotaSource: String?
    let sessionID: String?
    let lastHeartbeat: String?
    let instanceID: String?
    let workerVersion: String?
    let protocolVersion: String?

    enum CodingKeys: String, CodingKey {
        case id
        case providerId = "provider_id"
        case displayName = "display_name"
        case status, verification
        case gpuName = "gpu_name"
        case vramMb = "vram_mb"
        case allowedCapabilities = "allowed_capabilities"
        case executionEnvironment = "execution_environment"
        case os
        case cpuArch = "cpu_arch"
        case cpuCount = "cpu_count"
        case systemRamMb = "system_ram_mb"
        case gpuVendor = "gpu_vendor"
        case persistentStorage = "persistent_storage"
        case quotaSource = "quota_source"
        case sessionID = "session_id"
        case lastHeartbeat = "last_heartbeat"
        case instanceID = "instance_id"
        case workerVersion = "worker_version"
        case protocolVersion = "protocol_version"
    }
}

struct ComputeJob: Codable, Identifiable, Hashable {
    let id: String
    let providerId: String
    let nodeId: String
    let capability: String
    let state: String
    let createdAt: String
    let updatedAt: String
    let error: String?
    let executionPolicy: String?
    let reservationId: String?
    let owner: String?
    let trust: String?

    enum CodingKeys: String, CodingKey {
        case id
        case providerId = "provider_id"
        case nodeId = "node_id"
        case capability, state
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case error
        case executionPolicy = "execution_policy"
        case reservationId = "reservation_id"
        case owner
        case trust
    }
}

struct ComputeQuota: Codable, Identifiable, Hashable {
    let providerId: String
    let gpuHoursTotal: Double
    let gpuHoursUsed: Double
    let source: String
    let updatedAt: String

    var id: String { providerId }

    enum CodingKeys: String, CodingKey {
        case providerId = "provider_id"
        case gpuHoursTotal = "gpu_hours_total"
        case gpuHoursUsed = "gpu_hours_used"
        case source
        case updatedAt = "updated_at"
    }
}

struct ComputeUsage: Codable, Identifiable, Hashable {
    let id: String
    let jobId: String
    let providerId: String
    let nodeId: String
    let capability: String
    let state: String
    let startedAt: String
    let endedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case jobId = "job_id"
        case providerId = "provider_id"
        case nodeId = "node_id"
        case capability, state
        case startedAt = "started_at"
        case endedAt = "ended_at"
    }
}

struct ComputeProvidersEnvelope: Decodable { let providers: [ComputeProvider] }
struct ComputeNodesEnvelope: Decodable { let nodes: [ComputeNode] }
struct ComputeJobsEnvelope: Decodable { let jobs: [ComputeJob] }
struct ComputeQuotaEnvelope: Decodable { let quota: [ComputeQuota] }
struct ComputeUsageEnvelope: Decodable { let usage: [ComputeUsage] }
struct ComputeJobEnvelope: Decodable { let job: ComputeJob }
struct ComputePackageEnvelope: Decodable { let package: [String: JSONValue] }
struct ComputeSubmitEnvelope: Decodable {
    let id: String?
    let state: String?
    let reservationId: String?
    enum CodingKeys: String, CodingKey {
        case id, state
        case reservationId = "reservation_id"
    }
}
struct ComputeProviderCreateEnvelope: Decodable {
    let ok: Bool
    let provider: ComputeProvider?
}
struct ComputeNodeRegistrationEnvelope: Decodable {
    let ok: Bool
    let node: ComputeNode?
}
struct ComputeInventory: Decodable {
    let nodes: [ComputeInventoryNode]
}
struct ComputeInventoryNode: Decodable {
    let nodeId: String
    let providerId: String
    let runtime: String
    let memoryClass: String
    let models: [ComputeInventoryModel]
    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case providerId = "provider_id"
        case runtime
        case memoryClass = "memory_class"
        case models
    }
}
struct ComputeInventoryModel: Decodable, Identifiable {
    let id: String
    let revision: String
}
struct ComputeInventoryEnvelope: Decodable { let inventory: ComputeInventory }
struct ComputeTestEnvelope: Decodable {
    let ok: Bool
    let status: String?
    let http: Int?
    let error: String?
}
struct ComputeImportEnvelope: Decodable {
    let ok: Bool
    let state: String?
    let error: String?
}

// MARK: - Client

/// Loopback client for the Compute Fabric service. The service owns admission,
/// reservations and quota; this client never executes remote code itself.
actor ComputeClient {
    static let shared = ComputeClient()

    private let base = URL(string: "http://127.0.0.1:17810")!
    private let session: URLSession
    private let tokenFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/config/compute_token")

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 120
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    private func token() -> String? {
        guard let data = try? Data(contentsOf: tokenFile) else { return nil }
        return String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let token = token(), !token.isEmpty else {
            throw ComputeClientError.notConfigured
        }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("native", forHTTPHeaderField: "X-Compute-Client")
        req.httpBody = body
        return req
    }

    private func send(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        let req = try request(path, method: method, body: body)
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw ComputeClientError.transport("No HTTP response")
            }
            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 401 { throw ComputeClientError.unauthorized }
                throw ComputeClientError.http(http.statusCode, Self.shortError(data))
            }
            return data
        } catch let error as ComputeClientError {
            throw error
        } catch {
            throw ComputeClientError.transport(error.localizedDescription)
        }
    }

    private static func shortError(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = obj["error"] as? String {
            return message
        }
        return String(data: data, encoding: .utf8)?.prefix(160).description ?? "request failed"
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            // CodingKeys are explicit; applying convertFromSnakeCase here would
            // convert display_name to displayName and then fail to match the
            // explicit "display_name" keys.
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw ComputeClientError.decoding(String(describing: error))
        }
    }

    func providers() async throws -> [ComputeProvider] {
        try await decode(ComputeProvidersEnvelope.self,
                         send("api/compute/providers")).providers
    }

    func nodes() async throws -> [ComputeNode] {
        try await decode(ComputeNodesEnvelope.self,
                         send("api/compute/nodes")).nodes
    }

    func remoteInventory() async throws -> ComputeInventory {
        try await decode(ComputeInventoryEnvelope.self,
                         send("api/compute/models")).inventory
    }

    func jobs() async throws -> [ComputeJob] {
        try await decode(ComputeJobsEnvelope.self,
                         send("api/compute/jobs")).jobs
    }

    func quota() async throws -> [ComputeQuota] {
        try await decode(ComputeQuotaEnvelope.self,
                         send("api/compute/quota")).quota
    }

    func usage() async throws -> [ComputeUsage] {
        try await decode(ComputeUsageEnvelope.self,
                         send("api/compute/usage")).usage
    }

    func testProvider(_ id: String) async throws -> ComputeTestEnvelope {
        let body = try JSONSerialization.data(withJSONObject: ["provider_id": id])
        return try await decode(ComputeTestEnvelope.self,
                                send("api/compute/providers/test", method: "POST", body: body))
    }

    func addProvider(id: String, displayName: String, kind: String,
                     baseURL: String?, credentialRef: String?,
                     capabilities: [String]) async throws -> ComputeProvider {
        var body: [String: Any] = [
            "id": id,
            "display_name": displayName,
            "kind": kind,
            "allowed_capabilities": capabilities,
        ]
        if let baseURL, !baseURL.isEmpty { body["base_url"] = baseURL }
        if let credentialRef, !credentialRef.isEmpty { body["credential_ref"] = credentialRef }
        let data = try JSONSerialization.data(withJSONObject: body)
        let envelope = try await decode(ComputeProviderCreateEnvelope.self,
                                        send("api/compute/providers", method: "POST", body: data))
        guard envelope.ok, let provider = envelope.provider else {
            throw ComputeClientError.decoding("provider was not returned")
        }
        return provider
    }

    func registerNode(_ registration: [String: JSONValue]) async throws -> ComputeNode {
        let data = try JSONEncoder().encode(registration)
        let envelope = try await decode(ComputeNodeRegistrationEnvelope.self,
                                        send("api/compute/nodes/register", method: "POST", body: data))
        guard envelope.ok, let node = envelope.node else {
            throw ComputeClientError.decoding("node was not returned")
        }
        return node
    }

    func submit(provider: String, node: String, capability: String,
                policy: String, privacy: String,
                payload: [String: JSONValue]) async throws -> ComputeSubmitEnvelope {
        let obj: [String: Any] = [
            "provider_id": provider,
            "node_id": node,
            "capability": capability,
            "execution_policy": policy,
            "privacy": privacy,
            "payload": payload,
        ]
        let body = try JSONSerialization.data(withJSONObject: obj)
        return try await decode(ComputeSubmitEnvelope.self,
                                send("api/compute/jobs", method: "POST", body: body))
    }

    func cancel(_ id: String) async throws {
        let path = "api/compute/jobs/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")/cancel"
        _ = try await send(path, method: "POST", body: Data("{}".utf8))
    }

    func package(_ id: String) async throws -> [String: JSONValue] {
        let path = "api/compute/jobs/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")/package"
        return try await decode(ComputePackageEnvelope.self, send(path)).package
    }

    /// Records a result produced outside the service (for example in a manually
    /// linked notebook). This only transfers an already-computed result; it
    /// never starts a paid resource or executes code.
    func importResult(_ id: String, state: String,
                      result: JSONValue?) async throws -> ComputeImportEnvelope {
        var payload: [String: JSONValue] = ["state": .string(state), "imported": .bool(true)]
        if let result { payload["result"] = result }
        let body = try JSONEncoder().encode(payload)
        let path = "api/compute/jobs/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")/result"
        return try await decode(ComputeImportEnvelope.self,
                                send(path, method: "POST", body: body))
    }

    /// Run one short real ModelScope request through the reviewed adapter.
    /// The token comes from Keychain, is written to a 0600 file only for the
    /// adapter, and is never returned or logged.
    func modelscopeTest(_ request: ComputeConnectionRequest) async throws -> ComputeConnectionTestResult {
        guard let token = ComputeCredentials.read(), !token.isEmpty else {
            throw ComputeClientError.notConfigured
        }
        let root = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio")
        let tokenFile = root.appendingPathComponent("candidate/config/modelscope-token-\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: tokenFile.path, contents: nil,
                                       attributes: [.posixPermissions: 0o600])
        try token.write(to: tokenFile, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: tokenFile.path)
        let promptFile = root.appendingPathComponent("candidate/config/modelscope-prompt-\(UUID().uuidString).tmp")
        FileManager.default.createFile(atPath: promptFile.path, contents: nil,
                                       attributes: [.posixPermissions: 0o600])
        try request.prompt.write(to: promptFile, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                              ofItemAtPath: promptFile.path)
        let adapter = root.appendingPathComponent("scripts/modelscope_adapter.py")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", adapter.path, "chat",
                             "--model", request.modelID,
                             "--prompt-file", promptFile.path,
                             "--max-tokens", String(request.maxTokens),
                             "--token-file", tokenFile.path]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        return try await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                try? FileManager.default.removeItem(at: tokenFile)
                try? FileManager.default.removeItem(at: promptFile)
                continuation.resume(returning: Self.decodeModelscope(data))
            }
            do { try process.run() } catch {
                try? FileManager.default.removeItem(at: tokenFile)
                try? FileManager.default.removeItem(at: promptFile)
                continuation.resume(returning: ComputeConnectionTestResult(
                    ok: false, error: error.localizedDescription))
            }
        }
    }

    private static func decodeModelscope(_ data: Data) -> ComputeConnectionTestResult {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ComputeConnectionTestResult(ok: false, error: "invalid adapter response")
        }
        let ok = (obj["ok"] as? Bool) ?? false
        let status = obj["status"] as? Int
        let model = obj["model"] as? String
        let usage = obj["usage"].map { String(describing: $0) }
        let error = (obj["error"] as? String) ?? (obj["message"] as? String)
        return ComputeConnectionTestResult(ok: ok, status: status, model: model,
                                           usage: usage, error: error)
    }
}

enum ComputeClientError: LocalizedError {
    case notConfigured
    case unauthorized
    case http(Int, String)
    case decoding(String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "The Compute Fabric token is missing. Start the loopback service first."
        case .unauthorized:
            return "The Compute Fabric token was rejected."
        case .http(let code, let detail):
            return detail.isEmpty ? "Compute Fabric returned HTTP \(code)." : detail
        case .decoding(let detail):
            return "Unexpected Compute Fabric response: \(detail)"
        case .transport(let detail):
            return "Cannot reach Compute Fabric: \(detail)"
        }
    }
}
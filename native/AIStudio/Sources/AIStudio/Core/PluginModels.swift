import Foundation

/// Phase A/B/C — Native Swift models and bridge for Plugin Marketplace,
/// 19-Category / 5-Level Permission Engine, Agent Activity, and SSRF/Compatibility checks.
enum PluginApprovalLevel: String, CaseIterable, Codable, Identifiable {
    case denied
    case allowOnce = "allow_once"
    case allowConversation = "allow_conversation"
    case allowPlugin = "allow_plugin"
    case allowPersistent = "allow_persistent"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .denied: return "Denied"
        case .allowOnce: return "Allow Once"
        case .allowConversation: return "Conversation"
        case .allowPlugin: return "Allow Plugin"
        case .allowPersistent: return "Persistent"
        }
    }
}

enum ModelToolCompatMode: String, Codable, Equatable {
    case nativeToolCalling = "native_tool_calling"
    case jsonCompatAdapter = "json_compat_adapter"
    case safeChatFallback = "safe_chat_fallback"
}

struct PluginCatalogueItem: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let version: String
    let category: String
    let description: String
    let author: String?
    let sourceURL: String?
    let trustTier: String
    let transport: String
    let permissions: [String]
    let capabilities: [String]?
    let envKeys: [String]?
    let runtimeReady: Bool
    let installed: Bool
    let enabled: Bool
    let installedVersion: String?
    let needsPermissionReapproval: Bool?
    let permissionsState: [String: String]?

    enum CodingKeys: String, CodingKey {
        case id, name, version, category, description, author, transport, permissions, capabilities, installed, enabled
        case sourceURL = "source_url"
        case trustTier = "trust_tier"
        case envKeys = "env_keys"
        case runtimeReady = "runtime_ready"
        case installedVersion = "installed_version"
        case needsPermissionReapproval = "needs_permission_reapproval"
        case permissionsState = "permissions_state"
    }
}

struct AgentActivityItem: Identifiable, Codable, Equatable {
    let executionID: String
    let requestID: String?
    let modelID: String?
    let compatMode: String?
    let pluginID: String
    let toolName: String
    let permissionCategory: String
    let policyDecision: String
    let status: String
    let durationMS: Int
    let errorCode: String?
    let errorMessage: String?
    let createdAt: String

    var id: String { executionID }

    enum CodingKeys: String, CodingKey {
        case status
        case executionID = "execution_id"
        case requestID = "request_id"
        case modelID = "model_id"
        case compatMode = "compat_mode"
        case pluginID = "plugin_id"
        case toolName = "tool_name"
        case permissionCategory = "permission_category"
        case policyDecision = "policy_decision"
        case durationMS = "duration_ms"
        case errorCode = "error_code"
        case errorMessage = "error_message"
        case createdAt = "created_at"
    }
}

struct PluginsSummaryPayload: Codable {
    let ok: Bool
    let catalogue: CatalogueWrapper
    let permissionCategories: [String]
    let activity: [AgentActivityItem]

    struct CatalogueWrapper: Codable {
        let plugins: [PluginCatalogueItem]
    }

    enum CodingKeys: String, CodingKey {
        case ok, catalogue, activity
        case permissionCategories = "permission_categories"
    }
}

/// Pure-Swift security & routing helpers verified by `--unit-tests`.
enum AgentSecurityGuard {
    static let blockedHosts: Set<String> = [
        "localhost", "localhost.localdomain", "127.0.0.1", "::1",
        "169.254.169.254", "metadata.google.internal", "100.100.100.200",
    ]

    static func isAllowedExternalURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if blockedHosts.contains(host) { return false }
        if host.hasSuffix(".local") || host.hasSuffix(".internal") || host.hasSuffix(".localhost") { return false }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") || host.hasPrefix("169.254.") || host.hasPrefix("127.") {
            return false
        }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count == 4, let second = Int(parts[1]), (16...31).contains(second) {
                return false
            }
        }
        return true
    }

    static func compatMode(for modelID: String) -> ModelToolCompatMode {
        let lower = modelID.lowercased()
        if lower.contains("qwen2.5") || lower.contains("qwen3") || lower.contains("llama-3.1") {
            return .nativeToolCalling
        }
        if lower.contains("tinyllama") {
            return .safeChatFallback
        }
        return .jsonCompatAdapter
    }
}

/// Async CLI bridge to `integrations/nextgen_cli.py` for Plugin Marketplace & Agent Runtime.
final class PluginEcosystemClient: Sendable {
    static let shared = PluginEcosystemClient()

    private var cliPath: String {
        StudioPaths.integrationsRoot.appendingPathComponent("nextgen_cli.py").path
    }

    func runCLI(command: String, payload: [String: Any]? = nil) async -> Data? {
        let path = cliPath
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var args = [path, command]
        if let payload,
           let data = try? JSONSerialization.data(withJSONObject: payload),
           let str = String(data: data, encoding: .utf8) {
            args.append(str)
        }
        let finalArgs = args
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                proc.arguments = finalArgs
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                do {
                    try proc.run()
                    // PD-QA-009: drain both pipes to EOF on background queues
                    // before waiting; waitUntilExit() first deadlocks once
                    // output exceeds the 64 KB pipe buffer.
                    final class PipeDataBox: @unchecked Sendable {
                        private let lock = NSLock()
                        var data = Data()
                        func set(_ d: Data) { lock.withLock { data = d } }
                        func get() -> Data { lock.withLock { data } }
                    }
                    let queue = DispatchQueue(label: "aistudio.plugincli.drain", attributes: .concurrent)
                    let group = DispatchGroup()
                    let outBox = PipeDataBox()
                    let errBox = PipeDataBox()
                    group.enter()
                    queue.async {
                        outBox.set(outPipe.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }
                    group.enter()
                    queue.async {
                        errBox.set(errPipe.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }
                    proc.waitUntilExit()
                    _ = group.wait(timeout: .now() + 5)
                    let finalOut = outBox.get()
                    _ = errBox.get()
                    cont.resume(returning: proc.terminationStatus == 0 ? finalOut : nil)
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    func fetchSummary() async -> PluginsSummaryPayload? {
        guard let data = await runCLI(command: "plugins-summary") else { return nil }
        return try? JSONDecoder().decode(PluginsSummaryPayload.self, from: data)
    }

    func install(pluginID: String) async -> Bool {
        guard let data = await runCLI(command: "plugin-install", payload: ["plugin_id": pluginID, "enable": true]),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["ok"] as? Bool) == true
    }

    func uninstall(pluginID: String) async -> Bool {
        guard let data = await runCLI(command: "plugin-uninstall", payload: ["plugin_id": pluginID]),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["ok"] as? Bool) == true
    }

    func setPermission(pluginID: String, category: String, level: PluginApprovalLevel) async -> Bool {
        guard let data = await runCLI(
            command: "plugin-permission-set",
            payload: ["plugin_id": pluginID, "category": category, "decision": level.rawValue]
        ),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["ok"] as? Bool) == true
    }

    func validateManifestJSON(_ rawJSON: String) async -> (Bool, String) {
        guard let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (false, "Invalid JSON syntax")
        }
        guard let resData = await runCLI(command: "plugin-validate-manifest", payload: ["manifest": obj]),
              let res = try? JSONSerialization.jsonObject(with: resData) as? [String: Any] else {
            return (false, "Manifest validator unavailable")
        }
        let ok = (res["ok"] as? Bool) == true
        let errs = (res["errors"] as? [String]) ?? []
        return (ok, ok ? "Manifest valid (schema 1.0)" : errs.joined(separator: "; "))
    }
}

import Foundation

struct MCPServer: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var transport: String = "stdio"
    var command: String
    var args: [String]
    var endpointURL: String? = nil
    var enabled: Bool
    var approved: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, transport, command, args, endpointURL, enabled, approved
    }

    init(id: String, name: String, command: String, args: [String], enabled: Bool, approved: Bool = false, transport: String = "stdio", endpointURL: String? = nil) {
        self.id = id
        self.name = name
        self.transport = transport
        self.command = command
        self.args = args
        self.endpointURL = endpointURL
        self.enabled = enabled
        self.approved = approved
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        transport = try c.decodeIfPresent(String.self, forKey: .transport) ?? "stdio"
        command = try c.decodeIfPresent(String.self, forKey: .command) ?? ""
        args = try c.decodeIfPresent([String].self, forKey: .args) ?? []
        endpointURL = try c.decodeIfPresent(String.self, forKey: .endpointURL)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        approved = try c.decodeIfPresent(Bool.self, forKey: .approved) ?? false
    }
}

struct MCPToolSpec: Sendable, Hashable {
    var serverID: String
    var serverName: String
    var toolName: String
    var description: String
    var inputSchema: [String: JSONValue]

    var qualifiedName: String { "mcp__\(serverName)__\(toolName)" }
}

enum MCPRegistryError: LocalizedError, Equatable {
    case invalidName
    case invalidCommand(String)
    case notFound(String)
    case invalidRegistryData(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidName: return "MCP server name must be non-empty and cannot contain '__'."
        case .invalidCommand(let detail): return "Unsafe or invalid MCP server command: \(detail)"
        case .notFound(let id): return "MCP server not found: \(id)"
        case .invalidRegistryData(let detail): return "Invalid MCP registry data: \(detail)"
        case .saveFailed(let detail): return "Failed to persist MCP registry: \(detail)"
        }
    }
}

/// Persistent registry of local MCP servers and discovered tool specs.
/// Secrets are never stored here; servers read credentials from env/keychain.
/// Phase 4 hardening: all mutating operations (add, update, setApproved, setEnabled, remove)
/// throw on persistence failure, roll back in-memory state cleanly, use atomic writes with
/// 0o700 directory / 0o600 file permissions, and sanitize error messages.
final class MCPRegistry: @unchecked Sendable {
    static let shared = MCPRegistry()
    private let lock = NSLock()
    let file: URL
    private var servers: [MCPServer] = []
    private var specs: [MCPToolSpec] = []
    private(set) var lastSaveError: String?
    private(set) var lastLoadError: String?

    init(file: URL? = nil) {
        self.file = file ?? StudioPaths.mcpServersURL
        _ = try? reload()
    }

    static func isSafeCommand(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 512 else { return false }
        let forbidden = CharacterSet(charactersIn: ";|&$`\n\r<>")
        guard trimmed.rangeOfCharacter(from: forbidden) == nil else { return false }
        return trimmed.hasPrefix("/")
    }

    static func isSafeEndpointURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if scheme == "https" { return true }
        return scheme == "http" && (host == "127.0.0.1" || host == "localhost" || host == "::1")
    }

    /// Strip potential credentials/tokens from error strings before surfacing to UI or logs.
    static func sanitizeError(_ raw: String) -> String {
        let patterns = [
            #"(?i)(bearer\s+)[A-Za-z0-9._\-+/=]+"#,
            #"(?i)((?:api[_-]?key|token|secret|password|credential)\s*[:=]\s*)\S+"#,
            #"sk-[A-Za-z0-9_\-]{8,}"#,
        ]
        var out = raw
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat) {
                let range = NSRange(out.startIndex..., in: out)
                out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "[REDACTED]")
            }
        }
        return out
    }

    func list() -> [MCPServer] {
        lock.lock(); defer { lock.unlock() }
        return servers
    }

    func enabled() -> [MCPServer] {
        list().filter { $0.enabled && $0.approved }
    }

    func toolSpecs() -> [MCPToolSpec] {
        lock.lock(); defer { lock.unlock() }
        let approvedIDs = Set(servers.filter { $0.enabled && $0.approved }.map(\.id))
        return specs.filter { approvedIDs.contains($0.serverID) }
    }

    @discardableResult
    func reload() throws -> [MCPServer] {
        lock.lock(); defer { lock.unlock() }
        if !FileManager.default.fileExists(atPath: file.path) {
            servers = []
            lastLoadError = nil
            return servers
        }
        do {
            let data = try Data(contentsOf: file)
            var decoded = try JSONDecoder().decode([MCPServer].self, from: data)
            let remoteFile = file.deletingLastPathComponent().appendingPathComponent("mcp_remote_servers.json")
            if FileManager.default.fileExists(atPath: remoteFile.path),
               let remoteData = try? Data(contentsOf: remoteFile),
               let remoteDecoded = try? JSONDecoder().decode([MCPServer].self, from: remoteData) {
                let existingIDs = Set(decoded.map(\.id))
                for r in remoteDecoded where !existingIDs.contains(r.id) {
                    decoded.append(r)
                }
            }
            servers = decoded
            lastLoadError = nil
            return servers
        } catch {
            let msg = Self.sanitizeError(error.localizedDescription)
            lastLoadError = msg
            throw MCPRegistryError.invalidRegistryData(msg)
        }
    }

    func add(name: String, command: String, args: [String], approved: Bool = false) throws -> MCPServer {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.contains("__") else {
            throw MCPRegistryError.invalidName
        }
        let cleanCmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSafeCommand(cleanCmd) else {
            throw MCPRegistryError.invalidCommand("must be an absolute executable path without shell metacharacters")
        }
        let id = "mcp-" + String(UUID().uuidString.prefix(8)).lowercased()
        let server = MCPServer(id: id, name: cleanName, command: cleanCmd, args: args, enabled: true, approved: approved)
        lock.lock()
        let previousServers = servers
        servers.append(server)
        do {
            try saveLocked()
            lock.unlock()
            return server
        } catch {
            servers = previousServers
            lock.unlock()
            throw error
        }
    }

    func addRemote(name: String, endpointURL: String, approved: Bool = false) throws -> MCPServer {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.contains("__") else {
            throw MCPRegistryError.invalidName
        }
        let cleanURL = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSafeEndpointURL(cleanURL) else {
            throw MCPRegistryError.invalidCommand("remote MCP endpoint must use https:// or loopback http://")
        }
        let id = "mcp-" + String(UUID().uuidString.prefix(8)).lowercased()
        let server = MCPServer(id: id, name: cleanName, command: "", args: [], enabled: true, approved: approved, transport: "streamable_http", endpointURL: cleanURL)
        lock.lock()
        let previousServers = servers
        servers.append(server)
        do {
            try saveLocked()
            lock.unlock()
            return server
        } catch {
            servers = previousServers
            lock.unlock()
            throw error
        }
    }

    func update(_ updated: MCPServer) throws {
        let cleanName = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.contains("__") else {
            throw MCPRegistryError.invalidName
        }
        let cleanCmd = updated.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.transport == "streamable_http" {
            guard let ep = updated.endpointURL, Self.isSafeEndpointURL(ep) else {
                throw MCPRegistryError.invalidCommand("remote MCP endpoint must use https:// or loopback http://")
            }
        } else {
            guard Self.isSafeCommand(cleanCmd) else {
                throw MCPRegistryError.invalidCommand("must be an absolute executable path without shell metacharacters")
            }
        }
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == updated.id }) else {
            lock.unlock()
            throw MCPRegistryError.notFound(updated.id)
        }
        let previous = servers[i]
        var normalized = updated
        normalized.name = cleanName
        normalized.command = cleanCmd
        servers[i] = normalized
        do {
            try saveLocked()
            lock.unlock()
        } catch {
            servers[i] = previous
            lock.unlock()
            throw error
        }
    }

    func setApproved(_ id: String, _ value: Bool) throws {
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            throw MCPRegistryError.notFound(id)
        }
        let previous = servers[i].approved
        servers[i].approved = value
        do {
            try saveLocked()
            lock.unlock()
        } catch {
            servers[i].approved = previous
            lock.unlock()
            throw error
        }
    }

    func remove(id: String) throws {
        lock.lock()
        guard servers.contains(where: { $0.id == id }) else {
            lock.unlock()
            throw MCPRegistryError.notFound(id)
        }
        let previousServers = servers
        let previousSpecs = specs
        servers.removeAll { $0.id == id }
        specs.removeAll { $0.serverID == id }
        do {
            try saveLocked()
            lock.unlock()
        } catch {
            servers = previousServers
            specs = previousSpecs
            lock.unlock()
            throw error
        }
    }

    func setEnabled(_ id: String, _ value: Bool) throws {
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            throw MCPRegistryError.notFound(id)
        }
        let previous = servers[i].enabled
        servers[i].enabled = value
        do {
            try saveLocked()
            lock.unlock()
        } catch {
            servers[i].enabled = previous
            lock.unlock()
            throw error
        }
    }

    func cacheTools(_ serverID: String, _ tools: [MCPToolSpec]) {
        lock.lock()
        specs.removeAll { $0.serverID == serverID }
        specs.append(contentsOf: tools)
        lock.unlock()
    }

    /// BUG-0005 & Phase 4 fix: directory gets 0o700, JSON file is written atomically
    /// and chmod'd to 0o600. Original file is preserved on failure; errors are sanitized and thrown.
    private func saveLocked() throws {
        let dir = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(servers)
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            lastSaveError = nil
            lastLoadError = nil
        } catch {
            let msg = Self.sanitizeError(error.localizedDescription)
            lastSaveError = msg
            throw MCPRegistryError.saveFailed(msg)
        }
    }
}

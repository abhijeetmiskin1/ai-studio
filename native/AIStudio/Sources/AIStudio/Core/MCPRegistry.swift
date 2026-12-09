import Foundation

struct MCPServer: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var command: String
    var args: [String]
    var enabled: Bool
    var approved: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, command, args, enabled, approved
    }

    init(id: String, name: String, command: String, args: [String], enabled: Bool, approved: Bool = false) {
        self.id = id
        self.name = name
        self.command = command
        self.args = args
        self.enabled = enabled
        self.approved = approved
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        command = try c.decode(String.self, forKey: .command)
        args = try c.decode([String].self, forKey: .args)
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

enum MCPRegistryError: LocalizedError {
    case invalidName
    case invalidCommand(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidName: return "MCP server name must be non-empty and cannot contain '__'."
        case .invalidCommand(let detail): return "Unsafe or invalid MCP server command: \(detail)"
        case .saveFailed(let detail): return "Failed to persist MCP registry: \(detail)"
        }
    }
}

/// Persistent registry of local MCP servers and discovered tool specs.
/// Secrets are never stored here; servers read credentials from env/keychain.
final class MCPRegistry: @unchecked Sendable {
    static let shared = MCPRegistry()
    private let lock = NSLock()
    let file: URL
    private var servers: [MCPServer] = []
    private var specs: [MCPToolSpec] = []
    private(set) var lastSaveError: String?

    init(file: URL? = nil) {
        self.file = file ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/candidate/config/mcp_servers.json")
        load()
    }

    static func isSafeCommand(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 512 else { return false }
        let forbidden = CharacterSet(charactersIn: ";|&$`\n\r<>")
        guard trimmed.rangeOfCharacter(from: forbidden) == nil else { return false }
        return trimmed.hasPrefix("/")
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
        servers.append(server)
        do {
            try saveLocked()
            lock.unlock()
            return server
        } catch {
            servers.removeAll { $0.id == id }
            lock.unlock()
            throw error
        }
    }

    func setApproved(_ id: String, _ value: Bool) throws {
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == id }) else { lock.unlock(); return }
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

    func remove(id: String) {
        lock.lock()
        servers.removeAll { $0.id == id }
        specs.removeAll { $0.serverID == id }
        try? saveLocked()
        lock.unlock()
    }

    func setEnabled(_ id: String, _ value: Bool) {
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == id }) else { lock.unlock(); return }
        servers[i].enabled = value
        try? saveLocked()
        lock.unlock()
    }

    func cacheTools(_ serverID: String, _ tools: [MCPToolSpec]) {
        lock.lock()
        specs.removeAll { $0.serverID == serverID }
        specs.append(contentsOf: tools)
        lock.unlock()
    }

    private func load() {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode([MCPServer].self, from: data) else { return }
        servers = decoded
    }

    /// BUG-0005 fix: directory gets 0o700 (executable bit required to traverse/create files),
    /// and the JSON file itself gets 0o600 after atomic write. Errors are surfaced.
    private func saveLocked() throws {
        let dir = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            let data = try JSONEncoder().encode(servers)
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
            throw MCPRegistryError.saveFailed(error.localizedDescription)
        }
    }
}

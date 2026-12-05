import Foundation

struct MCPServer: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var command: String
    var args: [String]
    var enabled: Bool
}

struct MCPToolSpec: Sendable, Hashable {
    var serverID: String
    var serverName: String
    var toolName: String
    var description: String
    var inputSchema: [String: JSONValue]

    var qualifiedName: String { "mcp__\(serverName)__\(toolName)" }
}

/// Persistent registry of local MCP servers and discovered tool specs.
/// Secrets are never stored here; servers read credentials from env/keychain.
final class MCPRegistry: @unchecked Sendable {
    static let shared = MCPRegistry()
    private let lock = NSLock()
    private let file = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/config/mcp_servers.json")
    private var servers: [MCPServer] = []
    private var specs: [MCPToolSpec] = []

    init() { load() }

    func list() -> [MCPServer] {
        lock.lock(); defer { lock.unlock() }
        return servers
    }

    func enabled() -> [MCPServer] {
        list().filter(\.enabled)
    }

    func toolSpecs() -> [MCPToolSpec] {
        lock.lock(); defer { lock.unlock() }
        return specs
    }

    func add(name: String, command: String, args: [String]) throws -> MCPServer {
        let id = "mcp-" + String(UUID().uuidString.prefix(8)).lowercased()
        let server = MCPServer(id: id, name: name, command: command, args: args, enabled: true)
        lock.lock(); servers.append(server); saveLocked(); lock.unlock()
        return server
    }

    func remove(id: String) {
        lock.lock()
        servers.removeAll { $0.id == id }
        specs.removeAll { $0.serverID == id }
        saveLocked(); lock.unlock()
    }

    func setEnabled(_ id: String, _ value: Bool) {
        lock.lock()
        guard let i = servers.firstIndex(where: { $0.id == id }) else { lock.unlock(); return }
        servers[i].enabled = value
        saveLocked(); lock.unlock()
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

    private func saveLocked() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: file.deletingLastPathComponent().path)
        guard let data = try? JSONEncoder().encode(servers) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
import Foundation

/// Minimal newline-delimited JSON-RPC stdio client for local MCP servers.
final class MCPStdioClient: @unchecked Sendable {
    private let server: MCPServer
    private let lock = NSLock()
    private var process: Process?
    private var stdin: Pipe?
    private var responses: [Int: JSONValue] = [:]
    private var waiters: [Int: DispatchSemaphore] = [:]
    private var nextID = 1
    private var running = false

    init(_ server: MCPServer) { self.server = server }

    func isRunning() -> Bool { lock.lock(); defer { lock.unlock() }; return running }

    func start() throws {
        lock.lock()
        if running { lock.unlock(); return }
        lock.unlock()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: server.command)
        p.arguments = server.args
        p.environment = ["PATH": "/usr/bin:/bin:/opt/homebrew/bin", "HOME": NSHomeDirectory()]
        let out = Pipe(); let input = Pipe()
        p.standardOutput = out; p.standardError = Pipe(); p.standardInput = input
        try p.run()
        lock.lock(); process = p; stdin = input; running = true; lock.unlock()
        let handle = out.fileHandleForReading
        let t = Thread { [weak self] in
            while true {
                guard let line = String(data: handle.availableData, encoding: .utf8), !line.isEmpty else { break }
                self?.ingest(line)
            }
        }
        t.start()
        _ = try request(method: "initialize", params: [
            "protocolVersion": .string("2025-06-18"),
            "capabilities": .object([:]),
            "clientInfo": .object(["name": .string("AIStudio"), "version": .string("1.5.9")]),
        ])
        try notify(method: "notifications/initialized")
    }

    func stop() {
        lock.lock()
        running = false
        let p = process
        process = nil; stdin = nil
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    func tools() throws -> [MCPToolSpec] {
        let result = try request(method: "tools/list", params: [:])
        guard let list = result.mcpObject?["tools"]?.mcpArray else { return [] }
        return list.compactMap { item in
            guard let o = item.mcpObject,
                  let name = o["name"]?.mcpString else { return nil }
            return MCPToolSpec(serverID: server.id, serverName: server.name,
                               toolName: name,
                               description: o["description"]?.mcpString ?? "",
                               inputSchema: o["inputSchema"]?.mcpObject ?? [:])
        }
    }

    func call(_ tool: String, args: [String: JSONValue]) throws -> String {
        let result = try request(method: "tools/call", params: [
            "name": .string(tool), "arguments": .object(args),
        ])
        if let content = result.mcpObject?["content"]?.mcpArray,
           let text = content.first?.mcpObject?["text"]?.mcpString {
            return text
        }
        return result.mcpObject?["structuredContent"]?.mcpString ?? "ok"
    }

    private func request(method: String, params: [String: JSONValue]) throws -> JSONValue {
        lock.lock()
        let id = nextID; nextID += 1
        let sem = DispatchSemaphore(value: 0)
        waiters[id] = sem
        let handle = stdin?.fileHandleForWriting
        lock.unlock()
        guard let handle else { throw MCPBridgeError.notRunning }
        let body: [String: JSONValue] = [
            "jsonrpc": .string("2.0"), "id": .number(Double(id)),
            "method": .string(method), "params": .object(params),
        ]
        var payload = try JSONEncoder().encode(body)
        payload.append(0x0a)
        handle.write(payload)
        if sem.wait(timeout: .now() + 60) == .timedOut {
            lock.lock(); waiters.removeValue(forKey: id); lock.unlock()
            throw MCPBridgeError.timeout(method)
        }
        lock.lock()
        let value = responses.removeValue(forKey: id)
        waiters.removeValue(forKey: id)
        lock.unlock()
        guard let value else { throw MCPBridgeError.timeout(method) }
        if let err = value.mcpObject?["error"]?.mcpObject,
           let message = err["message"]?.mcpString {
            throw MCPBridgeError.server(message)
        }
        return value.mcpObject?["result"] ?? .null
    }

    private func notify(method: String) throws {
        lock.lock(); let handle = stdin?.fileHandleForWriting; lock.unlock()
        guard let handle else { throw MCPBridgeError.notRunning }
        var payload = try JSONEncoder().encode(["jsonrpc": "2.0", "method": method])
        payload.append(0x0a)
        handle.write(payload)
    }

    private func ingest(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["id"] as? Int else { return }
        lock.lock()
        responses[id] = JSONValue.from(obj)
        let sem = waiters[id]
        lock.unlock()
        sem?.signal()
    }
}

actor MCPToolBridge {
    static let shared = MCPToolBridge()
    private var clients: [String: MCPStdioClient] = [:]

    func sync() async {
        for server in MCPRegistry.shared.enabled() where clients[server.id] == nil {
            let client = MCPStdioClient(server)
            clients[server.id] = client
            do {
                try client.start()
                MCPRegistry.shared.cacheTools(server.id, try client.tools())
            } catch {
                MCPRegistry.shared.cacheTools(server.id, [])
            }
        }
    }

    func stop(_ id: String) {
        clients[id]?.stop()
        clients.removeValue(forKey: id)
    }

    func call(_ qualified: String, args: [String: JSONValue]) throws -> String {
        guard qualified.hasPrefix("mcp__") else { throw MCPBridgeError.badTool }
        let rest = String(qualified.dropFirst(5))
        let parts = rest.split(separator: "_", maxSplits: 1)
        guard parts.count == 2 else { throw MCPBridgeError.badTool }
        let serverName = String(parts[0])
        let tool = String(parts[1])
        guard let server = MCPRegistry.shared.enabled().first(where: { $0.name == serverName }),
              let client = clients[server.id] else { throw MCPBridgeError.notRunning }
        return try client.call(tool, args: args)
    }
}

enum MCPBridgeError: LocalizedError {
    case notRunning, badTool
    case timeout(String)
    case server(String)
    var errorDescription: String? {
        switch self {
        case .notRunning: return "MCP server is not running."
        case .badTool: return "Invalid MCP tool name."
        case .timeout(let m): return "MCP call timed out: \(m)"
        case .server(let m): return "MCP server error: \(m)"
        }
    }
}

private extension JSONValue {
    var mcpObject: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var mcpArray: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var mcpString: String? { if case .string(let s) = self { return s }; return nil }
    static func from(_ value: Any) -> JSONValue? {
        switch value {
        case let s as String: return .string(s)
        case let b as Bool: return .bool(b)
        case let n as NSNumber: return .number(n.doubleValue)
        case let a as [Any]: return .array(a.compactMap { from($0) })
        case let d as [String: Any]: return .object(d.compactMapValues { from($0) })
        default: return nil
        }
    }
}


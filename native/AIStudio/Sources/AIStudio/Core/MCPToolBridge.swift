import Foundation
import Darwin

struct MCPAuditEntry: Codable, Sendable {
    var timestamp: String
    var serverID: String
    var serverName: String
    var toolName: String
    var argsRedacted: [String: String]
    var approved: Bool
    var status: String
    var error: String?
}

/// Minimal newline-delimited JSON-RPC stdio client for local MCP servers.
/// BUG-0006 fixes: drains stderr asynchronously, buffers split stdout chunks across reads,
/// and escalates SIGTERM -> SIGKILL in stop().
final class MCPStdioClient: @unchecked Sendable {
    private let server: MCPServer
    private let lock = NSLock()
    private var process: Process?
    private var stdin: Pipe?
    private var responses: [Int: JSONValue] = [:]
    private var waiters: [Int: DispatchSemaphore] = [:]
    private var stdoutBuffer = Data()
    private var nextID = 1
    private var running = false
    private let requestTimeout: TimeInterval

    init(_ server: MCPServer, requestTimeout: TimeInterval = 60) {
        self.server = server
        self.requestTimeout = requestTimeout
    }

    func isRunning() -> Bool { lock.lock(); defer { lock.unlock() }; return running }

    func start() throws {
        lock.lock()
        if running { lock.unlock(); return }
        lock.unlock()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: server.command)
        p.arguments = server.args
        p.environment = ["PATH": "/usr/bin:/bin:/opt/homebrew/bin", "HOME": NSHomeDirectory()]
        let out = Pipe()
        let err = Pipe()
        let input = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = input
        try p.run()
        lock.lock(); process = p; stdin = input; stdoutBuffer.removeAll(); running = true; lock.unlock()

        // Drain stderr continuously so chatty MCP servers never deadlock on pipe buffer fill.
        let errHandle = err.fileHandleForReading
        let errThread = Thread {
            while true {
                let chunk = errHandle.availableData
                if chunk.isEmpty { break }
            }
        }
        errThread.start()

        // Buffer stdout and split strictly on newline (0x0A) so split/coalesced chunks parse reliably.
        let outHandle = out.fileHandleForReading
        let outThread = Thread { [weak self] in
            while true {
                let chunk = outHandle.availableData
                if chunk.isEmpty { break }
                self?.ingestChunk(chunk)
            }
            self?.handleEOF()
        }
        outThread.start()

        _ = try request(method: "initialize", params: [
            "protocolVersion": .string("2025-06-18"),
            "capabilities": .object([:]),
            "clientInfo": .object(["name": .string("AIStudio"), "version": .string("1.5.35")]),
        ])
        try notify(method: "notifications/initialized")
    }

    func stop() {
        lock.lock()
        running = false
        let p = process
        process = nil; stdin = nil
        let pending = Array(waiters.values)
        waiters.removeAll()
        lock.unlock()
        for sem in pending { sem.signal() }
        guard let p, p.isRunning else { return }
        p.terminate()
        let deadline = Date().addingTimeInterval(0.35)
        while p.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if p.isRunning {
            kill(p.processIdentifier, SIGKILL)
        }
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
        if sem.wait(timeout: .now() + requestTimeout) == .timedOut {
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

    private func handleEOF() {
        lock.lock()
        running = false
        let pending = Array(waiters.values)
        waiters.removeAll()
        lock.unlock()
        for sem in pending { sem.signal() }
    }

    /// Exposed internally for unit testing split/coalesced chunk ingestion.
    func ingestChunk(_ chunk: Data) {
        var lines: [String] = []
        lock.lock()
        stdoutBuffer.append(chunk)
        while let nl = stdoutBuffer.firstIndex(of: 0x0a) {
            let lineData = stdoutBuffer.subdata(in: stdoutBuffer.startIndex..<nl)
            stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...nl)
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line)
            }
        }
        lock.unlock()
        for line in lines {
            ingestLine(line)
        }
    }

    private func ingestLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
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
    private(set) var auditLog: [MCPAuditEntry] = []

    private static let sensitiveKeyFragments = ["key", "token", "secret", "password", "auth", "credential"]

    static func parseQualifiedName(_ qualified: String) -> (server: String, tool: String)? {
        guard qualified.hasPrefix("mcp__") else { return nil }
        let rest = String(qualified.dropFirst(5))
        guard let sep = rest.range(of: "__") else { return nil }
        let server = String(rest[..<sep.lowerBound])
        let tool = String(rest[sep.upperBound...])
        guard !server.isEmpty, !tool.isEmpty else { return nil }
        return (server, tool)
    }

    static func redactArgs(_ args: [String: JSONValue]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in args {
            let low = k.lowercased()
            if sensitiveKeyFragments.contains(where: { low.contains($0) }) {
                out[k] = "[REDACTED]"
            } else {
                out[k] = String(describing: v)
            }
        }
        return out
    }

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
        guard let parsed = Self.parseQualifiedName(qualified) else {
            throw MCPBridgeError.badTool
        }
        let serverName = parsed.server
        let tool = parsed.tool
        let redacted = Self.redactArgs(args)
        let now = ISO8601DateFormatter().string(from: Date())

        guard let server = MCPRegistry.shared.list().first(where: { $0.name == serverName && $0.enabled }) else {
            auditLog.append(MCPAuditEntry(timestamp: now, serverID: "unknown", serverName: serverName, toolName: tool, argsRedacted: redacted, approved: false, status: "denied_not_enabled", error: "Server not enabled"))
            throw MCPBridgeError.notRunning
        }
        guard server.approved else {
            auditLog.append(MCPAuditEntry(timestamp: now, serverID: server.id, serverName: serverName, toolName: tool, argsRedacted: redacted, approved: false, status: "denied_unapproved", error: "Server requires explicit user approval"))
            throw MCPBridgeError.unapproved(serverName)
        }
        guard let client = clients[server.id] else {
            auditLog.append(MCPAuditEntry(timestamp: now, serverID: server.id, serverName: serverName, toolName: tool, argsRedacted: redacted, approved: true, status: "error_not_running", error: "Client not running"))
            throw MCPBridgeError.notRunning
        }
        do {
            let result = try client.call(tool, args: args)
            auditLog.append(MCPAuditEntry(timestamp: now, serverID: server.id, serverName: serverName, toolName: tool, argsRedacted: redacted, approved: true, status: "ok", error: nil))
            return result
        } catch {
            auditLog.append(MCPAuditEntry(timestamp: now, serverID: server.id, serverName: serverName, toolName: tool, argsRedacted: redacted, approved: true, status: "error", error: error.localizedDescription))
            throw error
        }
    }
}

enum MCPBridgeError: LocalizedError {
    case notRunning, badTool
    case unapproved(String)
    case timeout(String)
    case server(String)
    var errorDescription: String? {
        switch self {
        case .notRunning: return "MCP server is not running."
        case .badTool: return "Invalid MCP tool name."
        case .unapproved(let s): return "MCP server '\(s)' is not approved for tool execution."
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

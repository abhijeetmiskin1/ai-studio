import Foundation

/// Minimal MCP stdio client for the official Colab browser MCP server.
/// Newline-delimited JSON-RPC. The server owns the pairing token and opens
/// the consent page itself; this client never reads or logs the token.
final class ColabMCPClient: @unchecked Sendable {
    static let shared = ColabMCPClient()
    private let cli = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/environments/mcp/colab-mcp/bin/colab-mcp")
    private let logDir = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/logs/colab-mcp")
    private let stateLock = NSLock()
    private var process: Process?
    private var stdin: Pipe?
    private var responses: [Int: JSONValue] = [:]
    private var waiters: [Int: DispatchSemaphore] = [:]
    private var nextID = 1
    private var reader: Thread?
    private var running = false

    private struct Request: Encodable {
        let jsonrpc = "2.0"
        let id: Int
        let method: String
        let params: AnyJSON?
    }
    private struct Notification: Encodable {
        let jsonrpc = "2.0"
        let method: String
        let params: AnyJSON?
    }

    func isRunning() -> Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return running
    }

    func start() throws {
        stateLock.lock()
        if running { stateLock.unlock(); return }
        stateLock.unlock()
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            throw ColabMCPError.cliMissing
        }
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: logDir.path)
        let p = Process()
        p.executableURL = cli
        p.arguments = ["-l", logDir.path]
        p.environment = ["PATH": "/usr/bin:/bin:/opt/homebrew/bin", "HOME": NSHomeDirectory()]
        let out = Pipe(); let err = Pipe(); let input = Pipe()
        p.standardOutput = out; p.standardError = err; p.standardInput = input
        try p.run()
        stateLock.lock()
        process = p; stdin = input; running = true
        stateLock.unlock()
        let handle = out.fileHandleForReading
        let t = Thread { [weak self] in
            while true {
                guard let line = String(data: handle.availableData, encoding: .utf8), !line.isEmpty else { break }
                self?.ingest(line)
            }
        }
        reader = t
        t.start()
        _ = try request(method: "initialize", params: AnyJSON([
            "protocolVersion": "2025-06-18",
            "capabilities": [:],
            "clientInfo": ["name": "AIStudio", "version": "1.5.0"],
        ]))
        try notify(method: "notifications/initialized")
    }

    func stop() {
        stateLock.lock()
        running = false
        let p = process
        let r = reader
        process = nil; stdin = nil; reader = nil
        stateLock.unlock()
        if let p, p.isRunning { p.terminate() }
        r?.cancel()
    }

    func tools() throws -> [String] {
        let result = try request(method: "tools/list", params: AnyJSON([:]))
        guard let obj = result.objectValue,
              let list = obj["tools"]?.mcpArray else { return [] }
        return list.compactMap { $0.mcpObject?["name"]?.mcpString }
    }

    func openBrowserConnection() throws -> Bool {
        let result = try request(method: "tools/call", params: AnyJSON([
            "name": "open_colab_browser_connection",
            "arguments": [:],
        ]))
        if let b = result.mcpObject?["result"]?.mcpBool { return b }
        if let content = result.mcpObject?["content"]?.mcpArray,
           let text = content.first?.mcpObject?["text"]?.mcpString {
            return text == "true"
        }
        return false
    }

    func callTool(_ name: String, arguments: [String: JSONValue]) throws -> JSONValue {
        try request(method: "tools/call", params: AnyJSON([
            "name": name,
            "arguments": arguments,
        ]))
    }

    private func request(method: String, params: AnyJSON?) throws -> JSONValue {
        stateLock.lock()
        let id = nextID; nextID += 1
        let sem = DispatchSemaphore(value: 0)
        waiters[id] = sem
        let handle = stdin?.fileHandleForWriting
        stateLock.unlock()
        guard let handle else { throw ColabMCPError.notRunning }
        let req = Request(id: id, method: method, params: params)
        let data = try JSONEncoder().encode(req)
        var payload = data
        payload.append(0x0a)
        handle.write(payload)
        if sem.wait(timeout: .now() + 90) == .timedOut {
            stateLock.lock(); waiters.removeValue(forKey: id); stateLock.unlock()
            throw ColabMCPError.timeout(method)
        }
        stateLock.lock()
        let value = responses.removeValue(forKey: id)
        waiters.removeValue(forKey: id)
        stateLock.unlock()
        guard let value else { throw ColabMCPError.timeout(method) }
        if let err = value.mcpObject?["error"]?.mcpObject,
           let message = err["message"]?.mcpString {
            throw ColabMCPError.server(message)
        }
        return value.mcpObject?["result"] ?? .null
    }

    private func notify(method: String) throws {
        stateLock.lock(); let handle = stdin?.fileHandleForWriting; stateLock.unlock()
        guard let handle else { throw ColabMCPError.notRunning }
        let note = Notification(method: method, params: nil)
        var payload = try JSONEncoder().encode(note)
        payload.append(0x0a)
        handle.write(payload)
    }

    private func ingest(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["id"] as? Int else { return }
        stateLock.lock()
        responses[id] = JSONValue.from(obj)
        let sem = waiters[id]
        stateLock.unlock()
        sem?.signal()
    }
}

enum ColabMCPError: LocalizedError {
    case cliMissing, notRunning
    case timeout(String)
    case server(String)
    var errorDescription: String? {
        switch self {
        case .cliMissing: return "Official Colab browser MCP server is not installed."
        case .notRunning: return "Colab browser bridge is not running."
        case .timeout(let m): return "Colab browser bridge timed out during \(m)."
        case .server(let m): return "Colab browser bridge error: \(m)"
        }
    }
}

private extension JSONValue {
    var mcpObject: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var mcpArray: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var mcpString: String? { if case .string(let s) = self { return s }; return nil }
    var mcpBool: Bool? { if case .bool(let b) = self { return b }; return nil }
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

/// Encodes arbitrary JSON-RPC params while keeping the request body typed.
private struct AnyJSON: Encodable {
    private let encode: (Encoder) throws -> Void
    init(_ value: Encodable) {
        self.encode = { encoder in
            var c = encoder.singleValueContainer()
            try c.encode(value)
        }
    }
    init(_ dictionary: [String: Any]) {
        let converted = dictionary.mapValues { JSONValue.from($0) ?? .null }
        self.encode = { encoder in
            var c = encoder.singleValueContainer()
            try c.encode(converted)
        }
    }
    func encode(to encoder: Encoder) throws { try encode(encoder) }
}
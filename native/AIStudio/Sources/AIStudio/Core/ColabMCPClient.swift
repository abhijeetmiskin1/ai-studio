import Foundation
import Darwin

/// Explicit, non-conflating connection states for the Colab MCP browser bridge.
/// Starting the local stdio process MUST NOT be presented as browser pairing or
/// notebook connectivity.
enum ColabConnectionState: Equatable, Sendable {
    case disconnected
    case processStarted
    case protocolInitialized
    case websocketListenerAvailable(port: Int?)
    case browserPaired
    case notebookSessionAvailable
    case error(String)

    var displayLabel: String {
        switch self {
        case .disconnected: return "DISCONNECTED"
        case .processStarted: return "PROCESS STARTED"
        case .protocolInitialized: return "PROTOCOL ONLY (UNPAIRED)"
        case .websocketListenerAvailable: return "WS LISTENING (UNPAIRED)"
        case .browserPaired: return "BROWSER PAIRED"
        case .notebookSessionAvailable: return "NOTEBOOK SESSION READY"
        case .error: return "ERROR"
        }
    }

    var detailDescription: String {
        switch self {
        case .disconnected:
            return "Colab MCP bridge is not running."
        case .processStarted:
            return "Local colab-mcp process started; MCP handshake pending."
        case .protocolInitialized:
            return "Local MCP stdio protocol initialized; browser tab is NOT paired."
        case .websocketListenerAvailable(let port):
            if let port {
                return "Local WebSocket listener available on 127.0.0.1:\(port); browser tab is NOT paired."
            }
            return "Local WebSocket listener available; browser tab is NOT paired."
        case .browserPaired:
            return "Browser tab paired with colab-mcp; verify notebook session by invoking a notebook tool."
        case .notebookSessionAvailable:
            return "Browser paired and active Colab notebook session verified."
        case .error(let msg):
            return "Colab MCP error: \(msg)"
        }
    }

    /// True ONLY when an actual browser-paired notebook session is confirmed.
    var isNotebookVerified: Bool {
        if case .notebookSessionAvailable = self { return true }
        return false
    }

    var isBrowserPairedOrReady: Bool {
        switch self {
        case .browserPaired, .notebookSessionAvailable: return true
        default: return false
        }
    }
}

/// Minimal MCP stdio client for the official Colab browser MCP server.
/// Newline-delimited JSON-RPC. The server owns the pairing token and opens
/// the consent page itself; this client never reads or logs the token.
final class ColabMCPClient: @unchecked Sendable {
    static let shared = ColabMCPClient()
    private let cli = StudioPaths.environmentsRoot.appendingPathComponent("mcp/colab-mcp/bin/colab-mcp")
    private let logDir = StudioPaths.logsRoot.appendingPathComponent("colab-mcp")
    private let stateLock = NSLock()
    private var process: Process?
    private var stdin: Pipe?
    private var responses: [Int: JSONValue] = [:]
    private var waiters: [Int: DispatchSemaphore] = [:]
    private var stdoutBuffer = Data()
    private var nextID = 1
    private var reader: Thread?
    private var running = false
    private var _state: ColabConnectionState = .disconnected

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
        return running && (process?.isRunning ?? false)
    }

    var connectionState: ColabConnectionState {
        stateLock.lock(); defer { stateLock.unlock() }
        if running && !(process?.isRunning ?? false) {
            return .error("Colab bridge process exited unexpectedly.")
        }
        return _state
    }

    /// Parse a WebSocket localhost port from a log line without capturing any pairing token.
    static func parseWebSocketPort(from logLine: String) -> Int? {
        guard let range = logLine.range(of: #"ws://(?:localhost|127\.0\.0\.1):(\d+)"#, options: .regularExpression) else {
            return nil
        }
        let match = String(logLine[range])
        guard let colon = match.lastIndex(of: ":") else { return nil }
        return Int(match[match.index(after: colon)...])
    }

    func start() throws {
        stateLock.lock()
        if running && (process?.isRunning ?? false) { stateLock.unlock(); return }
        stateLock.unlock()
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            setState(.error(ColabMCPError.cliMissing.localizedDescription))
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
        do {
            try p.run()
        } catch {
            setState(.error(error.localizedDescription))
            throw error
        }
        stateLock.lock()
        process = p; stdin = input; stdoutBuffer.removeAll(); running = true
        _state = .processStarted
        stateLock.unlock()

        // Drain stderr continuously so FastMCP startup warnings/logs never deadlock the pipe.
        // Detect WebSocket listener port if logged, without ever storing or logging any token.
        let errHandle = err.fileHandleForReading
        let errThread = Thread { [weak self] in
            while true {
                let chunk = errHandle.availableData
                if chunk.isEmpty { break }
                if let text = String(data: chunk, encoding: .utf8),
                   let port = Self.parseWebSocketPort(from: text) {
                    self?.promoteToWebSocketListening(port: port)
                }
            }
        }
        errThread.start()

        // Buffer stdout and split strictly on newline (0x0A) so split/coalesced chunks parse reliably.
        let handle = out.fileHandleForReading
        let t = Thread { [weak self] in
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                self?.ingestChunk(chunk)
            }
            self?.handleEOF()
        }
        reader = t
        t.start()

        do {
            _ = try request(method: "initialize", params: AnyJSON([
                "protocolVersion": "2025-06-18",
                "capabilities": [:],
                "clientInfo": ["name": "AIStudio", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"],
            ]))
            try notify(method: "notifications/initialized")
            stateLock.lock()
            if case .processStarted = _state {
                _state = .protocolInitialized
            }
            stateLock.unlock()
        } catch {
            stop()
            setState(.error(error.localizedDescription))
            throw error
        }
    }

    func stop() {
        stateLock.lock()
        running = false
        _state = .disconnected
        let p = process
        let r = reader
        process = nil; stdin = nil; reader = nil
        let pending = Array(waiters.values)
        waiters.removeAll()
        stateLock.unlock()
        for sem in pending { sem.signal() }
        r?.cancel()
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
        var paired = false
        if let b = result.mcpObject?["result"]?.mcpBool {
            paired = b
        } else if let content = result.mcpObject?["content"]?.mcpArray,
                  let text = content.first?.mcpObject?["text"]?.mcpString {
            paired = (text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true")
        }
        if paired {
            setState(.browserPaired)
        }
        return paired
    }

    func callTool(_ name: String, arguments: [String: JSONValue]) throws -> JSONValue {
        let result = try request(method: "tools/call", params: AnyJSON([
            "name": name,
            "arguments": arguments,
        ]))
        let isErr = result.mcpObject?["isError"]?.mcpBool ?? false
        if !isErr && name != "open_colab_browser_connection" {
            stateLock.lock()
            if _state.isBrowserPairedOrReady {
                _state = .notebookSessionAvailable
            }
            stateLock.unlock()
        }
        return result
    }

    private func setState(_ newState: ColabConnectionState) {
        stateLock.lock()
        _state = newState
        stateLock.unlock()
    }

    private func promoteToWebSocketListening(port: Int) {
        stateLock.lock()
        switch _state {
        case .processStarted, .protocolInitialized:
            _state = .websocketListenerAvailable(port: port)
        default:
            break
        }
        stateLock.unlock()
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
        do {
            try handle.write(contentsOf: payload)
        } catch {
            stateLock.lock(); waiters.removeValue(forKey: id); stateLock.unlock()
            throw ColabMCPError.server("Colab MCP pipe write failed: \(error.localizedDescription)")
        }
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
        do {
            try handle.write(contentsOf: payload)
        } catch {
            throw ColabMCPError.server("Colab MCP notify write failed: \(error.localizedDescription)")
        }
    }

    private func handleEOF() {
        stateLock.lock()
        let wasRunning = running
        running = false
        if wasRunning {
            _state = .error("Colab bridge process exited unexpectedly.")
        }
        let pending = Array(waiters.values)
        waiters.removeAll()
        stateLock.unlock()
        for sem in pending { sem.signal() }
    }

    private func ingestChunk(_ chunk: Data) {
        var lines: [String] = []
        stateLock.lock()
        stdoutBuffer.append(chunk)
        while let nl = stdoutBuffer.firstIndex(of: 0x0a) {
            let lineData = stdoutBuffer.subdata(in: stdoutBuffer.startIndex..<nl)
            stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...nl)
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line)
            }
        }
        stateLock.unlock()
        for line in lines {
            ingest(line)
        }
    }

    private func ingest(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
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

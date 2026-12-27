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

struct MCPResourceSpec: Sendable, Hashable {
    var uri: String
    var name: String
    var mimeType: String?
}

struct MCPPromptSpec: Sendable, Hashable {
    var name: String
    var description: String
}

struct MCPServerRuntimeStatus: Sendable {
    var connected: Bool
    var protocolVersion: String?
    var resourceCount: Int
    var promptCount: Int
    var lastError: String?
}

protocol MCPClientProtocol: AnyObject, Sendable {
    func isRunning() -> Bool
    func protocolVersion() -> String?
    func start() throws
    func stop()
    func tools() throws -> [MCPToolSpec]
    func resources() -> [MCPResourceSpec]
    func prompts() -> [MCPPromptSpec]
    func call(_ tool: String, args: [String: JSONValue]) throws -> String
}

/// Minimal newline-delimited JSON-RPC stdio client for local MCP servers.
/// BUG-0006 fixes: drains stderr asynchronously, buffers split stdout chunks across reads,
/// and escalates SIGTERM -> SIGKILL in stop().
final class MCPStdioClient: MCPClientProtocol, @unchecked Sendable {
    private let server: MCPServer
    private let lock = NSLock()
    private var process: Process?
    private var stdin: Pipe?
    private var responses: [Int: JSONValue] = [:]
    private var waiters: [Int: DispatchSemaphore] = [:]
    private var stdoutBuffer = Data()
    private var nextID = 1
    private var running = false
    private var negotiatedVersion: String?
    private let requestTimeout: TimeInterval

    init(_ server: MCPServer, requestTimeout: TimeInterval = 60) {
        self.server = server
        self.requestTimeout = requestTimeout
    }

    func isRunning() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return running && (process?.isRunning ?? false)
    }

    func protocolVersion() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return negotiatedVersion
    }

    /// Resolve bare executable names (e.g. legacy "python3" or "uvx") against trusted local dirs.
    static func resolveExecutablePath(_ command: String) -> String {
        if command.hasPrefix("/") { return command }
        let searchDirs = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", "/usr/bin", "/bin"]
        for dir in searchDirs {
            let candidate = "\(dir)/\(command)"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return command
    }

    func start() throws {
        lock.lock()
        if running && (process?.isRunning ?? false) { lock.unlock(); return }
        lock.unlock()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Self.resolveExecutablePath(server.command))
        p.arguments = server.args
        p.environment = [
            "PATH": "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin",
            "HOME": NSHomeDirectory(),
        ]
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

        let appVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"
        // Stage 1 (PK-MCP-001 / BUG-012): Try 2026-07-28 server/discover with full required _meta envelope
        if let discoverRes = try? request(method: "server/discover", params: [
            "_meta": protocol2026Meta(appVersion: appVer),
        ]) {
            lock.lock()
            negotiatedVersion = discoverRes.mcpObject?["protocolVersion"]?.mcpString ?? "2026-07-28"
            lock.unlock()
            return
        }
        // Stage 2: Spec-compliant initialize fallback (2025-11-25 -> 2025-06-18), with stateless 2026-07-28 handling
        do {
            let initResult = try request(method: "initialize", params: [
                "protocolVersion": .string("2025-11-25"),
                "capabilities": .object([:]),
                "clientInfo": .object(["name": .string("AIStudio"), "version": .string(appVer)]),
            ])
            lock.lock()
            negotiatedVersion = initResult.mcpObject?["protocolVersion"]?.mcpString ?? "2025-11-25"
            lock.unlock()
            try notify(method: "notifications/initialized")
        } catch let err {
            let msg = err.localizedDescription.lowercased()
            if msg.contains("2026-07-28") && msg.contains("initialize") {
                lock.lock()
                negotiatedVersion = "2026-07-28"
                lock.unlock()
                return
            }
            let fallbackResult = try request(method: "initialize", params: [
                "protocolVersion": .string("2025-06-18"),
                "capabilities": .object([:]),
                "clientInfo": .object(["name": .string("AIStudio"), "version": .string(appVer)]),
            ])
            lock.lock()
            negotiatedVersion = fallbackResult.mcpObject?["protocolVersion"]?.mcpString ?? "2025-06-18"
            lock.unlock()
            try notify(method: "notifications/initialized")
        }
    }

    func stop() {
        lock.lock()
        running = false
        negotiatedVersion = nil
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

    func resources() -> [MCPResourceSpec] {
        guard let result = try? request(method: "resources/list", params: [:]),
              let list = result.mcpObject?["resources"]?.mcpArray else { return [] }
        return list.compactMap { item in
            guard let o = item.mcpObject,
                  let uri = o["uri"]?.mcpString else { return nil }
            return MCPResourceSpec(uri: uri,
                                   name: o["name"]?.mcpString ?? uri,
                                   mimeType: o["mimeType"]?.mcpString)
        }
    }

    func prompts() -> [MCPPromptSpec] {
        guard let result = try? request(method: "prompts/list", params: [:]),
              let list = result.mcpObject?["prompts"]?.mcpArray else { return [] }
        return list.compactMap { item in
            guard let o = item.mcpObject,
                  let name = o["name"]?.mcpString else { return nil }
            return MCPPromptSpec(name: name,
                                 description: o["description"]?.mcpString ?? "")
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

    private func protocol2026Meta(appVersion: String? = nil) -> JSONValue {
        let ver = appVersion ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0")
        return .object([
            "io.modelcontextprotocol/protocolVersion": .string("2026-07-28"),
            "io.modelcontextprotocol/clientCapabilities": .object([:]),
            "io.modelcontextprotocol/clientInfo": .object(["name": .string("AIStudio"), "version": .string(ver)]),
        ])
    }

    private func request(method: String, params: [String: JSONValue]) throws -> JSONValue {
        lock.lock()
        let id = nextID; nextID += 1
        let sem = DispatchSemaphore(value: 0)
        waiters[id] = sem
        let handle = stdin?.fileHandleForWriting
        let currentProto = negotiatedVersion
        lock.unlock()
        guard let handle else { throw MCPBridgeError.notRunning }
        var effectiveParams = params
        if currentProto == "2026-07-28" && effectiveParams["_meta"] == nil {
            effectiveParams["_meta"] = protocol2026Meta()
        }
        let body: [String: JSONValue] = [
            "jsonrpc": .string("2.0"), "id": .number(Double(id)),
            "method": .string(method), "params": .object(effectiveParams),
        ]
        var payload = try JSONEncoder().encode(body)
        payload.append(0x0a)
        do {
            try handle.write(contentsOf: payload)
        } catch {
            lock.lock(); waiters.removeValue(forKey: id); lock.unlock()
            throw MCPBridgeError.server("MCP pipe write failed: \(error.localizedDescription)")
        }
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
        do {
            try handle.write(contentsOf: payload)
        } catch {
            throw MCPBridgeError.server("MCP notify write failed: \(error.localizedDescription)")
        }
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

/// Native Streamable HTTP JSON-RPC 2.0 MCP client (e.g. https://search.parallel.ai/mcp).
final class MCPStreamableHTTPClient: MCPClientProtocol, @unchecked Sendable {
    private let server: MCPServer
    private let lock = NSLock()
    private var running = false
    private var negotiatedVersion: String?
    private var sessionID: String?
    private var nextID = 1
    private let requestTimeout: TimeInterval

    init(_ server: MCPServer, requestTimeout: TimeInterval = 30) {
        self.server = server
        self.requestTimeout = requestTimeout
    }

    func isRunning() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    func protocolVersion() -> String? {
        lock.lock(); defer { lock.unlock() }
        return negotiatedVersion
    }

    func start() throws {
        guard let raw = server.endpointURL, MCPRegistry.isSafeEndpointURL(raw) else {
            throw MCPBridgeError.server("Invalid Streamable HTTP endpoint URL")
        }
        let initResult = try rpc(method: "initialize", params: [
            "protocolVersion": .string("2025-11-25"),
            "capabilities": .object([:]),
            "clientInfo": .object([
                "name": .string("AIStudio"),
                "version": .string(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"),
            ]),
        ])
        lock.lock()
        negotiatedVersion = initResult.mcpObject?["protocolVersion"]?.mcpString ?? "2025-11-25"
        running = true
        lock.unlock()
        _ = try? sendNotification(method: "notifications/initialized")
    }

    func stop() {
        lock.lock()
        running = false
        negotiatedVersion = nil
        sessionID = nil
        lock.unlock()
    }

    func tools() throws -> [MCPToolSpec] {
        let result = try rpc(method: "tools/list", params: [:])
        guard let list = result.mcpObject?["tools"]?.mcpArray else { return [] }
        return list.compactMap { item in
            guard let o = item.mcpObject,
                  let name = o["name"]?.mcpString else { return nil }
            return MCPToolSpec(
                serverID: server.id,
                serverName: server.name,
                toolName: name,
                description: o["description"]?.mcpString ?? "",
                inputSchema: o["inputSchema"]?.mcpObject ?? [:]
            )
        }
    }

    func resources() -> [MCPResourceSpec] { [] }
    func prompts() -> [MCPPromptSpec] { [] }

    func call(_ tool: String, args: [String: JSONValue]) throws -> String {
        let result = try rpc(method: "tools/call", params: [
            "name": .string(tool),
            "arguments": .object(args),
        ])
        if let content = result.mcpObject?["content"]?.mcpArray {
            let texts = content.compactMap { $0.mcpObject?["text"]?.mcpString }
            if !texts.isEmpty { return texts.joined(separator: "\n") }
        }
        return result.mcpObject?["structuredContent"]?.mcpString ?? "ok"
    }

    private func optionalBearerToken() -> String? {
        if let key = ProcessInfo.processInfo.environment["PARALLEL_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key
        }
        return nil
    }

    private func sendNotification(method: String) throws {
        guard let raw = server.endpointURL, let url = URL(string: raw) else { throw MCPBridgeError.notRunning }
        var req = URLRequest(url: url, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        lock.lock(); let sid = sessionID; lock.unlock()
        if let sid { req.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id") }
        if let tok = optionalBearerToken() { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONEncoder().encode(["jsonrpc": "2.0", "method": method])
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + min(requestTimeout, 10))
    }

    private func rpc(method: String, params: [String: JSONValue]) throws -> JSONValue {
        guard let raw = server.endpointURL, let url = URL(string: raw) else { throw MCPBridgeError.notRunning }
        lock.lock()
        let id = nextID; nextID += 1
        let sid = sessionID
        lock.unlock()

        var req = URLRequest(url: url, timeoutInterval: requestTimeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sid { req.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id") }
        if let tok = optionalBearerToken() { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        let body: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "id": .number(Double(id)),
            "method": .string(method),
            "params": .object(params),
        ]
        req.httpBody = try JSONEncoder().encode(body)

        final class HTTPResultBox: @unchecked Sendable {
            private let lock = NSLock()
            var data: Data?
            var http: HTTPURLResponse?
            var err: Error?
            func store(data: Data?, http: HTTPURLResponse?, err: Error?) {
                lock.withLock {
                    self.data = data
                    self.http = http
                    self.err = err
                }
            }
            func load() -> (Data?, HTTPURLResponse?, Error?) {
                lock.withLock { (data, http, err) }
            }
        }
        let sem = DispatchSemaphore(value: 0)
        let box = HTTPResultBox()
        let task = URLSession.shared.dataTask(with: req) { data, response, error in
            box.store(data: data, http: response as? HTTPURLResponse, err: error)
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + requestTimeout) == .timedOut {
            task.cancel()
            throw MCPBridgeError.timeout(method)
        }
        let (respData, respHTTP, respErr) = box.load()
        if let respErr { throw MCPBridgeError.server(respErr.localizedDescription) }
        guard let http = respHTTP, (200...299).contains(http.statusCode), let data = respData else {
            let code = respHTTP?.statusCode ?? 0
            throw MCPBridgeError.server("HTTP \(code) from remote MCP server")
        }
        if let newSID = http.value(forHTTPHeaderField: "Mcp-Session-Id"), !newSID.isEmpty {
            lock.lock(); sessionID = newSID; lock.unlock()
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let jsonPayload: String
        if (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().hasPrefix("text/event-stream") || text.hasPrefix("event:") || text.hasPrefix("data:") {
            let dataLines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("data:") }
                .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("{") }
            guard let last = dataLines.last else { throw MCPBridgeError.server("Empty SSE response from remote MCP server") }
            jsonPayload = last
        } else {
            jsonPayload = text
        }
        guard let payloadData = jsonPayload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
              let parsed = JSONValue.from(obj) else {
            throw MCPBridgeError.server("Malformed JSON-RPC response from remote MCP server")
        }
        if let err = parsed.mcpObject?["error"]?.mcpObject,
           let message = err["message"]?.mcpString {
            throw MCPBridgeError.server(message)
        }
        return parsed.mcpObject?["result"] ?? .null
    }
}

actor MCPToolBridge {
    static let shared = MCPToolBridge()

    typealias GatewayExecutor = @Sendable (
        _ toolName: String,
        _ arguments: [String: JSONValue],
        _ conversationID: String,
        _ modelID: String,
        _ approvalID: String?,
        _ approvalToken: String?
    ) async throws -> APIClient.ToolGatewayExecuteResponse

    private var clients: [String: any MCPClientProtocol] = [:]
    private var connectingIDs: Set<String> = []
    private var lastErrors: [String: String] = [:]
    private var resourcesByServer: [String: [MCPResourceSpec]] = [:]
    private var promptsByServer: [String: [MCPPromptSpec]] = [:]
    private(set) var auditLog: [MCPAuditEntry] = []
    private var gatewayExecutor: GatewayExecutor?

    /// Internal test seam so unit tests can verify exclusive ToolGateway routing
    /// without requiring a live loopback socket.
    func setGatewayExecutorForTesting(_ executor: GatewayExecutor?) {
        self.gatewayExecutor = executor
    }

    private static let sensitiveKeyFragments = ["key", "token", "secret", "password", "auth", "credential"]

    func lastError(for serverID: String) -> String? {
        lastErrors[serverID]
    }

    func isConnected(_ serverID: String) -> Bool {
        guard let client = clients[serverID] else { return false }
        if !client.isRunning() {
            client.stop()
            clients.removeValue(forKey: serverID)
            if lastErrors[serverID] == nil {
                lastErrors[serverID] = "Server process exited unexpectedly."
            }
            return false
        }
        return true
    }

    func statusSnapshot(for serverID: String) -> MCPServerRuntimeStatus {
        let connected = isConnected(serverID)
        return MCPServerRuntimeStatus(
            connected: connected,
            protocolVersion: connected ? clients[serverID]?.protocolVersion() : nil,
            resourceCount: resourcesByServer[serverID]?.count ?? 0,
            promptCount: promptsByServer[serverID]?.count ?? 0,
            lastError: lastErrors[serverID]
        )
    }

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
        // Evict any crashed or stopped clients before reconnecting.
        for (id, existing) in clients where !existing.isRunning() {
            existing.stop()
            clients.removeValue(forKey: id)
        }
        for server in MCPRegistry.shared.enabled() where clients[server.id] == nil {
            await connectServer(server)
        }
    }

    func connect(_ id: String) async {
        guard let server = MCPRegistry.shared.enabled().first(where: { $0.id == id }) else {
            lastErrors[id] = "Server must be enabled and approved before connecting."
            return
        }
        if isConnected(id) { return }
        // QA3-005: actor reentrancy lets a second connect/restart interleave
        // at awaits; guard so only one child process is spawned per server.
        if connectingIDs.contains(id) { return }
        connectingIDs.insert(id)
        await connectServer(server)
        connectingIDs.remove(id)
    }

    private func connectServer(_ server: MCPServer) async {
        let client: any MCPClientProtocol = server.transport == "streamable_http"
            ? MCPStreamableHTTPClient(server)
            : MCPStdioClient(server)
        do {
            try client.start()
            let discovered = try client.tools()
            let resources = client.resources()
            let prompts = client.prompts()
            clients[server.id] = client
            lastErrors.removeValue(forKey: server.id)
            resourcesByServer[server.id] = resources
            promptsByServer[server.id] = prompts
            MCPRegistry.shared.cacheTools(server.id, discovered)
        } catch {
            client.stop()
            clients.removeValue(forKey: server.id)
            resourcesByServer[server.id] = []
            promptsByServer[server.id] = []
            lastErrors[server.id] = error.localizedDescription
            MCPRegistry.shared.cacheTools(server.id, [])
        }
    }

    func resync(_ id: String) async {
        stop(id)
        await connect(id)
    }

    func restart(_ id: String) async {
        await resync(id)
    }

    func stop(_ id: String) {
        clients[id]?.stop()
        clients.removeValue(forKey: id)
        resourcesByServer.removeValue(forKey: id)
        promptsByServer.removeValue(forKey: id)
    }

    func stopAll() {
        for (_, client) in clients {
            client.stop()
        }
        clients.removeAll()
        resourcesByServer.removeAll()
        promptsByServer.removeAll()
    }

    /// PK-SEC-001 Remediation: Routes ALL UI MCP tool executions exclusively through the
    /// authoritative Python ToolGateway (`POST /api/v1/tools/execute`).
    /// Never calls `client.call(...)` directly and fails closed on any API/policy/approval error.
    func call(
        _ qualified: String,
        args: [String: JSONValue],
        conversationID: String = "",
        modelID: String = "",
        approvalID: String? = nil,
        approvalToken: String? = nil
    ) async throws -> String {
        guard let parsed = Self.parseQualifiedName(qualified) else {
            throw MCPBridgeError.badTool
        }
        let serverName = parsed.server
        let tool = parsed.tool
        let redacted = Self.redactArgs(args)
        let now = ISO8601DateFormatter().string(from: Date())

        let response: APIClient.ToolGatewayExecuteResponse
        do {
            if let executor = gatewayExecutor {
                response = try await executor(qualified, args, conversationID, modelID, approvalID, approvalToken)
            } else {
                response = try await APIClient.shared.executeToolViaGateway(
                    toolName: qualified,
                    arguments: args,
                    conversationID: conversationID,
                    modelID: modelID,
                    approvalID: approvalID,
                    approvalToken: approvalToken
                )
            }
        } catch {
            let msg = error.localizedDescription
            auditLog.append(MCPAuditEntry(
                timestamp: now, serverID: "gateway", serverName: serverName,
                toolName: tool, argsRedacted: redacted, approved: false,
                status: "gateway_unavailable", error: msg
            ))
            throw MCPBridgeError.gatewayUnavailable(msg)
        }

        if response.ok {
            auditLog.append(MCPAuditEntry(
                timestamp: now, serverID: "gateway", serverName: serverName,
                toolName: tool, argsRedacted: redacted, approved: true,
                status: "ok", error: nil
            ))
            return response.resultText ?? "ok"
        }

        let code = response.code ?? ""
        let errText = response.error ?? "Tool execution denied by Studio ToolGateway (HTTP \(response.httpStatus))."
        auditLog.append(MCPAuditEntry(
            timestamp: now, serverID: "gateway", serverName: serverName,
            toolName: tool, argsRedacted: redacted, approved: false,
            status: code.isEmpty ? "gateway_denied" : code.lowercased(), error: errText
        ))

        if response.httpStatus == 202 || code == "APPROVAL_REQUIRED" {
            throw MCPBridgeError.approvalRequired(approvalID: response.approvalID ?? "", message: errText)
        }
        if response.httpStatus == 429 || code == "RATE_LIMIT_EXCEEDED" {
            throw MCPBridgeError.rateLimited(errText)
        }
        throw MCPBridgeError.gatewayDenied(errText)
    }
}

enum MCPBridgeError: LocalizedError {
    case notRunning, badTool
    case unapproved(String)
    case timeout(String)
    case server(String)
    case approvalRequired(approvalID: String, message: String)
    case rateLimited(String)
    case gatewayDenied(String)
    case gatewayUnavailable(String)
    var errorDescription: String? {
        switch self {
        case .notRunning: return "MCP server is not running."
        case .badTool: return "Invalid MCP tool name."
        case .unapproved(let s): return "MCP server '\(s)' is not approved for tool execution."
        case .timeout(let m): return "MCP call timed out: \(m)"
        case .server(let m): return "MCP server error: \(m)"
        case .approvalRequired(_, let m): return "Approval required: \(m)"
        case .rateLimited(let m): return "Rate limited: \(m)"
        case .gatewayDenied(let m): return "Blocked by Studio ToolGateway: \(m)"
        case .gatewayUnavailable(let m): return "Studio ToolGateway unavailable (fail-closed): \(m)"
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

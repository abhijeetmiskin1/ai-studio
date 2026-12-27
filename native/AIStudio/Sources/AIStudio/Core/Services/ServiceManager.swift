import Foundation

private final class PipeDrainBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }
    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

/// Supervises the existing V4 services. Uses the fixed `ai-studio` executable
/// with structured arguments — never a shell, never interpolated user input.
actor ServiceManager {
    static let shared = ServiceManager()

    private var cli: URL { StudioPaths.cliURL }
    private let apiHealth = StudioPortConfig.shared.apiHealthURL
    private let calcHealth = StudioPortConfig.loopbackURL(port: StudioPortConfig.shared.calcPort, path: "/healthz")
    private let computeHealth = StudioPortConfig.loopbackURL(port: StudioPortConfig.shared.computePort, path: "/healthz")
    private let gatewayHealth = StudioPortConfig.shared.gatewayHealthURL
    private let musicHealth = StudioPortConfig.shared.musicHealthURL

    struct RunResult: Sendable { var code: Int32; var output: String }

    private func defaultEnvironment() -> [String: String] {
        let home = NSHomeDirectory()
        var env = ProcessInfo.processInfo.environment
        let extraPaths = [
            "/opt/homebrew/bin",
            "\(home)/.lmstudio/bin",
            "\(home)/.local/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var merged: [String] = []
        var seen = Set<String>()
        for entry in extraPaths + existing where !entry.isEmpty {
            if seen.insert(entry).inserted {
                merged.append(entry)
            }
        }
        env["PATH"] = merged.joined(separator: ":")
        env["HOME"] = home
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        env["AI_STUDIO_ROOT"] = StudioPaths.dataRoot.path
        env["AI_STUDIO_SCRIPTS_DIR"] = StudioPaths.scriptsRoot.path
        return env
    }

    private func runExecutable(_ executable: URL, arguments: [String]) async -> RunResult {
        let env = defaultEnvironment()
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = env
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            let buffer = PipeDrainBox()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(chunk)
                }
            }
            process.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                let tail = pipe.fileHandleForReading.readDataToEndOfFile()
                if !tail.isEmpty { buffer.append(tail) }
                let text = String(data: buffer.snapshot(), encoding: .utf8) ?? ""
                continuation.resume(returning: RunResult(code: proc.terminationStatus, output: text))
            }
            do { try process.run() } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: RunResult(code: -1, output: error.localizedDescription))
            }
        }
    }

    func run(_ arguments: [String]) async -> RunResult {
        await runExecutable(cli, arguments: arguments)
    }

    /// Runs AI Studio's built-in Native Optimization Engine (`scripts/studio_engine.py`).
    func runEngineCLI(_ arguments: [String]) async -> RunResult {
        await run(["engine"] + arguments)
    }

    /// Pure matching helper returning the exact model ID from `available`, or `nil` if no match exists.
    nonisolated static func matchedOptimizedModelID(_ requested: String, available: [String]) -> String? {
        let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !available.isEmpty else { return nil }
        if available.contains(trimmed) { return trimmed }
        let lowerReq = trimmed.lowercased()
        if let exactCI = available.first(where: { $0.lowercased() == lowerReq }) {
            return exactCI
        }
        func normalize(_ s: String) -> String {
            let stripped = s.lowercased().hasPrefix("local:") ? String(s.dropFirst(6)) : s
            let tail = stripped.split(separator: "/").last.map(String.init) ?? stripped
            let base = tail.split(separator: ":").first.map(String.init) ?? tail
            let clean = base.split(separator: "@").first.map(String.init) ?? base
            return clean.lowercased().replacingOccurrences(of: "_", with: "-")
        }
        let normReq = normalize(trimmed)
        guard !normReq.isEmpty else { return nil }
        if let normHit = available.first(where: { normalize($0) == normReq }) {
            return normHit
        }
        if let subHit = available.first(where: {
            let n = normalize($0)
            return !n.isEmpty && (n.contains(normReq) || normReq.contains(n))
        }) {
            return subHit
        }
        return nil
    }

    /// Resolves a studio model ID against available IDs, falling back to the trimmed request.
    nonisolated static func matchOptimizedModelID(_ requested: String, available: [String]) -> String {
        let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        return matchedOptimizedModelID(trimmed, available: available) ?? trimmed
    }

    func healthy(_ url: URL, timeout: TimeInterval = 2) async -> Bool {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    func apiUp() async -> Bool {
        var req = URLRequest(url: apiHealth)
        req.timeoutInterval = 2.5
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["worker"] as? Bool) ?? false
    }

    func lmStudioUp() async -> Bool {
        for path in ["/v1/models", "/api/v0/models"] {
            let url = StudioPortConfig.loopbackURL(port: 1234, path: path)
            if await healthy(url, timeout: 2.5) {
                return true
            }
        }
        return false
    }

    func calcUp() async -> Bool { await healthy(calcHealth, timeout: 1.5) }
    func computeUp() async -> Bool { await healthy(computeHealth, timeout: 1.5) }
    func gatewayUp() async -> Bool { await healthy(gatewayHealth, timeout: 1.5) }

    func musicUp() async -> Bool {
        var req = URLRequest(url: musicHealth)
        req.timeoutInterval = 1.5
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("\"status\":\"ok\"")
    }

    /// Idempotent: reuses a healthy backend, otherwise starts Studio-owned services
    /// and ensures the LM Studio HTTP server on :1234 and both worker lanes are running.
    @discardableResult
    func ensureBackend() async -> Bool {
        if await apiUp() {
            if !(await lmStudioUp()) {
                _ = await run(["start"])
            } else {
                _ = await run(["worker", "start"])
            }
            return true
        }
        _ = await run(["start"])
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if await apiUp() { return true }
        }
        return false
    }

    @discardableResult
    func startCalc() async -> Bool {
        if await calcUp() { return true }
        _ = await run(["calc-service", "start"])
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if await calcUp() { return true }
        }
        return false
    }

    func stopCalc() async { _ = await run(["calc-service", "stop"]) }

    @discardableResult
    func startCompute() async -> Bool {
        if await computeUp() { return true }
        _ = await run(["compute", "start"])
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if await computeUp() { return true }
        }
        return false
    }

    func stopCompute() async { _ = await run(["compute", "stop"]) }

    func startGateway() async -> Bool {
        if await gatewayUp() { return true }
        _ = await run(["gateway", "start"])
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if await gatewayUp() { return true }
        }
        return false
    }

    func stopGateway() async { _ = await run(["gateway", "stop"]) }

    func startMusic() async -> Bool {
        if await musicUp() { return true }
        _ = await run(["music", "start"])
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if await musicUp() { return true }
        }
        return false
    }

    func stopMusic() async { _ = await run(["music", "stop"]) }

    struct OptimizedBenchmarkResult: Sendable {
        let model: String
        let ttftMs: Int
        let totalMs: Int
        let completionTokens: Int
        let tokensPerSecond: Double
        let error: String?
    }

    nonisolated static let supportedAgentHarnesses: [(id: String, name: String, subtitle: String)] = [
        ("claude-code", "Claude Code", "Anthropic Messages API"),
        ("codex", "Codex CLI", "OpenAI Responses / Chat"),
        ("opencode", "OpenCode", "Local Coding Agent"),
        ("cline", "Cline", "VS Code / Cursor Agent"),
        ("pi", "Pi Agent", "Terminal Coding Harness"),
        ("hermes", "Hermes", "Autonomous Local Agent"),
        ("openclaw", "OpenClaw", "Multi-Tool Agent"),
        ("oh-my-pi", "Oh My Pi", "Extended Pi Harness"),
    ]

    nonisolated static func isValidOptimizedModelID(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.hasPrefix("-"), s.count <= 160 else { return false }
        return s.range(of: #"^[A-Za-z0-9._/:@-]{1,160}$"#, options: .regularExpression) != nil
    }

    /// Runs a real loopback streaming benchmark against the Managed AI Studio Gateway
    /// on 127.0.0.1:<gatewayPort> (with Low-RAM + 2x Context native engine) to measure TTFT and decode tokens/sec.
    func benchmarkOptimizedModel(_ modelID: String) async -> OptimizedBenchmarkResult {
        let target = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = StudioPortConfig.shared.gatewayOpenAIURL.appendingPathComponent("chat/completions")
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = TokenStore.token() {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "model": target,
            "messages": [
                ["role": "user", "content": "Count from 1 to 24 separated by spaces. Output only the numbers."]
            ],
            "max_tokens": 72,
            "temperature": 0.0,
            "stream": true,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let started = Date()
        var firstTokenAt: Date?
        var chunksWithContent = 0
        var accumulatedText = ""
        var reportedCompletionTokens: Int?

        do {
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                return OptimizedBenchmarkResult(
                    model: target, ttftMs: 0, totalMs: Int(Date().timeIntervalSince(started) * 1000),
                    completionTokens: 0, tokensPerSecond: 0,
                    error: "Gateway returned HTTP \(http.statusCode)"
                )
            }
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let usage = obj["usage"] as? [String: Any],
                   let comp = usage["completion_tokens"] as? Int, comp > 0 {
                    reportedCompletionTokens = comp
                }
                if let choices = obj["choices"] as? [[String: Any]],
                   let delta = choices.first?["delta"] as? [String: Any] {
                    let piece = (delta["content"] as? String) ?? (delta["reasoning_content"] as? String) ?? ""
                    if !piece.isEmpty {
                        if firstTokenAt == nil { firstTokenAt = Date() }
                        chunksWithContent += 1
                        accumulatedText += piece
                    }
                }
            }
            let totalSec = max(0.001, Date().timeIntervalSince(started))
            let ttftSec = max(0.001, (firstTokenAt ?? Date()).timeIntervalSince(started))
            let decodeSec = max(0.001, totalSec - (firstTokenAt != nil ? ttftSec : 0))
            let approxTokens = max(chunksWithContent, max(1, accumulatedText.count / 4))
            let tokens = reportedCompletionTokens ?? approxTokens
            let tps = Double(tokens) / decodeSec
            return OptimizedBenchmarkResult(
                model: target,
                ttftMs: Int(ttftSec * 1000),
                totalMs: Int(totalSec * 1000),
                completionTokens: tokens,
                tokensPerSecond: (tps * 10).rounded() / 10,
                error: nil
            )
        } catch {
            return OptimizedBenchmarkResult(
                model: target, ttftMs: 0, totalMs: Int(Date().timeIntervalSince(started) * 1000),
                completionTokens: 0, tokensPerSecond: 0,
                error: error.localizedDescription
            )
        }
    }

    func readEngineLog(maxBytes: Int = 32768) -> String {
        let home = NSHomeDirectory()
        let paths = [
            StudioPaths.logsRoot.appendingPathComponent("gateway.log").path,
            StudioPaths.logsRoot.appendingPathComponent("api.log").path,
            "\(home)/AppData/Ai studio/candidate/logs/gateway.log",
            "\(home)/AppData/Ai studio/logs/gateway.log",
        ]
        for path in paths {
            guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { continue }
            let slice = data.count > maxBytes ? data.suffix(maxBytes) : data
            return String(data: slice, encoding: .utf8) ?? ""
        }
        return ""
    }

    /// Stops Studio-owned services only; LM Studio is left running.
    func stopStudioOwned() async { _ = await run(["stop"]) }
}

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
    private let calcHealth = URL(string: "http://127.0.0.1:\(StudioPortConfig.shared.calcPort)/healthz")!
    private let gatewayHealth = StudioPortConfig.shared.gatewayHealthURL
    private let musicHealth = StudioPortConfig.shared.musicHealthURL
    private let magnitudeHealth = StudioPortConfig.shared.magnitudeHealthURL
    private let magnitudeBase = StudioPortConfig.shared.magnitudeBaseURL

    struct RunResult: Sendable { var code: Int32; var output: String }

    private func defaultEnvironment() -> [String: String] {
        let home = NSHomeDirectory()
        var env = ProcessInfo.processInfo.environment
        let extraPaths = [
            "/opt/homebrew/bin",
            "\(home)/.magnitude/bin",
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

    func magnitudeBinaryURL() -> URL? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/.magnitude/bin/magnitude",
            "\(home)/.local/bin/magnitude",
            "/Applications/Magnitude.app/Contents/Resources/magnitude",
            "/Applications/Magnitude.app/Contents/MacOS/magnitude",
            "/opt/homebrew/bin/magnitude",
            "/usr/local/bin/magnitude",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// Pure matching helper returning the exact ID reported by the Optimization
    /// Engine (`GET /inference/v1/models`), or `nil` if no match exists.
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

    /// Resolves a studio model ID (e.g. `qwen3.8-9b-distill`) against IDs reported
    /// by the Optimization Engine, falling back to the trimmed request when unlisted.
    nonisolated static func matchOptimizedModelID(_ requested: String, available: [String]) -> String {
        let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        return matchedOptimizedModelID(trimmed, available: available) ?? trimmed
    }

    /// Parses model IDs from `magnitude models list [--all]` table/text output.
    nonisolated static func parseCLIModelList(_ output: String) -> [String] {
        var ids: [String] = []
        var seen = Set<String>()
        let headerWords: Set<String> = ["model", "id", "name", "models", "size", "quant", "status", "source", "local", "available", "no", "none", "---"]
        let bulletPrefix = CharacterSet(charactersIn: "*•>✓ ")
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("─") || trimmed.hasPrefix("=") || trimmed.hasPrefix("--") { continue }
            let line = trimmed.trimmingCharacters(in: bulletPrefix)
            let parts = line.split(whereSeparator: { $0.isWhitespace || $0 == "|" }).map(String.init)
            guard let first = parts.first, !first.isEmpty else { continue }
            let cleaned = first.trimmingCharacters(in: CharacterSet(charactersIn: "*•[](),"))
            let low = cleaned.lowercased()
            if cleaned.count < 3 || headerWords.contains(low) { continue }
            if cleaned.contains("/") || cleaned.contains("-") || cleaned.contains(".") || cleaned.contains(":") {
                if seen.insert(cleaned).inserted {
                    ids.append(cleaned)
                }
            }
        }
        return ids
    }

    private var cachedLoadedModels: [String] = []
    private var cachedLoadedModelsAt: Date = .distantPast

    func invalidateMagnitudeLoadedCache() {
        cachedLoadedModelsAt = .distantPast
    }

    /// Parses ONLY actually loaded / resident model IDs from JSON produced by
    /// `magnitude status --json`, `magnitude models list --json`, or an enriched
    /// `/inference/v1/models` payload. Returns `nil` when the JSON has no
    /// residency/status information at all (e.g. plain OpenAI `/v1/models` list).
    nonisolated static func parseLoadedModelsFromJSON(_ data: Data) -> [String]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let activeStates: Set<String> = ["loaded", "active", "running", "ready", "serving"]
        var foundResidencySignal = false
        var loaded: [String] = []
        var seen = Set<String>()

        func addID(_ raw: String?) {
            let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, s.lowercased() != "none", s.lowercased() != "null" else { return }
            if seen.insert(s).inserted { loaded.append(s) }
        }

        func extractID(from value: Any?) -> String? {
            if let s = value as? String { return s }
            if let dict = value as? [String: Any] {
                for key in ["id", "modelId", "model_id", "model", "name"] {
                    if let s = dict[key] as? String, !s.isEmpty { return s }
                }
            }
            return nil
        }

        func inspectModelObject(_ dict: [String: Any]) {
            var hasState = false
            var isLoaded = false
            for boolKey in ["loaded", "isLoaded", "is_loaded", "active", "isActive", "is_active"] {
                if let flag = dict[boolKey] as? Bool {
                    hasState = true
                    if flag { isLoaded = true }
                }
            }
            for strKey in ["state", "status", "runtimeStatus", "runtime_status", "runtimeState", "runtime_state", "residency", "residencyState", "residency_state"] {
                if let raw = dict[strKey] as? String {
                    hasState = true
                    let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if activeStates.contains(low) { isLoaded = true }
                } else if let nested = dict[strKey] as? [String: Any] {
                    for nk in ["state", "status", "phase"] {
                        if let raw = nested[nk] as? String {
                            hasState = true
                            if activeStates.contains(raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                                isLoaded = true
                            }
                        }
                    }
                    if let flag = nested["loaded"] as? Bool {
                        hasState = true
                        if flag { isLoaded = true }
                    }
                }
            }
            if hasState {
                foundResidencySignal = true
                if isLoaded {
                    addID(extractID(from: dict))
                }
            }
        }

        func inspectDict(_ dict: [String: Any]) {
            for singleKey in ["activeModel", "active_model", "loadedModel", "loaded_model", "currentModel", "current_model"] {
                if dict.keys.contains(singleKey) {
                    foundResidencySignal = true
                    if let val = dict[singleKey], !(val is NSNull) {
                        addID(extractID(from: val))
                    }
                }
            }
            for listKey in ["loadedModels", "loaded_models", "activeModels", "active_models"] {
                if let arr = dict[listKey] as? [Any] {
                    foundResidencySignal = true
                    for item in arr { addID(extractID(from: item)) }
                }
            }
            for containerKey in ["models", "data", "items"] {
                if let arr = dict[containerKey] as? [[String: Any]] {
                    for item in arr { inspectModelObject(item) }
                }
            }
            for nestedKey in ["residency", "runtime", "inference", "service", "engine"] {
                if let sub = dict[nestedKey] as? [String: Any] {
                    inspectDict(sub)
                }
            }
        }

        if let dict = root as? [String: Any] {
            inspectDict(dict)
        } else if let arr = root as? [[String: Any]] {
            if arr.isEmpty { return [] }
            for item in arr { inspectModelObject(item) }
        }
        return foundResidencySignal ? loaded : nil
    }

    /// Matches a Magnitude status display label (e.g. `LFM3 1.7B (Q4_K_M) — Ready`)
    /// to its canonical ID from `available` (e.g. `local:lfm3-1.7b-q4_k_m:e75705dc4878`).
    nonisolated static func matchDisplayLabelToAvailable(_ label: String, available: [String]) -> String? {
        var clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" — ", " – ", " - ", " · "] {
            if let r = clean.range(of: sep) {
                clean = String(clean[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let low = clean.lowercased()
        if clean.isEmpty || low == "none" || low == "no" || low == "idle" || low == "-" || low == "n/a" {
            return nil
        }
        let firstTok = clean.split(whereSeparator: { $0.isWhitespace }).first
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "()[],\"'")) } ?? ""
        if !firstTok.isEmpty, Self.isValidOptimizedModelID(firstTok),
           (firstTok.contains("/") || firstTok.contains(":") || firstTok == clean),
           (available.isEmpty || available.contains(firstTok)) {
            return firstTok
        }
        if !available.isEmpty {
            let tokenSet = clean.lowercased()
                .components(separatedBy: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.").inverted)
                .filter { $0.count >= 2 }
            if !tokenSet.isEmpty {
                var bestID: String? = nil
                var bestScore = 0
                for cid in available {
                    let clow = cid.lowercased()
                    if tokenSet.allSatisfy({ clow.contains($0) }) {
                        let score = tokenSet.reduce(0) { $0 + $1.count }
                        if score > bestScore {
                            bestScore = score
                            bestID = cid
                        }
                    }
                }
                if let bestID { return bestID }
            }
        }
        let slug = clean.replacingOccurrences(of: #"[^A-Za-z0-9._/:@-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return Self.isValidOptimizedModelID(slug) ? slug : nil
    }

    /// Parses plain-text `magnitude status` output for the currently loaded model ID,
    /// handling both single-line (`Current model: <id>`) and two-line Magnitude CLI sections
    /// (`Current model\n  LFM3 1.7B (Q4_K_M) — Ready`).
    nonisolated static func parseLoadedModelsFromStatusText(_ output: String, available: [String] = []) -> [String] {
        let plain = output.replacingOccurrences(of: "\u{001B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        let lowerAll = plain.lowercased()
        if lowerAll.contains("no active model")
            || lowerAll.contains("no model loaded")
            || lowerAll.contains("active model: none")
            || lowerAll.contains("loaded model: none") {
            return []
        }
        var found: [String] = []
        var seen = Set<String>()
        let lines = plain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for line in lines {
            if line.isEmpty { continue }
            let low = line.lowercased()
            for prefix in ["active model:", "loaded model:", "current model:", "model:"] {
                if let range = low.range(of: prefix) {
                    let rest = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if let matched = Self.matchDisplayLabelToAvailable(rest, available: available),
                       seen.insert(matched).inserted {
                        found.append(matched)
                    }
                }
            }
        }
        for i in lines.indices {
            let low = lines[i].lowercased()
            if low == "current model" || low == "active model" || low == "loaded model" {
                for j in (i + 1)..<lines.count {
                    let nxt = lines[j]
                    if nxt.isEmpty { continue }
                    if let matched = Self.matchDisplayLabelToAvailable(nxt, available: available),
                       seen.insert(matched).inserted {
                        found.append(matched)
                    }
                    break
                }
            }
        }
        return found
    }

    /// Parses plain-text `magnitude models list` output and returns ONLY rows
    /// explicitly marked loaded / active / running (never merely downloaded/available).
    nonisolated static func parseLoadedModelsFromListText(_ output: String) -> [String] {
        var loaded: [String] = []
        var seen = Set<String>()
        let activePattern = #"\b(loaded|active|running|serving)\b"#
        let inactivePattern = #"\b(not\s+loaded|unloaded|stopped|downloaded|available|idle)\b"#
        let bulletPrefix = CharacterSet(charactersIn: "*•>✓ ")
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("─") || trimmed.hasPrefix("=") || trimmed.hasPrefix("--") { continue }
            let low = trimmed.lowercased()
            guard low.range(of: activePattern, options: .regularExpression) != nil,
                  low.range(of: inactivePattern, options: .regularExpression) == nil else { continue }
            let line = trimmed.trimmingCharacters(in: bulletPrefix)
            let parts = line.split(whereSeparator: { $0.isWhitespace || $0 == "|" }).map(String.init)
            guard let first = parts.first else { continue }
            let cleaned = first.trimmingCharacters(in: CharacterSet(charactersIn: "*•[](),"))
            if cleaned.count >= 3, Self.isValidOptimizedModelID(cleaned),
               (cleaned.contains("/") || cleaned.contains("-") || cleaned.contains(".") || cleaned.contains(":")),
               seen.insert(cleaned).inserted {
                loaded.append(cleaned)
            }
        }
        return loaded
    }

    func resolveOptimizedModelID(_ requested: String) async -> String {
        let running = await magnitudeModels()
        if let hit = Self.matchedOptimizedModelID(requested, available: running) {
            return hit
        }
        let available = await magnitudeAvailableModels()
        if let hit = Self.matchedOptimizedModelID(requested, available: available) {
            return hit
        }
        let cliList = await runMagnitudeCLI(["models", "list", "--all"])
        let discovered = cliList.code == 0 ? Self.parseCLIModelList(cliList.output) : []
        return Self.matchOptimizedModelID(requested, available: running + available + discovered)
    }

    func magnitudeInstalled() -> Bool {
        magnitudeBinaryURL() != nil
    }

    func runMagnitudeCLI(_ arguments: [String]) async -> RunResult {
        guard let bin = magnitudeBinaryURL() else {
            return RunResult(
                code: 127,
                output: "Optimization runtime CLI not installed. Open Model Optimization and click Install Optimization Runtime."
            )
        }
        return await runExecutable(bin, arguments: arguments)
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
            var comps = URLComponents()
            comps.scheme = "http"
            comps.host = "127.0.0.1"
            comps.port = 1234
            comps.path = path
            if let url = comps.url, await healthy(url, timeout: 2.5) {
                return true
            }
        }
        return false
    }
    func calcUp() async -> Bool { await healthy(calcHealth, timeout: 1.5) }
    func gatewayUp() async -> Bool { await healthy(gatewayHealth, timeout: 1.5) }
    func musicUp() async -> Bool {
        var req = URLRequest(url: musicHealth)
        req.timeoutInterval = 1.5
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("\"status\":\"ok\"")
    }

    func magnitudeUp() async -> Bool {
        let req = magnitudeRequest(url: magnitudeHealth, timeout: 1.5)
        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let code = (resp as? HTTPURLResponse)?.statusCode,
           (200...399).contains(code) {
            return true
        }
        let baseReq = magnitudeRequest(url: magnitudeBase, timeout: 1.5)
        if let (_, resp) = try? await URLSession.shared.data(for: baseReq),
           let code = (resp as? HTTPURLResponse)?.statusCode,
           (200...399).contains(code) {
            return true
        }
        return false
    }

    /// Reads the local Magnitude API key from `~/.magnitude/config.json` when present
    /// so loopback requests succeed even when `requireApiKey: true` is enabled.
    func magnitudeAPIKey() -> String? {
        let configPath = NSHomeDirectory() + "/.magnitude/config.json"
        guard let data = FileManager.default.contents(atPath: configPath),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        func extractKey(_ dict: [String: Any]) -> String? {
            for k in ["apiKey", "api_key", "token", "key"] {
                if let v = dict[k] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return v.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return nil
        }
        if let direct = extractKey(root) { return direct }
        for sub in ["network", "auth", "server", "security"] {
            if let nested = root[sub] as? [String: Any], let k = extractKey(nested) {
                return k
            }
        }
        return nil
    }

    private func magnitudeRequest(url: URL, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        if let key = magnitudeAPIKey() {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    /// Returns ALL models available on disk / discovered by the Optimization
    /// Engine (`GET /inference/v1/models`), falling back to the Magnitude CLI when
    /// HTTP requires authentication or returns an empty list.
    func magnitudeAvailableModels() async -> [String] {
        let req = magnitudeRequest(url: magnitudeHealth, timeout: 1.8)
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let code = (resp as? HTTPURLResponse)?.statusCode,
           code == 200,
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = obj["data"] as? [[String: Any]] {
            let ids = list.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
            if !ids.isEmpty { return ids }
        }
        if magnitudeInstalled() {
            let cli = await runMagnitudeCLI(["models", "list", "--all"])
            if cli.code == 0 {
                return Self.parseCLIModelList(cli.output)
            }
        }
        return []
    }

    /// Returns ONLY models currently loaded / resident in memory on the Optimization
    /// Engine (typically 0 or 1), never confusing on-disk available models with loaded ones.
    func magnitudeModels(force: Bool = false) async -> [String] {
        let ttl: TimeInterval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30.0 : 15.0
        if !force, Date().timeIntervalSince(cachedLoadedModelsAt) < ttl {
            return cachedLoadedModels
        }
        var result: [String] = []
        var availableFromHTTP: [String] = []
        let req = magnitudeRequest(url: magnitudeHealth, timeout: 1.5)
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let code = (resp as? HTTPURLResponse)?.statusCode, code == 200 {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["data"] as? [[String: Any]] {
                availableFromHTTP = list.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
            }
            if let parsed = Self.parseLoadedModelsFromJSON(data) {
                result = parsed
            }
        }
        if result.isEmpty && magnitudeInstalled() {
            let statusText = await runMagnitudeCLI(["status"])
            let plainStatusLower = statusText.output
                .replacingOccurrences(of: "\u{001B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
                .lowercased()
            let explicitlyNone = statusText.code == 0 && (
                (plainStatusLower.contains("current model") && plainStatusLower.contains("none"))
                || plainStatusLower.contains("no active model")
                || plainStatusLower.contains("no model loaded")
            )
            if statusText.code == 0 {
                result = Self.parseLoadedModelsFromStatusText(statusText.output, available: availableFromHTTP)
            }
            if result.isEmpty && !explicitlyNone {
                let hwText = await runMagnitudeCLI(["hardware"])
                if hwText.code == 0 {
                    result = Self.parseLoadedModelsFromStatusText(hwText.output, available: availableFromHTTP)
                }
            }
            if result.isEmpty && !explicitlyNone {
                let listText = await runMagnitudeCLI(["models", "list"])
                if listText.code == 0 {
                    result = Self.parseLoadedModelsFromListText(listText.output)
                }
            }
        }
        cachedLoadedModels = result
        cachedLoadedModelsAt = Date()
        return result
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

    func installMagnitude() async -> RunResult {
        await run(["magnitude", "install"])
    }

    func startMagnitude() async -> RunResult {
        if await magnitudeUp() {
            return RunResult(code: 0, output: "Magnitude already running on \(magnitudeBase.absoluteString)")
        }
        let res = await run(["magnitude", "start"])
        for _ in 0..<16 {
            if await magnitudeUp() { return RunResult(code: 0, output: res.output) }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return res
    }

    func stopMagnitude() async -> RunResult {
        await run(["magnitude", "stop"])
    }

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

    /// Runs a real loopback streaming benchmark against the active Model Optimization
    /// engine on 127.0.0.1:<magnitudePort> to measure TTFT and decode tokens/sec.
    func benchmarkOptimizedModel(_ modelID: String) async -> OptimizedBenchmarkResult {
        let target = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = StudioPortConfig.shared.magnitudeOpenAIURL.appendingPathComponent("chat/completions")
        var req = magnitudeRequest(url: url, timeout: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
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
                    error: "Engine returned HTTP \(http.statusCode)"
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

    func readMagnitudeLog(maxBytes: Int = 32768) -> String {
        let home = NSHomeDirectory()
        let paths = [
            StudioPaths.logsRoot.appendingPathComponent("magnitude.log").path,
            "\(home)/AppData/Ai studio/candidate/logs/magnitude.log",
            "\(home)/AppData/Ai studio/logs/magnitude.log",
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

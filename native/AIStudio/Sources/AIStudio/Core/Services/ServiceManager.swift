import Foundation

/// Supervises the existing V4 services. Uses the fixed `ai-studio` executable
/// with structured arguments — never a shell, never interpolated user input.
actor ServiceManager {
    static let shared = ServiceManager()

    private let cli = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/scripts/ai-studio-candidate")
    private let apiHealth = URL(string: "http://127.0.0.1:17802/healthz")!
    private let gatewayHealth = URL(string: "http://127.0.0.1:17817/healthz")!
    private let musicHealth = URL(string: "http://127.0.0.1:8001/health")!

    struct RunResult: Sendable { var code: Int32; var output: String }

    func run(_ arguments: [String]) async -> RunResult {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = cli
            process.arguments = arguments
            process.environment = [
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin",
                "HOME": NSHomeDirectory(),
            ]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { proc in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let text = String(data: data, encoding: .utf8) ?? ""
                continuation.resume(returning: RunResult(code: proc.terminationStatus, output: text))
            }
            do { try process.run() } catch {
                continuation.resume(returning: RunResult(code: -1, output: error.localizedDescription))
            }
        }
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
        guard let (data, resp) = try? await URLSession.shared.data(from: apiHealth),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["worker"] as? Bool) ?? false
    }
    func gatewayUp() async -> Bool { await healthy(gatewayHealth) }
    func musicUp() async -> Bool {
        guard let (data, resp) = try? await URLSession.shared.data(from: musicHealth),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("\"status\":\"ok\"")
    }

    /// Idempotent: reuses a healthy backend, otherwise starts Studio-owned services.
    @discardableResult
    func ensureBackend() async -> Bool {
        if await apiUp() { return true }
        _ = await run(["start"])
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if await apiUp() { return true }
        }
        return false
    }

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

    /// Stops Studio-owned services only; LM Studio is left running.
    func stopStudioOwned() async { _ = await run(["stop"]) }
}

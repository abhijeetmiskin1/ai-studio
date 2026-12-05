import Foundation
import CryptoKit

struct ColabJob: Codable, Identifiable, Hashable {
    let jobID: String
    let challenge: String
    let accelerator: String
    let timeout: Int
    let session: String
    let response: String
    let lastStatus: String?
    var id: String { jobID }
    enum CodingKeys: String, CodingKey {
        case jobID = "job_id"
        case challenge, accelerator, timeout, session, response
        case lastStatus = "last_status"
    }
}
struct ColabAuthEnvelope: Decodable { let ok: Bool; let authenticated: Bool?; let error: String? }
struct ColabUsageEnvelope: Decodable { let ok: Bool; let usage: String?; let error: String? }
struct ColabSessionsEnvelope: Decodable { let ok: Bool; let sessions: [String]?; let error: String? }

/// Typed Google Colab provider adapter over the official `colab` CLI.
/// Only free CPU and T4 shapes are admitted. Paid compute, premium
/// accelerators, Drive mounts and arbitrary shell execution are refused.
actor ColabClient {
    static let shared = ColabClient()
    private let cli = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/environments/colab/bin/colab")
    private let root = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/colab")
    private let config = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".config/colab-cli/sessions.json")
    private let accelerators = ["cpu", "T4"]
    private let marker = "__AISTUDIO_COLAB_RESULT__"

    private func run(_ args: [String], timeout: TimeInterval = 120) throws -> String {
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            throw ColabClientError.cliMissing
        }
        let p = Process()
        p.executableURL = cli
        p.arguments = args
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        p.standardInput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        if p.terminationStatus != 0 { throw ColabClientError.cli(text.prefix(400).description) }
        return text
    }

    func authenticated() -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: config.path),
              let size = attrs[.size] as? NSNumber, size.intValue > 0 else { return false }
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        return perms & 0o777 == 0o600
    }

    func whoami() async -> ColabAuthEnvelope {
        guard authenticated() else {
            return .init(ok: false, authenticated: false, error: "No stored Colab session. Use Connect in Terminal.")
        }
        do { _ = try run(["usage"], timeout: 60); return .init(ok: true, authenticated: true, error: nil) }
        catch { return .init(ok: false, authenticated: false, error: error.localizedDescription) }
    }

    func usage() async throws -> String {
        guard authenticated() else { throw ColabClientError.notAuthenticated }
        return try run(["usage"], timeout: 60)
    }

    func sessions() async throws -> [String] {
        guard authenticated() else { throw ColabClientError.notAuthenticated }
        let text = try run(["sessions"], timeout: 90)
        return text.split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("To authorize") && !$0.hasPrefix("After approving") }
    }

    /// Writes a local .command file and opens Terminal so the owner can
    /// complete Google consent and paste the code into the local process.
    /// The authorization code never enters the application or agent context.
    func openLoginTerminal() throws -> String {
        let dir = root.appendingPathComponent("login", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        let file = dir.appendingPathComponent("colab-connect.command")
        let body = """
        #!/bin/zsh
        cd \(cli.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)
        \(cli.path) sessions
        echo "Colab connect attempt finished. You can close this window."
        """
        try body.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Terminal", file.path]
        try p.run()
        return file.path
    }

    func submit(workload: String, accelerator: String, timeout: Int,
                authorizedGPU: Bool = false) async throws -> ColabJob {
        guard accelerators.contains(accelerator), workload == "cpu_smoke" || workload == "gpu_smoke" else {
            throw ColabClientError.badRequest
        }
        guard (60...1800).contains(timeout) else { throw ColabClientError.badRequest }
        guard workload != "gpu_smoke" || (accelerator == "T4" && authorizedGPU) else {
            throw ColabClientError.gpuAuthorizationRequired
        }
        guard authenticated() else { throw ColabClientError.notAuthenticated }
        try consumeAuthorization(accelerator)
        let jobID = "colab-" + String(UUID().uuidString.prefix(12)).lowercased()
        let challenge = UUID().uuidString
        let session = "aistudio-" + String(UUID().uuidString.prefix(8)).lowercased()
        let dir = root.appendingPathComponent("jobs/\(jobID)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = workload == "gpu_smoke" ? Self.gpuScript : Self.cpuScript
        try script.replacingOccurrences(of: "__JOB_ID__", with: jobID)
            .replacingOccurrences(of: "__CHALLENGE__", with: challenge)
            .replacingOccurrences(of: "__MARKER__", with: marker)
            .write(to: dir.appendingPathComponent("run.py"), atomically: true, encoding: .utf8)
        var args = ["run", dir.appendingPathComponent("run.py").path,
                    "--session", session, "--timeout", String(timeout)]
        if accelerator == "T4" { args += ["--gpu", "T4"] }
        let response = try run(args, timeout: TimeInterval(timeout + 240))
        let job = ColabJob(jobID: jobID, challenge: challenge, accelerator: accelerator,
                           timeout: timeout, session: session,
                           response: String(response.prefix(500)), lastStatus: "RUNNING")
        record(job)
        return job
    }

    func result(_ job: ColabJob) throws -> [String: JSONValue] {
        guard let line = job.response.split(separator: "\n", omittingEmptySubsequences: false)
            .first(where: { $0.hasPrefix(marker) }) else {
            throw ColabClientError.missingResult
        }
        let payload = String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ColabClientError.missingResult
        }
        let ok = (obj["ok"] as? Bool) ?? false
        let jobID = (obj["job_id"] as? String) ?? ""
        let challenge = (obj["challenge"] as? String) ?? ""
        guard ok, jobID == job.jobID, challenge == job.challenge else {
            throw ColabClientError.unverifiedResult
        }
        return obj.mapValues { JSONValue.from($0) ?? .null }
    }

    func artifactHash(_ job: ColabJob) throws -> String {
        let line = job.response.split(separator: "\n", omittingEmptySubsequences: false)
            .first(where: { $0.hasPrefix(marker) })
        guard let line else { throw ColabClientError.missingResult }
        let digest = SHA256.hash(data: Data(line.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func stop(_ session: String) async throws -> String {
        try validateSession(session)
        return try run(["stop", "--session", session], timeout: 120)
    }

    func status(_ session: String) async throws -> String {
        try validateSession(session)
        return try run(["status", "--session", session], timeout: 60)
    }

    func record(_ job: ColabJob) {
        let file = root.appendingPathComponent("history.json")
        var items = history()
        items.insert(job, at: 0)
        if items.count > 50 { items.removeLast(items.count - 50) }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func history() -> [ColabJob] {
        let file = root.appendingPathComponent("history.json")
        guard let data = try? Data(contentsOf: file),
              let items = try? JSONDecoder().decode([ColabJob].self, from: data) else { return [] }
        return items
    }

    func updateStatus(_ jobID: String, status: String) {
        let file = root.appendingPathComponent("history.json")
        var items = history()
        guard let index = items.firstIndex(where: { $0.jobID == jobID }) else { return }
        let old = items[index]
        items[index] = ColabJob(jobID: old.jobID, challenge: old.challenge,
                                accelerator: old.accelerator, timeout: old.timeout,
                                session: old.session, response: old.response,
                                lastStatus: status)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }

    private struct Authorization: Codable {
        var cpuUsed: Bool
        var gpuUsed: Bool
    }

    private func authorizationFile() -> URL { root.appendingPathComponent("authorization.json") }

    private func consumeAuthorization(_ accelerator: String) throws {
        let file = authorizationFile()
        var auth = (try? JSONDecoder().decode(Authorization.self,
                                              from: Data(contentsOf: file)))
            ?? Authorization(cpuUsed: false, gpuUsed: false)
        if accelerator == "T4" {
            guard !auth.gpuUsed else { throw ColabClientError.authorizationConsumed }
            auth.gpuUsed = true
        } else {
            guard !auth.cpuUsed else { throw ColabClientError.authorizationConsumed }
            auth.cpuUsed = true
        }
        let data = try JSONEncoder().encode(auth)
        let tmp = root.appendingPathComponent("authorization.json.tmp")
        try data.write(to: tmp, options: .atomic)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: tmp)
    }

    private func validateSession(_ session: String) throws {
        guard session.range(of: "^aistudio-[a-z0-9]{8}$", options: .regularExpression) != nil else {
            throw ColabClientError.badRequest
        }
    }

    private static let cpuScript = """
    import json, os, platform
    job = "__JOB_ID__"; challenge = "__CHALLENGE__"; marker = "__MARKER__"
    ram_bytes = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
    result = {"ok": True, "job_id": job, "challenge": challenge,
              "os": platform.system(), "machine": platform.machine(),
              "cpu_count": os.cpu_count(), "ram_bytes": ram_bytes,
              "workload": "cpu_smoke", "source": "colab-cli-run"}
    print(marker + json.dumps(result))
    """
    private static let gpuScript = """
    import json
    import torch
    job = "__JOB_ID__"; challenge = "__CHALLENGE__"; marker = "__MARKER__"
    assert torch.cuda.is_available(), "CUDA unavailable"
    devices = []
    for i in range(torch.cuda.device_count()):
        d = torch.device(f"cuda:{i}")
        a = torch.ones((128, 128), device=d); b = torch.ones((128, 128), device=d)
        c = a @ b; torch.cuda.synchronize(d)
        assert c.is_cuda and torch.all(c == 128).item()
        p = torch.cuda.get_device_properties(i)
        devices.append({"index": i, "name": p.name, "vram_bytes": p.total_memory,
                        "compute_capability": [p.major, p.minor], "verified": True})
    result = {"ok": True, "job_id": job, "challenge": challenge,
              "cuda": True, "torch_version": torch.__version__,
              "cuda_version": torch.version.cuda, "device_count": len(devices),
              "devices": devices, "workload": "gpu_smoke", "source": "colab-cli-run"}
    print(marker + json.dumps(result))
    """
}

enum ColabClientError: LocalizedError {
    case cliMissing, badRequest, missingResult, unverifiedResult
    case gpuAuthorizationRequired, notAuthenticated, authorizationConsumed
    case cli(String)
    var errorDescription: String? {
        switch self {
        case .cliMissing: return "Official Colab CLI is not installed in the candidate environment."
        case .badRequest: return "Invalid Colab request."
        case .missingResult: return "Colab result marker was not returned."
        case .unverifiedResult: return "Colab result did not match the submitted job."
        case .gpuAuthorizationRequired: return "Colab T4 allocation requires explicit owner authorization."
        case .notAuthenticated: return "Colab account is not connected."
        case .authorizationConsumed: return "The authorized Colab runtime for this accelerator was already used."
        case .cli(let detail): return detail
        }
    }
}

private extension JSONValue {
    static func from(_ value: Any) -> JSONValue? {
        switch value {
        case let s as String: return .string(s)
        case let n as NSNumber: return .number(n.doubleValue)
        case let a as [Any]: return .array(a.compactMap { from($0) })
        case let d as [String: Any]: return .object(d.compactMapValues { from($0) })
        default: return nil
        }
    }
}
import Foundation

struct KaggleJob: Codable, Identifiable, Hashable {
    let jobID: String
    let challenge: String
    let accelerator: String
    let timeout: Int
    let response: String
    let kernel: String
    let lastStatus: String?
    var id: String { jobID }
    enum CodingKeys: String, CodingKey {
        case jobID = "job_id"
        case challenge, accelerator, timeout, response, kernel, lastStatus = "last_status"
    }
}
struct KaggleResultEnvelope: Decodable { let ok: Bool; let result: [String: JSONValue]?; let error: String? }
struct KaggleStatusEnvelope: Decodable { let ok: Bool; let status: String?; let error: String? }
struct KaggleAuthEnvelope: Decodable { let ok: Bool; let authenticated: Bool?; let error: String? }

actor KaggleClient {
    static let shared = KaggleClient()
    private let cli = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/environments/kaggle/bin/kaggle")
    private let root = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("AppData/Ai studio/candidate/kaggle")
    private let accelerators = ["none", "NvidiaTeslaT4", "TpuV5E8"]

    private func run(_ args: [String], timeout: TimeInterval = 120) throws -> String {
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            throw KaggleClientError.cliMissing
        }
        let p = Process()
        p.executableURL = cli
        p.arguments = args
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        try p.run()
        p.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        if p.terminationStatus != 0 { throw KaggleClientError.cli(text.prefix(400).description) }
        return text
    }

func whoami() async -> KaggleAuthEnvelope {
        do { _ = try run(["config", "view"], timeout: 30); return .init(ok: true, authenticated: true, error: nil) }
        catch { return .init(ok: false, authenticated: false, error: error.localizedDescription) }
    }

    func currentUsername() throws -> String {
        let out = try run(["config", "view"], timeout: 30)
        guard let match = out.range(of: "- username: ([A-Za-z0-9._-]+)", options: .regularExpression) else {
            throw KaggleClientError.badRequest
        }
        return String(out[match]).replacingOccurrences(of: "- username: ", with: "")
    }

    func record(_ job: KaggleJob) {
        let file = root.appendingPathComponent("history.json")
        var items = history()
        items.insert(job, at: 0)
        if items.count > 50 { items.removeLast(items.count - 50) }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func history() -> [KaggleJob] {
        let file = root.appendingPathComponent("history.json")
        guard let data = try? Data(contentsOf: file),
              let items = try? JSONDecoder().decode([KaggleJob].self, from: data) else { return [] }
        return items
    }

    func updateStatus(_ jobID: String, status: String) {
        let file = root.appendingPathComponent("history.json")
        var items = history()
        guard let index = items.firstIndex(where: { $0.jobID == jobID }) else { return }
        let old = items[index]
        items[index] = KaggleJob(jobID: old.jobID, challenge: old.challenge,
                                 accelerator: old.accelerator, timeout: old.timeout,
                                 response: old.response, kernel: old.kernel,
                                 lastStatus: status)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func login() async throws -> String {
        return try run(["auth", "login"], timeout: 300)
    }

    func revoke() async throws -> String {
        return try run(["auth", "revoke"], timeout: 60)
    }

    func submit(accelerator: String, timeout: Int, workload: String, authorizedGPU: Bool = false) async throws -> KaggleJob {
        guard accelerators.contains(accelerator), workload == "cpu_smoke" || workload == "gpu_smoke" else {
            throw KaggleClientError.badRequest
        }
        guard (60...1800).contains(timeout) else { throw KaggleClientError.badRequest }
        guard accelerator == "none" || authorizedGPU else {
            throw KaggleClientError.gpuAuthorizationRequired
        }
        let username = try currentUsername()
        let jobID = "aistudio-" + String(UUID().uuidString.prefix(12)).lowercased()
        let challenge = UUID().uuidString
        let dir = root.appendingPathComponent("jobs/\(jobID)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = workload == "gpu_smoke" ? Self.gpuScript : Self.cpuScript
        try script.replacingOccurrences(of: "__JOB_ID__", with: jobID)
            .replacingOccurrences(of: "__CHALLENGE__", with: challenge)
            .write(to: dir.appendingPathComponent("run.py"), atomically: true, encoding: .utf8)
        var metadata: [String: Any] = [
            "id": "\(username)/\(jobID)", "title": jobID, "code_file": "run.py",
            "language": "python", "kernel_type": "script", "is_private": true,
            "enable_gpu": accelerator != "none", "enable_internet": false,
            "dataset_sources": [], "competition_sources": [], "kernel_sources": [],
        ]
        if accelerator != "none" {
            metadata["machine_shape"] = accelerator
        }
        let data = try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted])
        try data.write(to: dir.appendingPathComponent("kernel-metadata.json"))
        let response = try run(["kernels", "push", "-p", dir.path, "--timeout", String(timeout),
                                "--accelerator", accelerator], timeout: 180)
        let match = response.range(of: "([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)", options: .regularExpression)
        let kernel = match.map { String(response[$0]) } ?? jobID
        let job = KaggleJob(jobID: jobID, challenge: challenge, accelerator: accelerator,
                            timeout: timeout, response: String(response.prefix(500)), kernel: kernel,
                            lastStatus: "QUEUED")
        record(job)
        return job
    }

    func status(_ kernel: String) async throws -> String {
        try validate(kernel)
        return try run(["kernels", "status", kernel], timeout: 60)
    }

    func output(_ kernel: String, expected: KaggleJob) async throws -> [String: JSONValue] {
        try validate(kernel)
        guard kernel == expected.kernel else { throw KaggleClientError.unverifiedResult }
        let dest = root.appendingPathComponent("outputs/\(expected.jobID)", isDirectory: true)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        _ = try run(["kernels", "output", kernel, "-p", dest.path, "--force"], timeout: 300)
        let file = dest.appendingPathComponent("result.json")
        guard let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KaggleClientError.missingResult
        }
        let ok = (obj["ok"] as? Bool) ?? false
        let jobID = (obj["job_id"] as? String) ?? ""
        let challenge = (obj["challenge"] as? String) ?? ""
        guard ok, jobID == expected.jobID, challenge == expected.challenge else {
            throw KaggleClientError.unverifiedResult
        }
        return obj.mapValues { JSONValue.from($0) ?? .null }
    }

    func logs(_ kernel: String) async throws -> String {
        try validate(kernel)
        return String(try run(["kernels", "logs", kernel], timeout: 60).prefix(4000))
    }

    private func validate(_ kernel: String) throws {
        let parts = kernel.split(separator: "/")
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil }) else {
            throw KaggleClientError.badRequest
        }
    }

    private static let cpuScript = """
import json, os, platform
from pathlib import Path
job = "__JOB_ID__"; challenge = "__CHALLENGE__"
result = {"ok": True, "job_id": job, "challenge": challenge,
          "os": platform.system(), "machine": platform.machine(),
          "cpu_count": os.cpu_count(), "workload": "cpu_smoke"}
Path("/kaggle/working").mkdir(parents=True, exist_ok=True)
Path("/kaggle/working/result.json").write_text(json.dumps(result, indent=2))
"""
    private static let gpuScript = """
import json
from pathlib import Path
import torch
job = "__JOB_ID__"; challenge = "__CHALLENGE__"
assert torch.cuda.is_available(), "CUDA unavailable"
devices = []
for i in range(torch.cuda.device_count()):
    d = torch.device(f"cuda:{i}")
    a = torch.ones((128, 128), device=d); b = torch.ones((128, 128), device=d)
    c = a @ b; torch.cuda.synchronize(d)
    assert c.is_cuda and torch.all(c == 128).item()
    p = torch.cuda.get_device_properties(i)
    devices.append({"index": i, "name": p.name, "vram_bytes": p.total_memory, "verified": True})
result = {"ok": True, "job_id": job, "challenge": challenge,
          "cuda": True, "torch_version": torch.__version__,
          "cuda_version": torch.version.cuda, "device_count": len(devices),
          "devices": devices, "workload": "gpu_smoke"}
Path("/kaggle/working").mkdir(parents=True, exist_ok=True)
Path("/kaggle/working/result.json").write_text(json.dumps(result, indent=2))
"""
}

enum KaggleClientError: LocalizedError {
    case cliMissing, badRequest, missingResult, unverifiedResult, gpuAuthorizationRequired
    case cli(String)
    var errorDescription: String? {
        switch self {
        case .cliMissing: return "Official Kaggle CLI is not installed in the candidate environment."
        case .badRequest: return "Invalid Kaggle request."
        case .missingResult: return "Kaggle result.json was not returned."
        case .unverifiedResult: return "Kaggle result did not match the submitted job."
        case .gpuAuthorizationRequired: return "GPU submission requires explicit owner authorization."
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
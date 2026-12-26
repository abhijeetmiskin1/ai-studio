import Darwin
import Foundation

/// Explicit timeout policy for `NextGenClient` backend commands (QA-F1-001).
enum NextGenTimeoutPolicy {
    static let fastSeconds: TimeInterval = 30
    static let mediumSeconds: TimeInterval = 120
    static let longSeconds: TimeInterval = 600
    static let defaultSeconds: TimeInterval = 60

    static func timeout(for command: String) -> TimeInterval {
        switch command {
        case "kaggle-auth", "dataset-summary", "eval-summary", "eval-run-detail",
             "obs-summary", "obs-trace", "comfy-free", "exp-summary",
             "unsloth-validate", "exp-run":
            return fastSeconds
        case "dataset-import-local", "dataset-inspect-hf", "dataset-verify",
             "exp-export-mlflow":
            return mediumSeconds
        case "kaggle-submit", "kaggle-fetch", "eval-run", "dataset-download":
            return longSeconds
        default:
            return defaultSeconds
        }
    }
}

/// Structured error types distinguishing launch failure, timeout, cancellation,
/// non-zero exit, and empty output (with secrets redacted from stderr snippets).
enum NextGenClientError: Error, LocalizedError, Sendable, Equatable {
    case launchFailed(command: String, reason: String)
    case timedOut(command: String, timeoutSeconds: TimeInterval, stderrSnippet: String)
    case cancelled(command: String)
    case nonZeroExit(command: String, exitCode: Int32, stderrSnippet: String)
    case emptyOutput(command: String, stderrSnippet: String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let cmd, let reason):
            return "Failed to launch nextgen_cli '\(cmd)': \(reason)"
        case .timedOut(let cmd, let secs, let err):
            let suffix = err.isEmpty ? "" : " (\(err))"
            return "nextgen_cli '\(cmd)' timed out after \(String(format: "%.1f", secs))s\(suffix)"
        case .cancelled(let cmd):
            return "nextgen_cli '\(cmd)' was cancelled"
        case .nonZeroExit(let cmd, let code, let err):
            return err.isEmpty ? "nextgen_cli '\(cmd)' failed (exit \(code))" : err
        case .emptyOutput(let cmd, let err):
            return err.isEmpty ? "nextgen_cli '\(cmd)' returned empty output" : err
        }
    }
}

struct NextGenSubprocessResult: Sendable {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data
    let stdoutTruncated: Bool
    let stderrTruncated: Bool
}

/// Hardened subprocess runner with concurrent stdout/stderr draining,
/// bounded output caps, bounded timeout, Swift Task cancellation, and
/// process-group termination + reaping (QA-F1-001).
enum NextGenSubprocessRunner {
    static let defaultMaxStdoutBytes = 16 * 1024 * 1024  // 16 MB
    static let defaultMaxStderrBytes = 2 * 1024 * 1024   // 2 MB

    private final class ExecutionState: @unchecked Sendable {
        let lock = NSLock()
        var proc: Process?
        var outPipe: Pipe?
        var errPipe: Pipe?
        var timer: DispatchSourceTimer?
        var timedOut = false
        var cancelled = false
        var finished = false
        var stdout = Data()
        var stderr = Data()
        var stdoutTruncated = false
        var stderrTruncated = false
    }

    static func sanitizeStderr(_ data: Data, maxChars: Int = 400) -> String {
        guard !data.isEmpty, let raw = String(data: data, encoding: .utf8) else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let redacted = PluginKeychainStore.redactSecrets(trimmed)
        if redacted.count <= maxChars { return redacted }
        return String(redacted.prefix(maxChars)) + "…"
    }

    private static func terminateProcessTree(_ proc: Process) {
        guard proc.isRunning else { return }
        let pid = proc.processIdentifier
        if pid > 0 {
            _ = Darwin.kill(-pid, SIGTERM)
            _ = Darwin.kill(pid, SIGTERM)
        } else {
            proc.terminate()
        }
        let deadline = Date().addingTimeInterval(0.25)
        while proc.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if proc.isRunning {
            if pid > 0 {
                _ = Darwin.kill(-pid, SIGKILL)
                _ = Darwin.kill(pid, SIGKILL)
            } else {
                proc.terminate()
            }
        }
    }

    private static func drainHandle(
        _ handle: FileHandle,
        maxBytes: Int,
        store: @escaping @Sendable (Data, Bool) -> Void
    ) {
        let fd = handle.fileDescriptor
        var collected = Data()
        var truncated = false
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n > 0 {
                let remaining = maxBytes - collected.count
                if remaining > 0 {
                    let take = min(n, remaining)
                    collected.append(contentsOf: buffer[0..<take])
                    if take < n { truncated = true }
                } else {
                    truncated = true
                }
            } else if n == 0 {
                break
            } else {
                if errno == EINTR { continue }
                break
            }
        }
        store(collected, truncated)
    }

    static func run(
        executableURL: URL,
        arguments: [String],
        commandLabel: String,
        timeout: TimeInterval,
        maxStdoutBytes: Int = defaultMaxStdoutBytes,
        maxStderrBytes: Int = defaultMaxStderrBytes
    ) async throws -> NextGenSubprocessResult {
        let state = ExecutionState()
        let effectiveTimeout = max(0.05, timeout)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    state.lock.lock()
                    if state.cancelled {
                        state.finished = true
                        state.lock.unlock()
                        continuation.resume(throwing: NextGenClientError.cancelled(command: commandLabel))
                        return
                    }
                    let proc = Process()
                    proc.executableURL = executableURL
                    proc.arguments = arguments
                    var childEnv = ProcessInfo.processInfo.environment
                    childEnv["AI_STUDIO_ROOT"] = StudioPaths.dataRoot.path
                    childEnv["AI_STUDIO_SCRIPTS_DIR"] = StudioPaths.scriptsRoot.path
                    proc.environment = childEnv
                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    proc.standardOutput = outPipe
                    proc.standardError = errPipe
                    state.proc = proc
                    state.outPipe = outPipe
                    state.errPipe = errPipe
                    state.lock.unlock()

                    do {
                        try proc.run()
                    } catch {
                        try? outPipe.fileHandleForReading.close()
                        try? outPipe.fileHandleForWriting.close()
                        try? errPipe.fileHandleForReading.close()
                        try? errPipe.fileHandleForWriting.close()
                        state.lock.lock()
                        state.finished = true
                        state.lock.unlock()
                        continuation.resume(
                            throwing: NextGenClientError.launchFailed(
                                command: commandLabel,
                                reason: PluginKeychainStore.redactSecrets(error.localizedDescription)
                            )
                        )
                        return
                    }

                    // Close parent copies of write ends so EOF is delivered promptly
                    // when the child exits, even if no bytes were written.
                    try? outPipe.fileHandleForWriting.close()
                    try? errPipe.fileHandleForWriting.close()

                    // Place child in its own process group if permitted so timeout/cancel
                    // can terminate descendants that inherit stdout/stderr FDs.
                    let childPid = proc.processIdentifier
                    if childPid > 0 {
                        _ = Darwin.setpgid(childPid, childPid)
                    }

                    // Start concurrent draining BEFORE waiting for exit (prevents 64 KB pipe deadlock).
                    let drainQueue = DispatchQueue(label: "aistudio.nextgen.drain", attributes: .concurrent)
                    let drainGroup = DispatchGroup()

                    drainGroup.enter()
                    drainQueue.async {
                        drainHandle(outPipe.fileHandleForReading, maxBytes: maxStdoutBytes) { data, trunc in
                            state.lock.lock()
                            state.stdout = data
                            state.stdoutTruncated = trunc
                            state.lock.unlock()
                        }
                        drainGroup.leave()
                    }

                    drainGroup.enter()
                    drainQueue.async {
                        drainHandle(errPipe.fileHandleForReading, maxBytes: maxStderrBytes) { data, trunc in
                            state.lock.lock()
                            state.stderr = data
                            state.stderrTruncated = trunc
                            state.lock.unlock()
                        }
                        drainGroup.leave()
                    }

                    // Bounded timeout watchdog
                    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
                    timer.schedule(deadline: .now() + effectiveTimeout)
                    timer.setEventHandler {
                        state.lock.lock()
                        if state.finished {
                            state.lock.unlock()
                            return
                        }
                        state.timedOut = true
                        let p = state.proc
                        state.lock.unlock()
                        if let p { terminateProcessTree(p) }
                    }
                    state.lock.lock()
                    state.timer = timer
                    let alreadyCancelled = state.cancelled
                    state.lock.unlock()
                    if alreadyCancelled {
                        terminateProcessTree(proc)
                    } else {
                        timer.resume()
                    }

                    // Wait for process exit & reap child
                    proc.waitUntilExit()

                    // Cancel watchdog now that child has exited
                    state.lock.lock()
                    state.timer?.cancel()
                    state.timer = nil
                    let wasTimedOut = state.timedOut
                    let wasCancelled = state.cancelled
                    state.lock.unlock()

                    // Wait briefly for pipe readers to finish draining; if a detached descendant
                    // kept a pipe open, close our read handles so drain threads unblock cleanly.
                    if drainGroup.wait(timeout: .now() + (wasTimedOut || wasCancelled ? 0.5 : 2.0)) == .timedOut {
                        try? outPipe.fileHandleForReading.close()
                        try? errPipe.fileHandleForReading.close()
                        _ = drainGroup.wait(timeout: .now() + 0.5)
                    } else {
                        try? outPipe.fileHandleForReading.close()
                        try? errPipe.fileHandleForReading.close()
                    }

                    state.lock.lock()
                    state.finished = true
                    let outData = state.stdout
                    let errData = state.stderr
                    let outTrunc = state.stdoutTruncated
                    let errTrunc = state.stderrTruncated
                    state.lock.unlock()

                    if wasCancelled {
                        continuation.resume(throwing: NextGenClientError.cancelled(command: commandLabel))
                    } else if wasTimedOut {
                        continuation.resume(
                            throwing: NextGenClientError.timedOut(
                                command: commandLabel,
                                timeoutSeconds: effectiveTimeout,
                                stderrSnippet: sanitizeStderr(errData)
                            )
                        )
                    } else {
                        continuation.resume(
                            returning: NextGenSubprocessResult(
                                exitCode: proc.terminationStatus,
                                stdout: outData,
                                stderr: errData,
                                stdoutTruncated: outTrunc,
                                stderrTruncated: errTrunc
                            )
                        )
                    }
                }
            }
        } onCancel: {
            state.lock.lock()
            state.cancelled = true
            let p = state.proc
            let isDone = state.finished
            state.lock.unlock()
            if !isDone, let p {
                DispatchQueue.global(qos: .userInitiated).async {
                    terminateProcessTree(p)
                }
            }
        }
    }
}

/// Typed Swift 6 actor bridging the native UI to AI Studio's modular
/// `integrations/nextgen_cli.py` backend. Runs off the main actor.
actor NextGenClient {
    static let shared = NextGenClient()

    private var scriptURL: URL {
        let bundled = StudioPaths.integrationsRoot.appendingPathComponent("nextgen_cli.py")
        if FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AppData/Ai studio/integrations/nextgen_cli.py")
    }

    func runRaw(
        command: String,
        payload: [String: Any] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        let script = scriptURL.path
        var args = [script, command]
        if !payload.isEmpty {
            let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [])
            if let text = String(data: jsonData, encoding: .utf8) {
                args.append(text)
            }
        }
        let result = try await NextGenSubprocessRunner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: args,
            commandLabel: command,
            timeout: timeout ?? NextGenTimeoutPolicy.timeout(for: command)
        )
        if result.exitCode == 0 && !result.stdout.isEmpty {
            return result.stdout
        }
        let snippet = NextGenSubprocessRunner.sanitizeStderr(result.stderr)
        if result.exitCode != 0 {
            throw NextGenClientError.nonZeroExit(command: command, exitCode: result.exitCode, stderrSnippet: snippet)
        }
        throw NextGenClientError.emptyOutput(command: command, stderrSnippet: snippet)
    }

    func decode<T: Decodable>(
        _ type: T.Type,
        command: String,
        payload: [String: Any] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> T {
        let data = try await runRaw(command: command, payload: payload, timeout: timeout)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - Evaluation Lab Models

struct EvalSummaryEnvelope: Codable, Sendable {
    let backends: EvalBackendsInfo
    let runs: [EvalRunRecord]
    let models: [String]
}

struct EvalBackendsInfo: Codable, Sendable {
    let inspectAiInstalled: Bool
    let promptfooInstalled: Bool
    let npxAvailable: Bool
    let studioNativeReady: Bool
    let liveLmstudioModels: [String]
    let liveGatewayModels: [String]
    let registryModelCount: Int
    let suites: [String]
}

struct EvalRunRecord: Codable, Identifiable, Sendable {
    let runId: String
    let framework: String
    let suiteName: String
    let modelId: String
    let status: String
    let startedAt: String
    let passRate: Double?
    let totalSamples: Int?
    let passedSamples: Int?
    let failedSamples: Int?
    let totalTokens: Int?
    let p50LatencyMs: Double?
    let p95LatencyMs: Double?
    var id: String { runId }
}

struct EvalRunDetail: Codable, Sendable {
    let runId: String
    let framework: String
    let suiteName: String
    let modelId: String
    let status: String
    let passRate: Double?
    let meanScore: Double?
    let rawArtifactPath: String?
    let results: [EvalSampleResult]
}

struct EvalSampleResult: Codable, Identifiable, Sendable {
    let resultId: String
    let sampleId: String
    let promptVariant: String?
    let passed: Int
    let score: Double
    let scorerName: String?
    let latencyMs: Double?
    let inputTokens: Int?
    let outputTokens: Int?
    let errorMessage: String?
    let traceId: String?
    var id: String { resultId }
}

// MARK: - Observability Lab Models

struct ObsSummaryEnvelope: Codable, Sendable {
    let status: ObsStatusInfo
    let traces: [OtelTraceRecord]
}

struct ObsStatusInfo: Codable, Sendable {
    let mode: String
    let otlpEnabled: Bool
    let langfuseBaseUrl: String
    let langfuseConfigured: Bool
    let traceCount: Int
    let spanCount: Int
    let exportPending: Int
    let exportCompleted: Int
}

struct OtelTraceRecord: Codable, Identifiable, Sendable {
    let traceId: String
    let source: String
    let userRequestPreview: String?
    let selectedModelId: String?
    let status: String
    let durationMs: Double?
    let totalInputTokens: Int?
    let totalOutputTokens: Int?
    let outcome: String?
    var id: String { traceId }
}

struct OtelTraceDetail: Codable, Sendable {
    let traceId: String
    let source: String
    let status: String
    let durationMs: Double?
    let spans: [OtelSpanRecord]
}

struct OtelSpanRecord: Codable, Identifiable, Sendable {
    let spanId: String
    let parentSpanId: String?
    let name: String
    let spanType: String
    let durationMs: Double?
    let statusCode: String
    let modelId: String?
    let inputTokens: Int?
    let outputTokens: Int?
    var id: String { spanId }
}

// MARK: - Dataset Lab Models

struct DatasetSummaryEnvelope: Codable, Sendable {
    let datasets: [DatasetRecord]
}

struct DatasetRecord: Codable, Identifiable, Sendable {
    let datasetId: String
    let name: String
    let sourceType: String
    let sourceUri: String
    let contentSha256: String
    let format: String
    let modality: String
    let license: String?
    let totalRows: Int
    let totalBytes: Int
    let localCachePath: String?
    let importedAt: String
    var id: String { datasetId }
}

struct DatasetActionResult: Codable, Sendable {
    let ok: Bool
    let error: String?
    let localPath: String?
}

struct DatasetVerifyResult: Codable, Sendable {
    let ok: Bool
    let code: String?
    let error: String?
    let contentSha256: String?
}

// MARK: - Experiments, Unsloth & ComfyUI Models

struct ExpSummaryEnvelope: Codable, Sendable {
    let runs: [TrainingRunRecord]
    let comfyStatus: ComfyStatusInfo
    let comfyTemplates: [ComfyTemplateRecord]
}

struct TrainingRunRecord: Codable, Identifiable, Sendable {
    let runId: String
    let experimentName: String?
    let backend: String
    let status: String
    let baseModelId: String
    let datasetId: String?
    let datasetSha256: String?
    let kaggleKernelRef: String?
    let startedAt: String
    let mlflowRunId: String?
    var id: String { runId }
}

struct TrainingRunDetail: Codable, Sendable {
    let runId: String
    let backend: String
    let status: String
    let baseModelId: String
    let datasetId: String?
    let datasetSha256: String?
    let kaggleKernelRef: String?
    let startedAt: String
    let endedAt: String?
    let mlflowRunId: String?
    let errorMessage: String?
    let metrics: [TrainingMetricRecord]
    let artifacts: [TrainingArtifactRecord]
}

struct TrainingMetricRecord: Codable, Identifiable, Sendable {
    let step: Int
    let epoch: Double?
    let key: String
    let value: Double
    let recordedAt: String
    var id: String { "\(step)-\(key)-\(recordedAt)" }
}

struct TrainingArtifactRecord: Codable, Identifiable, Sendable {
    let artifactId: String
    let kind: String
    let localPath: String
    let sha256: String
    let sizeBytes: Int
    var id: String { artifactId }
}

struct UnslothValidationDTO: Codable, Sendable {
    let ok: Bool
    let code: String
    let message: String
    let estimatedVramGb: Double
    let usableVramGb: Double
    let warnings: [String]
    let remediation: String?
}

struct ComfyStatusInfo: Codable, Sendable {
    let online: Bool
    let baseUrl: String
    let deviceName: String?
    let comfyVersion: String?
    let queueRunning: Int?
    let queuePending: Int?
    let error: String?
    let setupGuide: [String]?
}

struct ComfyTemplateRecord: Codable, Identifiable, Sendable {
    let id: String
    let modality: String
    let name: String
    let description: String?
    let minUnifiedMemGb: Int?
}

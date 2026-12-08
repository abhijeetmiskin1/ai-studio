import Foundation

/// Typed Swift 6 actor bridging the native UI to AI Studio's modular
/// `integrations/nextgen_cli.py` backend. Runs off the main actor.
actor NextGenClient {
    static let shared = NextGenClient()

    private var scriptURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AppData/Ai studio/integrations/nextgen_cli.py")
    }

    func runRaw(command: String, payload: [String: Any] = [:]) async throws -> Data {
        let script = scriptURL.path
        var args = [script, command]
        if !payload.isEmpty {
            let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [])
            if let text = String(data: jsonData, encoding: .utf8) {
                args.append(text)
            }
        }
        let finalArgs = args
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                proc.arguments = finalArgs
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                do {
                    try proc.run()
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 && !outData.isEmpty {
                        continuation.resume(returning: outData)
                    } else {
                        let msg = String(data: errData, encoding: .utf8) ?? "nextgen_cli failed (\(proc.terminationStatus))"
                        continuation.resume(throwing: NSError(domain: "NextGenClient", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: msg]))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func decode<T: Decodable>(_ type: T.Type, command: String, payload: [String: Any] = [:]) async throws -> T {
        let data = try await runRaw(command: command, payload: payload)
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
    let importedAt: String
    var id: String { datasetId }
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

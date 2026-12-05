import Foundation

// MARK: - Status

struct StudioStatus: Codable, Sendable {
    struct Memory: Codable, Sendable {
        var freePct: Int?
        var admissionMb: Int?
        var headroomMb: Int?
        var swapUsedMb: Int?
        var swapGrowthMb: Int?
        var compressorPct: Int?
        var pressure: String?
        var recommendation: String?
        var top: String?
        enum CodingKeys: String, CodingKey {
            case freePct = "free_pct", admissionMb = "admission_mb", headroomMb = "headroom_mb"
            case swapUsedMb = "swap_used_mb", swapGrowthMb = "swap_growth_mb"
            case compressorPct = "compressor_pct", pressure, recommendation, top
        }
    }
    struct Disk: Codable, Sendable {
        var freeGb: Double?
        var totalGb: Double?
        enum CodingKeys: String, CodingKey { case freeGb = "free_gb", totalGb = "total_gb" }
    }
    struct LoadedModel: Codable, Sendable, Identifiable {
        var id: String
        var state: String?
        var quantization: String?
        var maxContext: Int?
        enum CodingKeys: String, CodingKey {
            case id, state, quantization, maxContext = "max_context"
        }
    }
    struct ActiveJob: Codable, Sendable, Identifiable {
        var id: String
        var capability: String?
        var state: String?
        var model: String?
        var createdAt: String?
        var estMemoryMb: Int?
        enum CodingKeys: String, CodingKey {
            case id, capability, state, model, estMemoryMb = "est_memory_mb"
            case createdAt = "created_at"
        }
    }
    struct Services: Codable, Sendable {
        var calc: Bool?
        var gateway: Bool?
        var music: Bool?
    }
    var at: String?
    var mode: String?
    var memory: Memory?
    var disk: Disk?
    var modelsAvailable: Int?
    var modelsLoaded: [LoadedModel]?
    var activeJobs: [ActiveJob]?
    var jobCounts: [String: Int]?
    var approvalsPending: Int?
    var lock: String?
    var worker: Bool?
    var leasesActive: Int?
    var jobsWaiting: Int?
    var services: Services?
    var unavailable: [String: String]?
    enum CodingKeys: String, CodingKey {
        case at, mode, memory, disk, lock, worker, services, unavailable
        case modelsAvailable = "models_available", modelsLoaded = "models_loaded"
        case activeJobs = "active_jobs", jobCounts = "job_counts"
        case approvalsPending = "approvals_pending", leasesActive = "leases_active"
        case jobsWaiting = "jobs_waiting"
    }
}

struct StatusEnvelope: Codable, Sendable { var ok: Bool?; var status: StudioStatus? }

// MARK: - Models

struct StudioModel: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var state: String?
    var type: String?
    var arch: String?
    var quantization: String?
    var maxContext: Int?
    var publisher: String?
    enum CodingKeys: String, CodingKey {
        case id, state, type, arch, quantization, publisher
        case maxContext = "max_context"
    }
    var isLoaded: Bool { state == "loaded" }
}

struct ModelsEnvelope: Codable, Sendable { var ok: Bool?; var models: [StudioModel]? }

// MARK: - Jobs

struct Job: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var capability: String?
    var state: String?
    var model: String?
    var createdAt: String?
    var updatedAt: String?
    var outputPath: String?
    var estMemoryMb: Int?
    var peakMemoryMb: Int?
    var error: String?
    var waitReason: String?
    var attempts: Int?
    var nextAttemptAt: String?
    var leaseId: String?
    var cancelRequested: Int?
    enum CodingKeys: String, CodingKey {
        case id, capability, state, model, error, attempts
        case createdAt = "created_at", updatedAt = "updated_at"
        case outputPath = "output_path", estMemoryMb = "est_memory_mb"
        case peakMemoryMb = "peak_memory_mb", waitReason = "wait_reason"
        case nextAttemptAt = "next_attempt_at", leaseId = "lease_id"
        case cancelRequested = "cancel_requested"
    }
    var isTerminal: Bool {
        ["COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"].contains(state ?? "")
    }
}

struct JobsEnvelope: Codable, Sendable { var ok: Bool?; var jobs: [Job]? }
struct JobEnvelope: Codable, Sendable { var ok: Bool?; var job: Job? }

struct Event: Codable, Sendable, Identifiable {
    var id: Int?
    var jobId: String?
    var at: String?
    var kind: String?
    var detail: String?
    enum CodingKeys: String, CodingKey { case id, at, kind, detail, jobId = "job_id" }
}

struct JobDetailEnvelope: Codable, Sendable {
    var ok: Bool?
    var job: Job?
    var events: [Event]?
}

// MARK: - Leases / usage / memory

struct Lease: Codable, Sendable, Identifiable {
    var id: String
    var model: String?
    var jobId: String?
    var owner: String?
    var acquiredAt: String?
    var expiresAt: String?
    enum CodingKeys: String, CodingKey {
        case id, model, owner, acquiredAt = "acquired_at", expiresAt = "expires_at"
        case jobId = "job_id"
    }
}
struct LeasesEnvelope: Codable, Sendable { var ok: Bool?; var leases: [Lease]? }

struct ModelUsage: Codable, Sendable, Identifiable {
    var model: String
    var lastUsedAt: String?
    var peakMemoryMb: Int?
    var loadCount: Int?
    var id: String { model }
    enum CodingKeys: String, CodingKey {
        case model, lastUsedAt = "last_used_at", peakMemoryMb = "peak_memory_mb"
        case loadCount = "load_count"
    }
}
struct UsageEnvelope: Codable, Sendable { var ok: Bool?; var usage: [ModelUsage]? }

struct MemorySample: Codable, Sendable, Identifiable {
    var at: String?
    var freePct: Int?
    var swapUsedMb: Int?
    var swapGrowthMb: Int?
    var admissionMb: Int?
    var compressorPct: Int?
    var pressure: String?
    var id: String { at ?? UUID().uuidString }
    enum CodingKeys: String, CodingKey {
        case at, pressure
        case freePct = "free_pct", swapUsedMb = "swap_used_mb"
        case swapGrowthMb = "swap_growth_mb", admissionMb = "admission_mb"
        case compressorPct = "compressor_pct"
    }
}
struct MemoryEnvelope: Codable, Sendable {
    var ok: Bool?
    var current: MemorySample?
    var history: [MemorySample]?
}

// MARK: - Outputs / calc / generic

struct OutputItem: Codable, Sendable, Identifiable, Hashable {
    var name: String
    var group: String?
    var bytes: Int?
    var id: String { group.map { "\($0)/\(name)" } ?? name }
}
struct OutputsEnvelope: Codable, Sendable { var ok: Bool?; var outputs: [OutputItem]? }

struct CalcResult: Codable, Sendable {
    var ok: Bool?
    var result: JSONValue?
    var exact: String?
    var error: String?
    var value: Double?
    var match: Bool?
    var computed: String?
}

struct StorageEnvelope: Codable, Sendable {
    var ok: Bool?
    var storage: [String: String]?
    var disk: StudioStatus.Disk?
}
struct DownloadsEnvelope: Codable, Sendable {
    struct Item: Codable, Sendable, Identifiable {
        var model: String?
        var size: String?
        var state: String?
        var id: String { model ?? UUID().uuidString }
    }
    var ok: Bool?
    var downloads: [Item]?
}
struct SecurityEnvelope: Codable, Sendable {
    var ok: Bool?
    var security: [String: JSONValue]?
}
struct BenchmarksEnvelope: Codable, Sendable {
    struct Entry: Codable, Sendable, Identifiable {
        var name: String
        var data: BenchmarkPayload?
        var id: String { name }
    }
    var ok: Bool?
    var benchmarks: [Entry]?
}
struct BenchmarkPayload: Codable, Sendable {
    struct Throughput: Codable, Sendable {
        var tokensPerSecond: Double?
        var ttft: Double?
        enum CodingKeys: String, CodingKey {
            case tokensPerSecond = "gen_tokens_per_s", ttft = "ttft_s"
        }
    }
    var model: String?
    var throughput: Throughput?
    var weightedScore: Double?
    enum CodingKeys: String, CodingKey {
        case model, throughput, weightedScore = "weighted_score"
    }
}
struct SimpleOK: Codable, Sendable { var ok: Bool?; var error: String?; var id: String? }


// MARK: - Routing

struct RouteDecision: Codable, Sendable {
    var model: String?
    var reason: String?
    var estMb: Int?
    var admissionMb: Int?
    var fallback: Bool?
    var context: Int?
    var warning: String?
    enum CodingKeys: String, CodingKey {
        case model, reason, fallback, context, warning
        case estMb = "est_mb", admissionMb = "admission_mb"
    }
}
struct RouteEnvelope: Codable, Sendable { var ok: Bool?; var decision: RouteDecision? }

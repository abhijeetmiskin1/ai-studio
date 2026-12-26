import Foundation

private extension KeyedDecodingContainer {
    /// Decodes an integer field even if the JSON backend emits a floating-point number (e.g. `44.6`).
    func decodeFlexibleIntIfPresent(forKey key: Key) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d.rounded()) }
        if let s = try? decodeIfPresent(String.self, forKey: key), let d = Double(s) { return Int(d.rounded()) }
        return nil
    }
}

// MARK: - Status

struct StudioStatus: Codable, Sendable, Equatable {
    struct Memory: Codable, Sendable, Equatable {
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
        init(freePct: Int? = nil, admissionMb: Int? = nil, headroomMb: Int? = nil,
             swapUsedMb: Int? = nil, swapGrowthMb: Int? = nil, compressorPct: Int? = nil,
             pressure: String? = nil, recommendation: String? = nil, top: String? = nil) {
            self.freePct = freePct; self.admissionMb = admissionMb; self.headroomMb = headroomMb
            self.swapUsedMb = swapUsedMb; self.swapGrowthMb = swapGrowthMb; self.compressorPct = compressorPct
            self.pressure = pressure; self.recommendation = recommendation; self.top = top
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            freePct = c.decodeFlexibleIntIfPresent(forKey: .freePct)
            admissionMb = c.decodeFlexibleIntIfPresent(forKey: .admissionMb)
            headroomMb = c.decodeFlexibleIntIfPresent(forKey: .headroomMb) ?? admissionMb
            swapUsedMb = c.decodeFlexibleIntIfPresent(forKey: .swapUsedMb)
            swapGrowthMb = c.decodeFlexibleIntIfPresent(forKey: .swapGrowthMb)
            compressorPct = c.decodeFlexibleIntIfPresent(forKey: .compressorPct)
            pressure = try? c.decodeIfPresent(String.self, forKey: .pressure)
            recommendation = try? c.decodeIfPresent(String.self, forKey: .recommendation)
            top = try? c.decodeIfPresent(String.self, forKey: .top)
        }
    }
    struct Disk: Codable, Sendable, Equatable {
        var freeGb: Double?
        var totalGb: Double?
        enum CodingKeys: String, CodingKey { case freeGb = "free_gb", totalGb = "total_gb" }
    }
    struct LoadedModel: Codable, Sendable, Identifiable, Equatable {
        var id: String
        var state: String?
        var quantization: String?
        var maxContext: Int?
        enum CodingKeys: String, CodingKey {
            case id, state, quantization, maxContext = "max_context"
        }
        init(id: String, state: String? = nil, quantization: String? = nil, maxContext: Int? = nil) {
            self.id = id; self.state = state; self.quantization = quantization; self.maxContext = maxContext
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            state = try? c.decodeIfPresent(String.self, forKey: .state)
            quantization = try? c.decodeIfPresent(String.self, forKey: .quantization)
            maxContext = c.decodeFlexibleIntIfPresent(forKey: .maxContext)
        }
    }
    struct ActiveJob: Codable, Sendable, Identifiable, Equatable {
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
        init(id: String, capability: String? = nil, state: String? = nil, model: String? = nil, createdAt: String? = nil, estMemoryMb: Int? = nil) {
            self.id = id; self.capability = capability; self.state = state; self.model = model; self.createdAt = createdAt; self.estMemoryMb = estMemoryMb
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            capability = try? c.decodeIfPresent(String.self, forKey: .capability)
            state = try? c.decodeIfPresent(String.self, forKey: .state)
            model = try? c.decodeIfPresent(String.self, forKey: .model)
            createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
            estMemoryMb = c.decodeFlexibleIntIfPresent(forKey: .estMemoryMb)
        }
    }
    struct Services: Codable, Sendable, Equatable {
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
    init(id: String, state: String? = nil, type: String? = nil, arch: String? = nil,
         quantization: String? = nil, maxContext: Int? = nil, publisher: String? = nil) {
        self.id = id; self.state = state; self.type = type; self.arch = arch
        self.quantization = quantization; self.maxContext = maxContext; self.publisher = publisher
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        arch = try? c.decodeIfPresent(String.self, forKey: .arch)
        quantization = try? c.decodeIfPresent(String.self, forKey: .quantization)
        maxContext = c.decodeFlexibleIntIfPresent(forKey: .maxContext)
        publisher = try? c.decodeIfPresent(String.self, forKey: .publisher)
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
    init(id: String, capability: String? = nil, state: String? = nil, model: String? = nil,
         createdAt: String? = nil, updatedAt: String? = nil, outputPath: String? = nil,
         estMemoryMb: Int? = nil, peakMemoryMb: Int? = nil, error: String? = nil,
         waitReason: String? = nil, attempts: Int? = nil, nextAttemptAt: String? = nil,
         leaseId: String? = nil, cancelRequested: Int? = nil) {
        self.id = id; self.capability = capability; self.state = state; self.model = model
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.outputPath = outputPath
        self.estMemoryMb = estMemoryMb; self.peakMemoryMb = peakMemoryMb; self.error = error
        self.waitReason = waitReason; self.attempts = attempts; self.nextAttemptAt = nextAttemptAt
        self.leaseId = leaseId; self.cancelRequested = cancelRequested
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        capability = try? c.decodeIfPresent(String.self, forKey: .capability)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        outputPath = try? c.decodeIfPresent(String.self, forKey: .outputPath)
        estMemoryMb = c.decodeFlexibleIntIfPresent(forKey: .estMemoryMb)
        peakMemoryMb = c.decodeFlexibleIntIfPresent(forKey: .peakMemoryMb)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        waitReason = try? c.decodeIfPresent(String.self, forKey: .waitReason)
        attempts = c.decodeFlexibleIntIfPresent(forKey: .attempts)
        nextAttemptAt = try? c.decodeIfPresent(String.self, forKey: .nextAttemptAt)
        leaseId = try? c.decodeIfPresent(String.self, forKey: .leaseId)
        cancelRequested = c.decodeFlexibleIntIfPresent(forKey: .cancelRequested)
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

struct Lease: Codable, Sendable, Identifiable, Equatable {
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

struct ModelUsage: Codable, Sendable, Identifiable, Equatable {
    var model: String
    var lastUsedAt: String?
    var peakMemoryMb: Int?
    var loadCount: Int?
    var id: String { model }
    enum CodingKeys: String, CodingKey {
        case model, lastUsedAt = "last_used_at", peakMemoryMb = "peak_memory_mb"
        case loadCount = "load_count"
    }
    init(model: String, lastUsedAt: String? = nil, peakMemoryMb: Int? = nil, loadCount: Int? = nil) {
        self.model = model; self.lastUsedAt = lastUsedAt; self.peakMemoryMb = peakMemoryMb; self.loadCount = loadCount
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = try c.decode(String.self, forKey: .model)
        lastUsedAt = try? c.decodeIfPresent(String.self, forKey: .lastUsedAt)
        peakMemoryMb = c.decodeFlexibleIntIfPresent(forKey: .peakMemoryMb)
        loadCount = c.decodeFlexibleIntIfPresent(forKey: .loadCount)
    }
}
struct UsageEnvelope: Codable, Sendable { var ok: Bool?; var usage: [ModelUsage]? }

struct MemorySample: Codable, Sendable, Identifiable, Equatable {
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
    init(at: String? = nil, freePct: Int? = nil, swapUsedMb: Int? = nil,
         swapGrowthMb: Int? = nil, admissionMb: Int? = nil, compressorPct: Int? = nil,
         pressure: String? = nil) {
        self.at = at; self.freePct = freePct; self.swapUsedMb = swapUsedMb
        self.swapGrowthMb = swapGrowthMb; self.admissionMb = admissionMb
        self.compressorPct = compressorPct; self.pressure = pressure
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = try? c.decodeIfPresent(String.self, forKey: .at)
        pressure = try? c.decodeIfPresent(String.self, forKey: .pressure)
        freePct = c.decodeFlexibleIntIfPresent(forKey: .freePct)
        swapUsedMb = c.decodeFlexibleIntIfPresent(forKey: .swapUsedMb)
        swapGrowthMb = c.decodeFlexibleIntIfPresent(forKey: .swapGrowthMb)
        admissionMb = c.decodeFlexibleIntIfPresent(forKey: .admissionMb)
        compressorPct = c.decodeFlexibleIntIfPresent(forKey: .compressorPct)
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
    struct Entry: Codable, Sendable, Identifiable, Equatable {
        var name: String
        var data: BenchmarkPayload?
        var id: String { name }
    }
    var ok: Bool?
    var benchmarks: [Entry]?
}
struct BenchmarkPayload: Codable, Sendable, Equatable {
    struct Throughput: Codable, Sendable, Equatable {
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
    var explanation: String?
    var privacyBoundary: String?
    var residentHit: Bool?
    var estMb: Int?
    var admissionMb: Int?
    var fallback: Bool?
    var context: Int?
    var warning: String?
    enum CodingKeys: String, CodingKey {
        case model, reason, explanation, fallback, context, warning
        case privacyBoundary = "privacy_boundary"
        case residentHit = "resident_hit"
        case estMb = "est_mb", admissionMb = "admission_mb"
    }
}
struct RouteEnvelope: Codable, Sendable { var ok: Bool?; var decision: RouteDecision? }

// MARK: - Self-Diagnostics

struct DiagnosticsBundle: Codable, Sendable {
    struct Hardware: Codable, Sendable {
        var machine: String?
        var chip: String?
        var cores: Int?
        var ramGb: Double?
        var os: String?
        var diskFreeGb: Double?
        var diskTotalGb: Double?
        enum CodingKeys: String, CodingKey {
            case machine, chip, cores, os
            case ramGb = "ram_gb", diskFreeGb = "disk_free_gb", diskTotalGb = "disk_total_gb"
        }
    }
    struct MCPGovernance: Codable, Sendable {
        var total: Int?
        var approved: Int?
        var unapproved: Int?
    }
    struct Database: Codable, Sendable {
        var exists: Bool?
        var sizeMb: Double?
        var integrity: String?
        var journalMode: String?
        var activeLeases: Int?
        var mcpGovernance: MCPGovernance?
        enum CodingKeys: String, CodingKey {
            case exists, integrity
            case sizeMb = "size_mb"
            case journalMode = "journal_mode"
            case activeLeases = "active_leases"
            case mcpGovernance = "mcp_governance"
        }
    }
    var schemaVersion: String?
    var generatedAt: String?
    var privacyRedacted: Bool?
    var healthStatus: String?
    var hardware: Hardware?
    var database: Database?
    var recommendations: [String]?
    var exportedPath: String?
    enum CodingKeys: String, CodingKey {
        case hardware, database, recommendations
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
        case privacyRedacted = "privacy_redacted"
        case healthStatus = "health_status"
        case exportedPath = "exported_path"
    }
}

struct DiagnosticsEnvelope: Codable, Sendable {
    var ok: Bool?
    var diagnostics: DiagnosticsBundle?
    var exportedPath: String?
    enum CodingKeys: String, CodingKey {
        case ok, diagnostics
        case exportedPath = "exported_path"
    }
}

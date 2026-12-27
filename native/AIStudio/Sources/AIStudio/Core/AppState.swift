import AppKit
import Foundation

enum Workspace: String, CaseIterable, Identifiable, Hashable {
    case overview, liveModels, intelligence, optimizationLab, usage, observability, evalLab, compute, training, experiments, datasets, workflows, chat, developer, optimizationEngine, images, video, threeD, library, voice, transcription, music, audio, knowledge, calculator
    case models, downloads, runtimes, performance, jobs, apiServer, integrations, security, settings, help

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .liveModels: return "Live Models"
        case .intelligence: return "Model Intelligence"
        case .optimizationLab: return "Optimization Lab"
        case .usage: return "Usage"
        case .observability: return "Observability Lab"
        case .evalLab: return "Evaluation Lab"
        case .compute: return "Compute"
        case .training: return "Training"
        case .experiments: return "Experiments & Comfy"
        case .datasets: return "Dataset Lab"
        case .workflows: return "Workflows"
        case .chat: return "Chat"
        case .developer: return "Developer"
        case .optimizationEngine: return "Model Optimization"
        case .images: return "Image Studio"
        case .video: return "Video Studio"
        case .threeD: return "3D Studio"
        case .library: return "Library"
        case .voice: return "Voice Studio"
        case .transcription: return "Transcription"
        case .music: return "Music Studio"
        case .audio: return "Audio Editor"
        case .knowledge: return "Knowledge"
        case .calculator: return "Calculator"
        case .models: return "Model Library"
        case .downloads: return "Downloads"
        case .runtimes: return "Runtimes"
        case .performance: return "Performance"
        case .jobs: return "Jobs"
        case .apiServer: return "API Server"
        case .integrations: return "Integrations"
        case .security: return "Security"
        case .settings: return "Settings"
        case .help: return "Help"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .liveModels: return "bolt.horizontal.circle"
        case .intelligence: return "chart.xyaxis.line"
        case .optimizationLab: return "cpu.fill"
        case .usage: return "chart.bar.xaxis"
        case .observability: return "waveform.path.ecg"
        case .evalLab: return "checkmark.seal"
        case .compute: return "cloud.fill"
        case .training: return "cpu"
        case .experiments: return "flask"
        case .datasets: return "cylinder.split.1x2"
        case .workflows: return "point.3.connected.trianglepath.dotted"
        case .chat: return "bubble.left.and.bubble.right"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .optimizationEngine: return "square.stack.3d.up.fill"
        case .images: return "photo"
        case .video: return "film"
        case .threeD: return "cube.transparent"
        case .library: return "books.vertical.fill"
        case .voice: return "waveform"
        case .transcription: return "text.bubble"
        case .music: return "music.note"
        case .audio: return "slider.horizontal.3"
        case .knowledge: return "books.vertical"
        case .calculator: return "function"
        case .models: return "cube.box"
        case .downloads: return "arrow.down.circle"
        case .runtimes: return "cpu"
        case .performance: return "chart.xyaxis.line"
        case .jobs: return "list.bullet.rectangle"
        case .apiServer: return "network"
        case .integrations: return "puzzlepiece.extension"
        case .security: return "lock.shield"
        case .settings: return "gearshape"
        case .help: return "questionmark.circle"
        }
    }

    static let controlSection: [Workspace] = [.overview, .liveModels, .optimizationEngine, .compute, .training, .datasets, .jobs, .apiServer]
    static let workspaceSection: [Workspace] = [.chat, .developer, .images, .video, .threeD, .voice, .transcription, .music, .library, .knowledge]
    static let systemSection: [Workspace] = [.models, .downloads, .runtimes, .settings, .help]
}

@MainActor
final class AppState: ObservableObject {
    enum Connection: Equatable {
        case connecting, ready, offline(String)
        var isReady: Bool { if case .ready = self { return true }; return false }
    }

    struct ModelOperationStatus: Equatable {
        enum Action: Equatable {
            case loading
            case unloading

            var verb: String {
                switch self {
                case .loading: return "Loading"
                case .unloading: return "Unloading"
                }
            }
        }

        let action: Action
        let modelName: String
        let startedAt: Date
        let estimatedSeconds: Int
        var phase: String
    }

    @Published var connection: Connection = .connecting
    @Published var status: StudioStatus?
    @Published var models: [StudioModel] = []
    @Published var jobs: [Job] = []
    @Published var leases: [Lease] = []
    @Published var usage: [ModelUsage] = []
    @Published var memoryHistory: [MemorySample] = []
    @Published var outputs: [OutputItem] = []
    @Published var benchmarks: [BenchmarksEnvelope.Entry] = []
    @Published var lastError: String?
    @Published var workspace: Workspace = .overview
    @Published var gatewayOn = false
    @Published var musicOn = false
    @Published var optimizationEnabled: Bool = (UserDefaults.standard.object(forKey: "ai.studio.modelOptimization.enabled") as? Bool) ?? true {
        didSet {
            UserDefaults.standard.set(optimizationEnabled, forKey: "ai.studio.modelOptimization.enabled")
        }
    }
    @Published var lowRamMode: Bool = (UserDefaults.standard.object(forKey: "ai.studio.modelOptimization.lowRamMode") as? Bool) ?? true {
        didSet {
            UserDefaults.standard.set(lowRamMode, forKey: "ai.studio.modelOptimization.lowRamMode")
        }
    }
    @Published var powerProfile: String = UserDefaults.standard.string(forKey: "ai.studio.modelOptimization.powerProfile") ?? "balanced" {
        didSet {
            UserDefaults.standard.set(powerProfile, forKey: "ai.studio.modelOptimization.powerProfile")
        }
    }
    @Published var customContextOverride: Int = UserDefaults.standard.integer(forKey: "ai.studio.modelOptimization.customContext") {
        didSet { UserDefaults.standard.set(customContextOverride, forKey: "ai.studio.modelOptimization.customContext") }
    }
    @Published var kvQuantMode: String = UserDefaults.standard.string(forKey: "ai.studio.modelOptimization.kvQuant") ?? "auto" {
        didSet { UserDefaults.standard.set(kvQuantMode, forKey: "ai.studio.modelOptimization.kvQuant") }
    }
    @Published var customEvalBatch: Int = UserDefaults.standard.integer(forKey: "ai.studio.modelOptimization.customEvalBatch") {
        didSet { UserDefaults.standard.set(customEvalBatch, forKey: "ai.studio.modelOptimization.customEvalBatch") }
    }
    @Published var customTTLSeconds: Int = UserDefaults.standard.integer(forKey: "ai.studio.modelOptimization.customTTL") {
        didSet { UserDefaults.standard.set(customTTLSeconds, forKey: "ai.studio.modelOptimization.customTTL") }
    }
    @Published var flashAttentionEnabled: Bool = (UserDefaults.standard.object(forKey: "ai.studio.modelOptimization.flashAttention") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(flashAttentionEnabled, forKey: "ai.studio.modelOptimization.flashAttention") }
    }
    @Published var offloadKVCacheToGPU: Bool = (UserDefaults.standard.object(forKey: "ai.studio.modelOptimization.offloadKV") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(offloadKVCacheToGPU, forKey: "ai.studio.modelOptimization.offloadKV") }
    }
    @Published var unloadOthersOnLoad: Bool = (UserDefaults.standard.object(forKey: "ai.studio.modelOptimization.unloadOthers") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(unloadOthersOnLoad, forKey: "ai.studio.modelOptimization.unloadOthers") }
    }

    var hasCustomOptimizationOverrides: Bool {
        customContextOverride > 0 || kvQuantMode != "auto" || customEvalBatch > 0 || customTTLSeconds > 0 || !flashAttentionEnabled || !offloadKVCacheToGPU
    }

    func resetAdvancedOptimizationOverrides() {
        customContextOverride = 0
        kvQuantMode = "auto"
        customEvalBatch = 0
        customTTLSeconds = 0
        flashAttentionEnabled = true
        offloadKVCacheToGPU = true
        unloadOthersOnLoad = lowRamMode
    }

    var effectivePowerProfile: String {
        if ProcessInfo.processInfo.isLowPowerModeEnabled || thermalState == .serious || thermalState == .critical {
            return "eco"
        }
        return powerProfile
    }

    var optimizationModeTitle: String {
        switch effectivePowerProfile {
        case "ultra_low_ram":
            return "Less RAM · Ultra Low"
        case "eco":
            return "Eco · Min RAM & Battery"
        case "speed":
            return "Speed · Max tok/s"
        case "quality":
            return "Best Results · FP16 KV"
        case "performance":
            return "Performance · Max 2x Context"
        default:
            return "All-Round · Balanced 2x"
        }
    }

    var optimizationModeSubtitle: String {
        switch effectivePowerProfile {
        case "ultra_low_ram":
            return "Smallest RAM footprint · 4K–8K ctx · batch 64 · Flash Attention · auto-unloads in 2m"
        case "eco":
            return "Lowest RAM & battery use · 8K–16K ctx · batch 128 · Flash Attention · auto-unloads in 3m"
        case "speed":
            return "Fastest prompt eval & decode · 12K–32K ctx · batch 1024 · warm 10m TTL"
        case "quality":
            return "Full FP16 KV precision for best reasoning & coding · 32K–64K ctx · batch 512 · 15m TTL"
        case "performance":
            return "Maximum 32K–64K (2x) context & throughput · batch 512 · Flash Attention"
        default:
            return "Best daily mix of low RAM, speed & 16K–24K (2x) context · batch 256 · 5m idle TTL"
        }
    }

    func applyOptimizationPreset(_ preset: String) {
        optimizationEnabled = true
        switch preset {
        case "ultra_low_ram", "min_ram", "less_ram":
            powerProfile = "ultra_low_ram"
            lowRamMode = true
            toast = "Switched to Less RAM (Ultra Low-RAM)"
        case "eco":
            powerProfile = "eco"
            lowRamMode = true
            toast = "Switched to Eco (Min RAM & Battery)"
        case "speed", "max_speed":
            powerProfile = "speed"
            lowRamMode = false
            toast = "Switched to Speed (Max tok/s)"
        case "quality", "results", "max_quality":
            powerProfile = "quality"
            lowRamMode = false
            toast = "Switched to Best Results (FP16 KV · Max Quality)"
        case "performance":
            powerProfile = "performance"
            lowRamMode = false
            toast = "Switched to Performance (Max 2x Context)"
        default:
            powerProfile = "balanced"
            lowRamMode = true
            toast = "Switched to All-Round (Balanced 2x)"
        }
        unloadOthersOnLoad = lowRamMode
        Task {
            _ = await ServiceManager.shared.runEngineCLI(["set_profile", powerProfile])
        }
    }

    func syncOptimizationConfig() {
        let effective: String
        switch powerProfile {
        case "ultra_low_ram", "eco", "speed", "quality":
            effective = powerProfile
        case "performance" where !lowRamMode:
            effective = "performance"
        default:
            effective = "balanced"
        }
        Task {
            _ = await ServiceManager.shared.runEngineCLI(["set_profile", effective])
        }
    }

    @Published var experienceMode: String = UserDefaults.standard.string(forKey: "ai.studio.ui.experienceMode") ?? "beginner" {
        didSet {
            UserDefaults.standard.set(experienceMode, forKey: "ai.studio.ui.experienceMode")
        }
    }
    @Published var showOnboarding: Bool = !UserDefaults.standard.bool(forKey: "ai.studio.onboarding.completed")
    @Published var busyLabels: Set<String> = []
    @Published var activeModelOperation: ModelOperationStatus?
    @Published var toast: String?
    @Published var usageModelFilter: String?
    @Published var usageClientFilter: String?
    @Published var pendingChatModel: String?
    @Published var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState

    private var pollTask: Task<Void, Never>?
    private var thermalObserver: NSObjectProtocol?
    private var lastRefresh = Date.distantPast
    private var consecutiveTransportFailures = 0
    private var lastAutoRecovery = Date.distantPast
    private var recoveringBackend = false

    var api: APIClient { APIClient.shared }

    func start() async {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--workspace"), i + 1 < args.count,
           let requested = Workspace(rawValue: args[i + 1]) {
            workspace = requested
        }
        if let i = args.firstIndex(of: "--theme"), i + 1 < args.count,
           let preset = ThemePreset(rawValue: args[i + 1]) {
            ThemeState.shared.preset = preset
        }
        if let i = args.firstIndex(of: "--appearance"), i + 1 < args.count,
           let appearance = ThemeAppearance(rawValue: args[i + 1]) {
            ThemeState.shared.appearance = appearance
        }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.thermalState = ProcessInfo.processInfo.thermalState
                }
            }
        }
        connection = .connecting
        let up = await ServiceManager.shared.ensureBackend()
        if up { await refresh(full: true) } else {
            connection = .offline("The Studio backend could not be started. Use ai-studio doctor in Terminal.")
        }
        startPolling()
    }

    nonisolated static func pollingInterval(
        isActive: Bool,
        hasActiveJobs: Bool,
        workspace: Workspace,
        lowPower: Bool,
        thermalState: ProcessInfo.ThermalState
    ) -> UInt64 {
        let baseInterval: UInt64
        if !isActive {
            baseInterval = hasActiveJobs ? 12 : 60
        } else if hasActiveJobs {
            baseInterval = (thermalState == .serious || thermalState == .critical) ? 5 : 3
        } else if workspace == .overview || workspace == .liveModels {
            baseInterval = 15
        } else {
            baseInterval = 25
        }
        var interval = baseInterval
        switch thermalState {
        case .fair:
            interval = max(interval + 2, (interval * 3) / 2)
        case .serious, .critical:
            interval = interval * 2
        default:
            break
        }
        if lowPower { interval = interval * 2 }
        return min(interval, 180)
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let hasActiveJobs = self.jobs.contains(where: { j in
                    let st = (j.state ?? "").lowercased()
                    return st == "running" || st == "queued" || st == "pending"
                })
                let thermal = ProcessInfo.processInfo.thermalState
                if self.thermalState != thermal { self.thermalState = thermal }
                let isActive = NSApplication.shared.isActive
                let interval = Self.pollingInterval(
                    isActive: isActive,
                    hasActiveJobs: hasActiveJobs,
                    workspace: self.workspace,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled || self.powerProfile == "eco",
                    thermalState: thermal
                )
                try? await Task.sleep(nanoseconds: interval * 1_000_000_000)
                await self.refresh(full: false)
            }
        }
    }

    func refresh(full: Bool = true) async {
        guard Date().timeIntervalSince(lastRefresh) > 0.6 || full else { return }
        lastRefresh = Date()
        do {
            async let statusTask = api.status()
            async let modelsTask = api.models()
            async let jobsTask = api.jobs()
            async let leasesTask = api.leases()
            async let gwTask = ServiceManager.shared.gatewayUp()
            let s = try await statusTask
            if status != s { status = s }
            let newModels = try await modelsTask
            if models != newModels { models = newModels }
            let newJobs = try await jobsTask
            if jobs != newJobs { jobs = newJobs }
            let newLeases = try await leasesTask
            if leases != newLeases { leases = newLeases }
            let newGw = await gwTask
            if gatewayOn != newGw { gatewayOn = newGw }
            let wasOffline = !connection.isReady
            if connection != .ready { connection = .ready }
            consecutiveTransportFailures = 0
            if lastError != nil { lastError = nil }
            if wasOffline {
                Task { await MCPToolBridge.shared.sync() }
            }
            if s.worker == false,
               !recoveringBackend,
               Date().timeIntervalSince(lastAutoRecovery) > 60 {
                Task { await self.recoverWorkerAutomatically() }
            }
            if full && workspace == .overview {
                Task { [weak self] in
                    guard let self, let mem = try? await self.api.memory() else { return }
                    var nextHistory = (mem.history ?? []) + [mem.current].compactMap { $0 }
                    if nextHistory.count > 240 { nextHistory.removeFirst(nextHistory.count - 240) }
                    if self.memoryHistory != nextHistory { self.memoryHistory = nextHistory }
                }
            }
        } catch let error as APIError {
            if case .transport = error {
                consecutiveTransportFailures += 1
                connection = .offline(error.localizedDescription)
                if consecutiveTransportFailures >= 2,
                   !recoveringBackend,
                   Date().timeIntervalSince(lastAutoRecovery) > 60 {
                    Task { await self.recoverBackendAutomatically() }
                }
            } else {
                lastError = error.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func recoverWorkerAutomatically() async {
        guard !recoveringBackend else { return }
        recoveringBackend = true
        lastAutoRecovery = Date()
        defer { recoveringBackend = false }
        let up = await ServiceManager.shared.ensureBackend()
        if up {
            toast = "Studio worker restarted"
            await refresh(full: true)
        }
    }

    private func recoverBackendAutomatically() async {
        guard !recoveringBackend else { return }
        recoveringBackend = true
        lastAutoRecovery = Date()
        defer { recoveringBackend = false }
        connection = .connecting
        let up = await ServiceManager.shared.ensureBackend()
        if up {
            toast = "Backend reconnected automatically"
            lastError = nil
            await refresh(full: true)
            await MCPToolBridge.shared.sync()
        } else {
            connection = .offline("Backend unreachable. Click Restart Backend or run ai-studio-candidate start.")
        }
    }

    func restartBackend() async {
        guard !recoveringBackend else { return }
        recoveringBackend = true
        defer { recoveringBackend = false }
        connection = .connecting
        toast = "Restarting Studio backend…"
        _ = await ServiceManager.shared.run(["restart"])
        let up = await ServiceManager.shared.ensureBackend()
        if up {
            toast = "Studio backend online"
            lastError = nil
            await refresh(full: true)
            await MCPToolBridge.shared.sync()
        } else {
            connection = .offline("Backend restart did not become healthy.")
            lastError = "Backend restart failed — check candidate/logs/worker.log"
        }
    }

    // MARK: Actions

    func loadModel(
        _ model: String,
        context: Int,
        lowRam: Bool? = nil,
        powerProfile overrideProfile: String? = nil,
        flashAttention: Bool = true,
        evalBatchSize: Int? = nil
    ) async {
        let estSec = estimatedLoadSeconds(for: model)
        busyLabels.insert("load:\(model)")
        activeModelOperation = ModelOperationStatus(
            action: .loading,
            modelName: model,
            startedAt: Date(),
            estimatedSeconds: estSec,
            phase: "Preparing model…"
        )
        defer {
            busyLabels.remove("load:\(model)")
            if activeModelOperation?.modelName == model && activeModelOperation?.action == .loading {
                activeModelOperation = nil
            }
        }
        do {
            let isAPIUp = await ServiceManager.shared.apiUp()
            if status?.worker == false || !isAPIUp {
                toast = "Starting Studio backend & LM Studio…"
                _ = await ServiceManager.shared.ensureBackend()
            }
            let thermal = ProcessInfo.processInfo.thermalState
            let macLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            var effectiveProfile = overrideProfile ?? powerProfile
            if macLowPower || thermal == .serious || thermal == .critical {
                effectiveProfile = "eco"
            }
            let effectiveLowRam = (lowRam ?? lowRamMode) || effectiveProfile == "eco" || effectiveProfile == "ultra_low_ram"
            let effectiveTTL: Int = customTTLSeconds > 0 ? customTTLSeconds : {
                switch effectiveProfile {
                case "ultra_low_ram": return 120
                case "eco": return 180
                case "speed": return 600
                case "quality": return 900
                default: return effectiveLowRam ? 300 : 600
                }
            }()
            let effectiveBatch: Int = evalBatchSize ?? (customEvalBatch > 0 ? customEvalBatch : {
                switch effectiveProfile {
                case "ultra_low_ram": return 64
                case "eco": return 128
                case "speed": return 1024
                case "quality": return 512
                default: return effectiveLowRam ? 256 : 512
                }
            }())
            let effectiveKVQuant: String? = kvQuantMode == "auto" ? nil : kvQuantMode
            let effectiveUnloadOthers = effectiveLowRam || unloadOthersOnLoad
            let job: String
            do {
                job = try await api.load(
                    model: model,
                    context: context,
                    parallel: 1,
                    ttl: effectiveTTL,
                    lowRam: effectiveLowRam,
                    powerProfile: effectiveProfile,
                    flashAttention: flashAttention,
                    evalBatchSize: effectiveBatch,
                    offloadKVCacheToGPU: offloadKVCacheToGPU,
                    kvCacheQuantization: effectiveKVQuant,
                    unloadOthers: effectiveUnloadOthers
                )
            } catch {
                _ = await ServiceManager.shared.ensureBackend()
                job = try await api.load(
                    model: model,
                    context: context,
                    parallel: 1,
                    ttl: effectiveTTL,
                    lowRam: effectiveLowRam,
                    powerProfile: effectiveProfile,
                    flashAttention: flashAttention,
                    evalBatchSize: effectiveBatch,
                    offloadKVCacheToGPU: offloadKVCacheToGPU,
                    kvCacheQuantization: effectiveKVQuant,
                    unloadOthers: effectiveUnloadOthers
                )
            }
            activeModelOperation?.phase = effectiveLowRam ? "Loading weights (Low-RAM)…" : "Loading weights into memory…"
            await refresh()
            let result = try await api.waitJob(job, timeout: 90)
            if result.state == "COMPLETED" {
                toast = "Loaded \(model) (AI Studio Native Engine)"
                lastError = nil
            } else if result.state == "FAILED" {
                let detail = result.error.isEmpty ? "Model load failed" : result.error
                lastError = "Load failed for \(model): \(detail)"
            } else if result.state == "WAITING_FOR_MEMORY" || result.state == "WAITING_FOR_LEASE" {
                toast = "Load deferred: \(result.reason)"
            } else {
                toast = "Load queued for \(model)"
            }
            await refresh(full: true)
        } catch { lastError = error.localizedDescription }
    }

    func unloadAll(force: Bool = false) async {
        busyLabels.insert("unload")
        activeModelOperation = ModelOperationStatus(
            action: .unloading,
            modelName: "all models",
            startedAt: Date(),
            estimatedSeconds: 3,
            phase: "Releasing memory…"
        )
        defer {
            busyLabels.remove("unload")
            if activeModelOperation?.action == .unloading && activeModelOperation?.modelName == "all models" {
                activeModelOperation = nil
            }
        }
        do {
            try await api.unload(force: force)
            toast = force ? "All models unloaded" : "Studio models unloaded"
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    func unload(_ model: String, force: Bool = false) async {
        busyLabels.insert("unload:\(model)")
        activeModelOperation = ModelOperationStatus(
            action: .unloading,
            modelName: model,
            startedAt: Date(),
            estimatedSeconds: 3,
            phase: "Releasing memory…"
        )
        defer {
            busyLabels.remove("unload:\(model)")
            if activeModelOperation?.modelName == model && activeModelOperation?.action == .unloading {
                activeModelOperation = nil
            }
        }
        do {
            let job = try await api.unload(model: model, force: force)
            let result = try await api.waitJob(job, timeout: 25)
            if result.state == "WAITING_FOR_LEASE" {
                toast = "Unload deferred: \(result.reason)"
            } else if result.state == "COMPLETED" {
                toast = "Unload complete for \(model)"
            } else {
                toast = "Unload requested for \(model)"
            }
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    /// Resolves a studio model ID if currently loaded with AI Studio's native optimization engine.
    func resolvedOptimizedModelID(for modelID: String) -> String? {
        guard optimizationEnabled else { return nil }
        return ServiceManager.matchedOptimizedModelID(modelID, available: loadedModels.map(\.id))
    }

    /// Returns true if the given model is currently loaded and operating with AI Studio's native optimization engine.
    func isModelOptimized(_ modelID: String) -> Bool {
        resolvedOptimizedModelID(for: modelID) != nil
    }

    /// Toggles AI Studio's built-in Native Model Optimization engine on or off.
    func setOptimizationEnabled(_ enabled: Bool) async {
        optimizationEnabled = enabled
        if enabled {
            lowRamMode = true
            toast = "AI Studio Native Optimization Engine enabled (Low-RAM + 2x Context)"
        } else {
            toast = "Native Optimization Engine set to Standard Mode"
        }
    }

    /// Quick load respects the global Low-RAM, Power Profile, and 2x Adaptive Context settings.
    func quickLoad(_ model: String, context: Int = 0) async {
        let thermal = ProcessInfo.processInfo.thermalState
        let macLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let effectiveContext: Int
        if context <= 0 {
            effectiveContext = customContextOverride // Honors custom override or 0 for adaptive 2x context
        } else if macLowPower || thermal == .serious || thermal == .critical || powerProfile == "eco" {
            effectiveContext = min(context, 16_384)
        } else if powerProfile == "ultra_low_ram" {
            effectiveContext = min(context, 8_192)
        } else if lowRamMode {
            effectiveContext = min(context, 24_576)
        } else {
            effectiveContext = context
        }
        await loadModel(model, context: effectiveContext)
    }

    /// Launches a model using AI Studio's built-in Native Optimization Engine (adaptive profile + context + Flash Attention + custom overrides).
    @discardableResult
    func launchOptimizedModel(_ model: String) async -> String {
        if !optimizationEnabled { optimizationEnabled = true }
        await loadModel(
            model,
            context: customContextOverride,
            lowRam: lowRamMode,
            powerProfile: effectivePowerProfile,
            flashAttention: flashAttentionEnabled,
            evalBatchSize: customEvalBatch > 0 ? customEvalBatch : nil
        )
        return lastError ?? "Loaded \(model) with AI Studio Native Engine (\(optimizationModeTitle))"
    }

    func unloadOptimizedModel(_ model: String? = nil) async {
        let trimmed = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            await unloadAll(force: true)
        } else {
            await unload(trimmed, force: true)
        }
    }

    func activeJob(for model: String) -> Job? {
        jobs.first { $0.model == model && !$0.isTerminal }
    }

    func openInChat(_ model: String) {
        pendingChatModel = model
        workspace = .chat
    }

    func cancel(_ job: Job) async {
        do {
            try await api.cancel(job.id)
            toast = "Cancel requested for \(job.id)"
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    func setMode(_ mode: String) async {
        do {
            try await api.setMode(mode)
            toast = "Mode change queued: \(mode)"
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    private func estimatedLoadSeconds(for modelID: String) -> Int {
        if let peakMb = usage.first(where: { $0.model == modelID })?.peakMemoryMb, peakMb > 0 {
            if peakMb < 3_000 { return 3 }
            if peakMb < 8_000 { return 6 }
            if peakMb < 18_000 { return 12 }
            return 20
        }
        let lower = modelID.lowercased()
        if lower.contains("70b") || lower.contains("72b") { return 22 }
        if lower.contains("32b") || lower.contains("27b") || lower.contains("30b") { return 14 }
        if lower.contains("14b") || lower.contains("12b") || lower.contains("13b") { return 9 }
        if lower.contains("7b") || lower.contains("8b") || lower.contains("9b") { return 6 }
        if lower.contains("1b") || lower.contains("2b") || lower.contains("3b") || lower.contains("4b") { return 3 }
        return 5
    }

    var loadedModels: [StudioStatus.LoadedModel] { status?.modelsLoaded ?? [] }
    var activeJobs: [StudioStatus.ActiveJob] { status?.activeJobs ?? [] }
    var waitingJobs: [Job] { jobs.filter { $0.state == "WAITING_FOR_MEMORY" || $0.state == "WAITING_FOR_LEASE" } }
}

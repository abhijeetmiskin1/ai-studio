import AppKit
import Foundation

enum Workspace: String, CaseIterable, Identifiable, Hashable {
    case overview, liveModels, intelligence, optimizationLab, usage, observability, evalLab, compute, training, experiments, datasets, workflows, chat, developer, magnitude, images, video, threeD, library, voice, transcription, music, audio, knowledge, calculator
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
        case .magnitude: return "Model Optimization"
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
        case .magnitude: return "square.stack.3d.up.fill"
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

    static let controlSection: [Workspace] = [.overview, .liveModels, .optimizationLab, .magnitude, .compute, .training, .datasets, .jobs, .apiServer]
    static let workspaceSection: [Workspace] = [.chat, .developer, .images, .video, .threeD, .voice, .transcription, .music, .library, .knowledge]
    static let systemSection: [Workspace] = [.models, .downloads, .runtimes, .settings, .help]
}

@MainActor
final class AppState: ObservableObject {
    enum Connection: Equatable {
        case connecting, ready, offline(String)
        var isReady: Bool { if case .ready = self { return true }; return false }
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
    @Published var magnitudeOn = false
    @Published var magnitudeModels: [String] = []
    @Published var magnitudeAvailableModels: [String] = []
    @Published var optimizationEnabled: Bool = UserDefaults.standard.bool(forKey: "ai.studio.modelOptimization.enabled") {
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

    var effectivePowerProfile: String {
        if ProcessInfo.processInfo.isLowPowerModeEnabled || thermalState == .serious || thermalState == .critical {
            return "eco"
        }
        return powerProfile
    }

    var optimizationModeTitle: String {
        if effectivePowerProfile == "eco" {
            return "Eco · Min RAM & Battery"
        }
        if lowRamMode {
            return "Low-RAM · 2x Context"
        }
        return "Performance · Max 2x Context"
    }

    var optimizationModeSubtitle: String {
        if effectivePowerProfile == "eco" {
            return "Lowest RAM & battery use · 8K–16K context · Flash Attention · auto-unloads idle models in 3m"
        }
        if lowRamMode {
            return "Saves ~2.4 GB RAM with 16K–24K (2x) context · Flash Attention · auto-evicts idle models"
        }
        return "Maximum 32K–64K (2x) context & throughput · Flash Attention · 512 eval batch"
    }

    func applyOptimizationPreset(_ preset: String) {
        switch preset {
        case "eco":
            powerProfile = "eco"
            lowRamMode = true
            toast = "Switched to Eco (Min RAM & Battery)"
        case "performance":
            powerProfile = "performance"
            lowRamMode = false
            toast = "Switched to Performance (Max 2x Context)"
        default:
            powerProfile = "balanced"
            lowRamMode = true
            toast = "Switched to Balanced (Low-RAM + 2x Context)"
        }
    }
    @Published var experienceMode: String = UserDefaults.standard.string(forKey: "ai.studio.ui.experienceMode") ?? "beginner" {
        didSet {
            UserDefaults.standard.set(experienceMode, forKey: "ai.studio.ui.experienceMode")
        }
    }
    @Published var showOnboarding: Bool = !UserDefaults.standard.bool(forKey: "ai.studio.onboarding.completed")
    @Published var busyLabels: Set<String> = []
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
        // Hidden launch arguments used for reproducible screenshots and support.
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
            async let magnitudeTask = ServiceManager.shared.magnitudeUp()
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
            let wasMagOn = magnitudeOn
            let magUp = await magnitudeTask
            if magnitudeOn != magUp { magnitudeOn = magUp }
            if magUp {
                let newMagModels = await ServiceManager.shared.magnitudeModels()
                if magnitudeModels != newMagModels { magnitudeModels = newMagModels }
                if full || !wasMagOn || magnitudeAvailableModels.isEmpty {
                    let newMagAvail = await ServiceManager.shared.magnitudeAvailableModels()
                    if magnitudeAvailableModels != newMagAvail { magnitudeAvailableModels = newMagAvail }
                }
            } else {
                if !magnitudeModels.isEmpty { magnitudeModels = [] }
                if !magnitudeAvailableModels.isEmpty { magnitudeAvailableModels = [] }
            }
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
                if let mem = try? await api.memory() {
                    var nextHistory = (mem.history ?? []) + [mem.current].compactMap { $0 }
                    if nextHistory.count > 240 { nextHistory.removeFirst(nextHistory.count - 240) }
                    if memoryHistory != nextHistory { memoryHistory = nextHistory }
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
        busyLabels.insert("load:\(model)")
        defer { busyLabels.remove("load:\(model)") }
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
            let effectiveLowRam = (lowRam ?? lowRamMode) || effectiveProfile == "eco"
            let effectiveTTL = effectiveProfile == "eco" ? 180 : (effectiveLowRam ? 300 : 600)
            let effectiveBatch = evalBatchSize ?? (effectiveProfile == "eco" ? 128 : (effectiveLowRam ? 256 : 512))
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
                    unloadOthers: effectiveLowRam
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
                    unloadOthers: effectiveLowRam
                )
            }
            toast = effectiveLowRam ? "Loading \(model) in Low-RAM (\(effectiveProfile)) mode…" : "Loading \(model)…"
            await refresh()
            let result = try await api.waitJob(job, timeout: 90)
            if result.state == "COMPLETED" {
                toast = "Loaded \(model)"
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
        defer { busyLabels.remove("unload") }
        do {
            try await api.unload(force: force)
            toast = force ? "Unload queued (all standard models)" : "Unload queued (studio-owned models only)"
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    func unload(_ model: String, force: Bool = false) async {
        busyLabels.insert("unload:\(model)")
        defer { busyLabels.remove("unload:\(model)") }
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

    /// Resolves a studio model ID to the exact model ID currently active in the
    /// tiered VRAM/RAM/NVMe optimization engine, or `nil` if not active there.
    func resolvedOptimizedModelID(for modelID: String) -> String? {
        guard magnitudeOn else { return nil }
        return ServiceManager.matchedOptimizedModelID(modelID, available: magnitudeModels)
    }

    /// Returns true if the given model is currently loaded and operating on the
    /// tiered VRAM/RAM/NVMe optimization engine.
    func isModelOptimized(_ modelID: String) -> Bool {
        resolvedOptimizedModelID(for: modelID) != nil
    }

    /// Toggles AI Studio's native Model Optimization mode on or off.
    func setOptimizationEnabled(_ enabled: Bool) async {
        optimizationEnabled = enabled
        if enabled {
            if !magnitudeOn {
                if await ServiceManager.shared.magnitudeInstalled() {
                    toast = "Enabling Model Optimization engine…"
                    _ = await ServiceManager.shared.startMagnitude()
                }
                magnitudeOn = await ServiceManager.shared.magnitudeUp()
            }
            if await ServiceManager.shared.magnitudeInstalled() {
                _ = await ServiceManager.shared.runMagnitudeCLI(["models", "folders", "enable", "lm-studio"])
            }
            await ServiceManager.shared.invalidateMagnitudeLoadedCache()
            magnitudeModels = magnitudeOn ? await ServiceManager.shared.magnitudeModels(force: true) : []
            magnitudeAvailableModels = magnitudeOn ? await ServiceManager.shared.magnitudeAvailableModels() : []
            if magnitudeOn {
                toast = "Model Optimization enabled (tiered VRAM / RAM / NVMe)"
            } else {
                toast = "Model Optimization enabled — install runtime in Model Optimization tab to start"
            }
        } else {
            if await ServiceManager.shared.magnitudeInstalled() {
                _ = await ServiceManager.shared.stopMagnitude()
                await ServiceManager.shared.invalidateMagnitudeLoadedCache()
                magnitudeOn = await ServiceManager.shared.magnitudeUp()
                magnitudeModels = magnitudeOn ? await ServiceManager.shared.magnitudeModels(force: true) : []
                magnitudeAvailableModels = magnitudeOn ? await ServiceManager.shared.magnitudeAvailableModels() : []
            }
            toast = "Model Optimization turned off (using standard runtime)"
        }
    }

    /// Quick load respects the global Low-RAM, Power Profile, and Optimized
    /// toggles, using adaptive context sizing (0 = backend model-size-aware
    /// default) instead of allocating a fixed 32K KV cache.
    func quickLoad(_ model: String, context: Int = 0) async {
        let thermal = ProcessInfo.processInfo.thermalState
        let macLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let effectiveContext: Int
        if context <= 0 {
            effectiveContext = 0 // Backend selects optimal 2x adaptive context for this model size & profile
        } else if macLowPower || thermal == .serious || thermal == .critical || powerProfile == "eco" {
            effectiveContext = min(context, 16_384)
        } else if lowRamMode {
            effectiveContext = min(context, 24_576)
        } else {
            effectiveContext = context
        }
        if optimizationEnabled {
            let ok = await launchOptimizedModelWithStatus(model)
            if !ok {
                toast = "Optimized load unavailable for \(model) — loading via LM Studio Low-RAM…"
                lastError = nil
                await loadModel(model, context: effectiveContext)
            }
        } else {
            await loadModel(model, context: effectiveContext)
        }
    }

    /// Launches and operates a model using AI Studio's native tiered VRAM/RAM/NVMe
    /// optimization engine.
    @discardableResult
    func launchOptimizedModel(_ model: String) async -> String {
        let result = await launchOptimizedModelInternal(model)
        return result.detail
    }

    private func launchOptimizedModelWithStatus(_ model: String) async -> Bool {
        let result = await launchOptimizedModelInternal(model)
        return result.ok
    }

    private func launchOptimizedModelInternal(_ model: String) async -> (ok: Bool, detail: String) {
        busyLabels.insert("magnitude:\(model)")
        defer { busyLabels.remove("magnitude:\(model)") }
        if !optimizationEnabled { optimizationEnabled = true }
        if !magnitudeOn {
            if await ServiceManager.shared.magnitudeInstalled() {
                toast = "Starting Model Optimization engine…"
                _ = await ServiceManager.shared.startMagnitude()
            }
            magnitudeOn = await ServiceManager.shared.magnitudeUp()
        }
        if await ServiceManager.shared.magnitudeInstalled() {
            // Ensure Magnitude indexes LM Studio's local model folder before resolving IDs.
            _ = await ServiceManager.shared.runMagnitudeCLI(["models", "folders", "enable", "lm-studio"])
            toast = "Loading \(model) in Optimized Mode…"
            let resolvedID = await ServiceManager.shared.resolveOptimizedModelID(model)
            var res = await ServiceManager.shared.runMagnitudeCLI(["models", "load", resolvedID])
            if res.code != 0 {
                let lower = res.output.lowercased()
                if lower.contains("no magnitude service") || lower.contains("reconnect") || lower.contains("econnrefused") {
                    _ = await ServiceManager.shared.startMagnitude()
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    res = await ServiceManager.shared.runMagnitudeCLI(["models", "load", resolvedID])
                } else if resolvedID != model {
                    res = await ServiceManager.shared.runMagnitudeCLI(["models", "load", model])
                }
            }
            await ServiceManager.shared.invalidateMagnitudeLoadedCache()
            magnitudeOn = await ServiceManager.shared.magnitudeUp()
            magnitudeModels = magnitudeOn ? await ServiceManager.shared.magnitudeModels(force: true) : []
            magnitudeAvailableModels = magnitudeOn ? await ServiceManager.shared.magnitudeAvailableModels() : []
            let detail = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if res.code == 0 {
                toast = "Loaded \(resolvedID) in Optimized Mode — ready in Chat & API"
                lastError = nil
                return (true, detail)
            } else {
                toast = "Could not load \(resolvedID) directly — see error banner"
                lastError = detail.isEmpty ? "Optimized load failed for \(resolvedID) (exit \(res.code))" : detail
                return (false, detail)
            }
        } else if magnitudeOn {
            magnitudeModels = await ServiceManager.shared.magnitudeModels(force: true)
            magnitudeAvailableModels = await ServiceManager.shared.magnitudeAvailableModels()
            toast = "Optimization engine active — install runtime CLI in Model Optimization to load \(model)"
            workspace = .magnitude
            return (false, "")
        } else {
            toast = "Install the Optimization runtime in Model Optimization to launch \(model)"
            workspace = .magnitude
            return (false, "")
        }
    }

    func unloadOptimizedModel(_ model: String? = nil) async {
        let trimmed = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let target: String? = trimmed.isEmpty ? nil : (resolvedOptimizedModelID(for: trimmed) ?? trimmed)
        let busyKey = target.map { "magnitude:unload:\($0)" } ?? "magnitude:unload"
        busyLabels.insert("magnitude:unload")
        busyLabels.insert(busyKey)
        defer {
            busyLabels.remove("magnitude:unload")
            busyLabels.remove(busyKey)
        }
        guard await ServiceManager.shared.magnitudeInstalled() else {
            toast = "Install the Optimization CLI in Model Optimization to unload models"
            return
        }
        if let target {
            let res = await ServiceManager.shared.runMagnitudeCLI(["models", "stop", target])
            if res.code != 0 && magnitudeModels.count <= 1 {
                _ = await ServiceManager.shared.runMagnitudeCLI(["models", "stop"])
            }
        } else {
            _ = await ServiceManager.shared.runMagnitudeCLI(["models", "stop"])
        }
        await ServiceManager.shared.invalidateMagnitudeLoadedCache()
        magnitudeOn = await ServiceManager.shared.magnitudeUp()
        magnitudeModels = magnitudeOn ? await ServiceManager.shared.magnitudeModels(force: true) : []
        magnitudeAvailableModels = magnitudeOn ? await ServiceManager.shared.magnitudeAvailableModels() : []
        toast = target.map { "Unloaded optimized model \($0)" } ?? "Unloaded optimized models"
    }

    func launchWithMagnitude(_ model: String) async {
        await launchOptimizedModel(model)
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

    var loadedModels: [StudioStatus.LoadedModel] { status?.modelsLoaded ?? [] }
    var activeJobs: [StudioStatus.ActiveJob] { status?.activeJobs ?? [] }
    var waitingJobs: [Job] { jobs.filter { $0.state == "WAITING_FOR_MEMORY" || $0.state == "WAITING_FOR_LEASE" } }
}

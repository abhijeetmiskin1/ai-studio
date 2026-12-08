import AppKit
import Foundation

enum Workspace: String, CaseIterable, Identifiable, Hashable {
    case overview, liveModels, usage, observability, evalLab, compute, training, experiments, datasets, workflows, chat, developer, images, video, threeD, library, voice, transcription, music, audio, knowledge, calculator
    case models, downloads, runtimes, performance, jobs, apiServer, integrations, security, settings, help

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .liveModels: return "Live Models"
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

    static let controlSection: [Workspace] = [.overview, .liveModels, .performance, .usage, .observability, .evalLab, .compute, .training, .experiments, .datasets, .workflows, .jobs]
    static let workspaceSection: [Workspace] = [
        .chat, .developer, .images, .video, .threeD, .library, .voice, .transcription,
        .music, .audio, .knowledge, .calculator,
    ]
    static let systemSection: [Workspace] = [
        .models, .downloads, .runtimes, .apiServer, .integrations, .security, .settings, .help,
    ]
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
    @Published var busyLabels: Set<String> = []
    @Published var toast: String?
    @Published var usageModelFilter: String?
    @Published var usageClientFilter: String?
    @Published var pendingChatModel: String?

    private var pollTask: Task<Void, Never>?
    private var lastRefresh = Date.distantPast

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
        connection = .connecting
        let up = await ServiceManager.shared.ensureBackend()
        if up { await refresh(full: true) } else {
            connection = .offline("The Studio backend could not be started. Use ai-studio doctor in Terminal.")
        }
        startPolling()
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval: UInt64
                if !NSApplication.shared.isActive {
                    interval = 20
                } else if self.workspace == .performance || self.workspace == .overview {
                    interval = 2
                } else {
                    interval = 6
                }
                try? await Task.sleep(nanoseconds: interval * 1_000_000_000)
                await self.refresh(full: self.workspace == .performance)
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
            let s = try await statusTask
            status = s
            models = try await modelsTask
            jobs = try await jobsTask
            leases = try await leasesTask
            connection = .ready
            lastError = nil
            gatewayOn = await ServiceManager.shared.gatewayUp()
            musicOn = await ServiceManager.shared.musicUp()
            if full {
                usage = (try? await api.usage()) ?? usage
                async let memTask = api.memory()
                if let mem = try? await memTask {
                    memoryHistory = (mem.history ?? []) + [mem.current].compactMap { $0 }
                    if memoryHistory.count > 240 { memoryHistory.removeFirst(memoryHistory.count - 240) }
                }
                outputs = (try? await api.outputs()) ?? outputs
                benchmarks = (try? await api.benchmarks()) ?? benchmarks
            }
        } catch let error as APIError {
            if case .transport = error { connection = .offline(error.localizedDescription) }
            else { lastError = error.localizedDescription }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Actions

    func loadModel(_ model: String, context: Int) async {
        busyLabels.insert("load:\(model)")
        defer { busyLabels.remove("load:\(model)") }
        do {
            _ = try await api.load(model: model, context: context)
            toast = "Load queued for \(model)"
            await refresh()
        } catch { lastError = error.localizedDescription }
    }

    func unloadAll() async {
        busyLabels.insert("unload")
        defer { busyLabels.remove("unload") }
        do {
            try await api.unload()
            toast = "Unload queued (studio-owned models only)"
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

    /// Quick load uses the studio default context; advanced load stays in the
    /// Model Library sheet.
    func quickLoad(_ model: String, context: Int = 8192) async {
        await loadModel(model, context: context)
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

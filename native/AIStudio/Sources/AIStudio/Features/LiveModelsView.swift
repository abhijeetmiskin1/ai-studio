import AppKit
import SwiftUI

struct LiveModelsView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var registry = RegistryStore.shared
    @State private var search = ""
    @State private var showOnDemand = true
    @State private var detailModel: StudioModel?
    @State private var forceUnloadModel: String?
    @State private var activityModel: StudioModel?
    @State private var activities: [String: APIClient.ModelActivity] = [:]
    @State private var showImportSheet = false
    @State private var diskModels: [StudioModel] = []

    private var loaded: [StudioModel] {
        state.models.filter { $0.isLoaded }
    }
    /// Studio models plus registry entries that the LM Studio runtime does not
    /// list (image, music, speech, transcription). Without this merge the page
    /// would claim only eight of the fourteen installed models exist.
    private var registryOnly: [StudioModel] {
        let runtimeIDs = Set(state.models.map(\.id))
        return registry.models
            .filter { !runtimeIDs.contains($0.id) }
            .filter { model in
                let tasks = model.tasks ?? []
                return !tasks.contains("text_to_video") && !tasks.contains("image_to_3d")
            }
            .map {
                StudioModel(id: $0.id, state: "not-loaded", type: nil, arch: nil,
                            quantization: $0.quant, maxContext: nil, publisher: $0.publisher)
            }
    }
    private var allModels: [StudioModel] {
        let existing = state.models + registryOnly
        var seenIDs = Set(existing.map { $0.id.lowercased() })
        var seenBases = Set(existing.map { ($0.id.split(separator: "/").last.map(String.init) ?? $0.id).lowercased() })
        let extraDisk = diskModels.filter { dm in
            let lid = dm.id.lowercased()
            let base = (dm.id.split(separator: "/").last.map(String.init) ?? dm.id).lowercased()
            guard !seenIDs.contains(lid), !seenBases.contains(base) else { return false }
            seenIDs.insert(lid)
            seenBases.insert(base)
            return true
        }
        return existing + extraDisk
    }
    private var residentAvailable: [StudioModel] {
        searchModels.filter {
            !$0.isLoaded && !state.isModelOptimized($0.id) && ModelFacts.isResidentRuntime($0, registry: registry)
        }
    }
    private var onDemand: [StudioModel] {
        searchModels.filter {
            !$0.isLoaded && !ModelFacts.isResidentRuntime($0, registry: registry)
        }
    }
    private var searchModels: [StudioModel] {
        guard !search.isEmpty else { return allModels }
        return allModels.filter {
            $0.id.localizedCaseInsensitiveContains(search) ||
            ($0.publisher ?? "").localizedCaseInsensitiveContains(search)
        }
    }
    private var waiting: [Job] {
        state.jobs.filter {
            ["QUEUED", "WAITING_FOR_MEMORY", "WAITING_FOR_LEASE", "LOADING"].contains($0.state ?? "")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                summary
                if let error = state.lastError {
                    ErrorBanner(message: error) { Task { await state.refresh(full: true) } }
                }
                loadedSection
                magnitudeSection
                if !waiting.isEmpty { waitingSection }
                availableSection
                SectionModelDownloadCard(category: .llm) {
                    diskModels = LocalModelManager.discoverLocalModels()
                    Task {
                        await state.refresh(full: true)
                        diskModels = LocalModelManager.discoverLocalModels()
                    }
                }
                if showOnDemand && !onDemand.isEmpty { onDemandSection }
                footnote
            }
            .padding(18)
        }
        .background(Color.clear)
        .onAppear {
            registry.loadIfNeeded()
            diskModels = LocalModelManager.discoverLocalModels()
        }
        .onChange(of: state.models.count) {
            diskModels = LocalModelManager.discoverLocalModels()
        }
        .task { await openRequestedDetail() }
        .sheet(item: $detailModel) { model in
            ModelDetailView(model: model)
                .environmentObject(state)
        }
        .sheet(isPresented: $showImportSheet) {
            ImportLocalModelSheet {
                diskModels = LocalModelManager.discoverLocalModels()
                Task {
                    _ = await ServiceManager.shared.run(["models", "list"])
                    await state.refresh(full: true)
                    diskModels = LocalModelManager.discoverLocalModels()
                }
            }
            .environmentObject(state)
        }
    }

    /// Support/diagnostic launch argument: --model-detail <id> opens the page.
    private func openRequestedDetail() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--model-detail"), i + 1 < args.count else { return }
        let wanted = args[i + 1]
        for _ in 0..<20 {
            if let model = allModels.first(where: { $0.id == wanted }) {
                detailModel = model
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            WorkspaceHeroHeader(
                title: "Live Models",
                subtitle: state.optimizationEnabled
                    ? "Optimized Mode ON · tiered VRAM / RAM / NVMe model loading & execution"
                    : "Resident state from the local runtime · lease-aware load & unload",
                symbol: "cpu.fill",
                colors: state.optimizationEnabled ? [Theme.vizAmber, Theme.gold] : [Theme.vizCyan, Theme.vizBlue],
                badge: "\(loaded.count + state.magnitudeModels.count) active"
            ) {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(state.optimizationEnabled ? Theme.vizAmber : Theme.textSecondary)
                        Text("Optimized")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(state.optimizationEnabled ? Theme.vizAmber : Theme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Toggle("", isOn: Binding(
                            get: { state.optimizationEnabled },
                            set: { enabled in Task { await state.setOptimizationEnabled(enabled) } }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.surfaceSunken, in: Capsule())
                    .overlay(Capsule().strokeBorder(state.optimizationEnabled ? Theme.vizAmber.opacity(0.6) : Theme.separator, lineWidth: 0.7))
                    .help("When ON, loading any model uses AI Studio's tiered VRAM / RAM / NVMe optimization engine")

                    Button {
                        showImportSheet = true
                    } label: {
                        Label("Add Model", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Import a downloaded .gguf file or MLX model folder into AI Studio")

                    Button {
                        LocalModelManager.openModelsRoot()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .help("Open ~/.lmstudio/models in Finder")

                    TextField("Filter models", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 96, idealWidth: 140, maxWidth: 175)
                    Toggle("On-demand", isOn: $showOnDemand).toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .fixedSize(horizontal: true, vertical: false)
                    Button { Task { await state.refresh(full: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }.buttonStyle(QuietButtonStyle())
                }
            }
            MemoryAllocationBar(
                freePct: state.status?.memory?.freePct ?? 0,
                admissionMb: state.status?.memory?.admissionMb ?? 0,
                loadedCount: loaded.count + state.magnitudeModels.count,
                totalCount: allModels.count
            )
            ramOptimizationStrip
        }
    }

    private var ramOptimizationStrip: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill((state.effectivePowerProfile == "eco" ? Theme.success : Theme.accent).opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: state.effectivePowerProfile == "eco" ? "leaf.fill" : "memorychip")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.effectivePowerProfile == "eco" ? Theme.success : Theme.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(state.optimizationModeTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if ProcessInfo.processInfo.isLowPowerModeEnabled || state.thermalState == .serious || state.thermalState == .critical {
                        StatusPill(text: "AUTO-ECO", color: Theme.warning)
                    }
                }
                Text(state.optimizationModeSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 4) {
                presetChip(id: "eco", label: "Eco", active: state.powerProfile == "eco", tint: Theme.success)
                presetChip(id: "balanced", label: "Balanced 2x", active: state.powerProfile == "balanced" && state.lowRamMode, tint: Theme.accent)
                presetChip(id: "performance", label: "Max Speed", active: state.powerProfile == "performance" && !state.lowRamMode, tint: Theme.vizAmber)
            }
            Toggle("Low-RAM", isOn: $state.lowRamMode)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
            Button("Lab") {
                state.workspace = .optimizationLab
            }
            .buttonStyle(QuietButtonStyle())
            .help("Open Optimization Lab for per-model RAM & 2x context profiles")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.7))
    }

    private func presetChip(id: String, label: String, active: Bool, tint: Color) -> some View {
        Button(label) {
            state.applyOptimizationPreset(id)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(active ? tint : Theme.textSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(active ? tint.opacity(0.15) : Theme.surfaceSunken, in: Capsule())
        .overlay(Capsule().strokeBorder(active ? tint.opacity(0.55) : Theme.separator, lineWidth: 0.7))
    }

    private var summary: some View {
        let totalActive = loaded.count + state.magnitudeModels.count
        let activeDetail = state.magnitudeModels.isEmpty
            ? (loaded.isEmpty ? "nothing loaded" : "in standard runtime")
            : "\(state.magnitudeModels.count) optimized · \(loaded.count) standard"
        return HStack(spacing: 10) {
            Metric(label: "Active", value: "\(totalActive)",
                   detail: activeDetail,
                   tint: !state.magnitudeModels.isEmpty ? Theme.vizAmber : (loaded.isEmpty ? Theme.textSecondary : Theme.success))
            Metric(label: "Available", value: "\(allModels.filter { !$0.isLoaded && !state.isModelOptimized($0.id) }.count)",
                   detail: "\(allModels.count) total installed")
            Metric(label: "Leases", value: "\(state.leases.count)",
                   detail: state.leases.isEmpty ? "no active job" : "unload blocked while held",
                   tint: state.leases.isEmpty ? Theme.textPrimary : Theme.gold)
            Metric(label: "Active jobs", value: "\(state.activeJobs.count)",
                   detail: "\(waiting.count) waiting")
            Metric(label: "Memory free", value: "\(state.status?.memory?.freePct ?? 0)%",
                   detail: "admission \(state.status?.memory?.admissionMb ?? 0) MB",
                   tint: (state.status?.memory?.freePct ?? 100) < 12 ? Theme.failure : Theme.textPrimary)
        }
    }

    private var loadedSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Loaded", count: loaded.count, note: "one-click unload, blocked while leased")
            if loaded.isEmpty {
                SectionCard {
                    HStack(spacing: 9) {
                        Image(systemName: "moon.zzz").foregroundStyle(Theme.textSecondary)
                        Text("No chat, vision or embedding model is resident. Loading is queued through the scheduler.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    }
                }
            } else {
                ForEach(loaded) { model in loadedRow(model) }
            }
        }
        .task(id: loaded.map(\.id)) {
            for model in loaded where activities[model.id] == nil {
                if let a = try? await state.api.activity(model: model.id) {
                    activities[model.id] = a
                }
            }
        }
    }

    private func activityLine(_ model: StudioModel) -> String? {
        guard let a = activities[model.id] else { return nil }
        if let u = a.users.first {
            return "in use by \(u.client.isEmpty ? u.owner : u.client) · \(u.capability)"
        }
        if let l = a.leases.first {
            return "lease held by \(l.owner) · job \(l.jobID)"
        }
        if a.studioOwned {
            if let last = a.lastUsedAt {
                return "idle · last used \(UsageFormat.localTimestamp(last))"
            }
            return "idle · studio-owned"
        }
        return "external model · not studio-owned"
    }

    private func loadedRow(_ model: StudioModel) -> some View {
        let leases = state.leases.filter { $0.model == model.id }
        let job = state.activeJob(for: model.id)
        let reg = registry.model(id: model.id)
        return SectionCard {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.goldSoft).frame(width: 34, height: 34)
                    Image(systemName: ModelFacts.kind(model, registry: registry).symbol)
                        .font(.system(size: 14)).foregroundStyle(Theme.gold)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(model.id).font(.system(size: 13, weight: .semibold))
                        StatusPill(text: "LOADED", color: Theme.success)
                        if !leases.isEmpty {
                            StatusPill(text: "\(leases.count) LEASE", color: Theme.gold)
                        }
                        if job != nil {
                            StatusPill(text: job?.state ?? "ACTIVE", color: Theme.stateColor(job?.state))
                        }
                    }
                    Text("\(ModelFacts.runtimeLabel(model, registry: registry)) · \(model.quantization ?? reg?.quant ?? "quant unknown") · ctx \(model.maxContext ?? 0)")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    if let job {
                        Text("\(job.capability ?? "job") \(job.id)\(job.waitReason.map { " · \($0)" } ?? "")")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    } else if let first = leases.first {
                        Text("leased by \(first.jobId ?? "job") until \(UsageFormat.localTimestamp(first.expiresAt))")
                            .font(.system(size: 10)).foregroundStyle(Theme.gold)
                    }
                    if let line = activityLine(model) {
                        Text(line).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                HStack(spacing: 7) {
                    if let job, !job.isTerminal {
                        Button("Stop") { Task { await state.cancel(job) } }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(state.busyLabels.contains("cancel:\(job.id)"))
                    }
                    Button("Unload") { Task { await state.unload(model.id) } }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(!leases.isEmpty || state.busyLabels.contains("unload:\(model.id)"))
                        .help(leases.isEmpty ? "Unload this studio-owned model"
                              : "A lease is active; unloading would break the running job")
                    if !leases.isEmpty {
                        Button("Force") { forceUnloadModel = model.id }
                            .buttonStyle(QuietButtonStyle())
                            .help("Unload now, interrupting the active generation")
                    }
                    Button("Connect API") {
                        Task {
                            if !state.gatewayOn {
                                _ = await ServiceManager.shared.startGateway()
                                await state.refresh()
                            }
                            state.workspace = .apiServer
                            state.toast = "Gateway ready on :17817 for Claude Code & ZCode (\(model.id))"
                        }
                    }
                    .buttonStyle(GoldButtonStyle())
                    .help("Start Managed Gateway and open Claude Code / ZCode connection setup")
                    Button("Chat") { state.openInChat(model.id) }
                        .buttonStyle(QuietButtonStyle())
Button("Details") { detailModel = model }
                            .buttonStyle(QuietButtonStyle())
                    Button("Users") { activityModel = model }
                        .buttonStyle(QuietButtonStyle())
                        .help("Show who is using this model")
                }
            }
        }
    .confirmationDialog(
            "Force unload this model?",
            isPresented: Binding(
                get: { forceUnloadModel != nil },
                set: { if !$0 { forceUnloadModel = nil } }),
            presenting: forceUnloadModel
        ) { model in
            Button("Force Unload", role: .destructive) {
                Task { await state.unload(model, force: true); forceUnloadModel = nil }
            }
            Button("Cancel", role: .cancel) { forceUnloadModel = nil }
        } message: { model in
            Text("This interrupts the active generation for \(model) and unloads it immediately.")
        }
    .sheet(item: $activityModel) { model in
            ModelActivitySheet(model: model, api: state.api)
        }
    }

    private var waitingSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Scheduled", count: waiting.count, note: "queued or waiting for memory / lease")
            SectionCard {
                VStack(spacing: 0) {
                    ForEach(waiting.prefix(8)) { job in
                        HStack(spacing: 8) {
                            StatusPill(text: job.state ?? "—", color: Theme.stateColor(job.state))
                            Text(job.capability ?? "job").font(.system(size: 11, weight: .medium))
                            Text(job.model ?? "—").font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary).lineLimit(1)
                            Spacer()
                            Text(job.waitReason ?? job.id).font(.system(size: 10))
                                .foregroundStyle(Theme.textSecondary).lineLimit(1)
                            Button("Cancel") { Task { await state.cancel(job) } }
                                .buttonStyle(.borderless).font(.system(size: 10.5))
                        }
                        .padding(.vertical, 5)
                        if job.id != waiting.prefix(8).last?.id { Divider() }
                    }
                }
            }
        }
    }

    private var availableSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Available", count: residentAvailable.count, note: "llama.cpp / MLX — load on demand")
            SectionCard {
                VStack(spacing: 0) {
                    ForEach(residentAvailable) { model in
                        HStack(spacing: 9) {
                            Image(systemName: ModelFacts.kind(model, registry: registry).symbol)
                                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(model.id).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                                Text("\(ModelFacts.runtimeLabel(model, registry: registry)) · \(model.quantization ?? "—")")
                                    .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            if let busy = state.activeJob(for: model.id), busy.capability == "model_load" {
                                StatusPill(text: busy.state ?? "LOADING", color: Theme.gold)
                                Button("Cancel") { Task { await state.cancel(busy) } }
                                    .buttonStyle(.borderless).font(.system(size: 10.5))
                            } else {
                                if !loaded.isEmpty {
                                    Button("Switch") {
                                        Task {
                                            do {
                                                _ = try await state.api.switchModel(id: model.id)
                                                state.toast = "Queued model switch to \(model.id)"
                                                await state.refresh(full: true)
                                            } catch {
                                                state.lastError = "Switch blocked or failed: \(error.localizedDescription)"
                                            }
                                        }
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                                    .help("Safely unload other resident models and load \(model.id)")
                                }
                                let loadLabel = state.optimizationEnabled
                                    ? "Load (Tiered)"
                                    : (state.effectivePowerProfile == "eco" ? "Load (Eco)" : (state.lowRamMode ? "Load (Low-RAM)" : "Load"))
                                Button(loadLabel) {
                                    Task { await state.quickLoad(model.id) }
                                }
                                .buttonStyle(.borderless)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(state.optimizationEnabled ? Theme.vizAmber : (state.effectivePowerProfile == "eco" ? Theme.success : Theme.accent))
                                .disabled(state.busyLabels.contains("load:\(model.id)") || state.busyLabels.contains("magnitude:\(model.id)"))
                                .help(state.optimizationEnabled
                                      ? "Load \(model.id) with tiered VRAM / RAM / NVMe optimization"
                                      : "Load \(model.id) with \(state.optimizationModeTitle)")
                                Button("Details") { detailModel = model }
                                    .buttonStyle(.borderless).font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(.vertical, 5)
                        if model.id != residentAvailable.last?.id { Divider() }
                    }
                    if residentAvailable.isEmpty {
                        Text("Every resident-runtime model is already loaded.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private var onDemandSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Creative runtimes", count: onDemand.count,
                         note: "started on demand inside their own process; not LM Studio residents")
            SectionCard {
                VStack(spacing: 0) {
                    ForEach(onDemand) { model in
                        HStack(spacing: 9) {
                            Image(systemName: ModelFacts.kind(model, registry: registry).symbol)
                                .font(.system(size: 12)).foregroundStyle(Theme.capabilityColor(ModelFacts.kind(model, registry: registry).rawValue))
                                .frame(width: 18)
                            Text(model.id).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(ModelFacts.runtimeLabel(model, registry: registry))
                                .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                            StatusPill(text: "ON DEMAND", color: Theme.textSecondary)
                            Button("Details") { detailModel = model }
                                .buttonStyle(.borderless).font(.system(size: 10.5))
                        }
                        .padding(.vertical, 5)
                        if model.id != onDemand.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private var magnitudeSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle(
                "Optimized Models",
                count: state.magnitudeModels.count,
                note: state.magnitudeOn
                    ? (state.magnitudeAvailableModels.isEmpty
                        ? "tiered VRAM / RAM / NVMe engine active"
                        : "\(state.magnitudeModels.count) loaded · \(state.magnitudeAvailableModels.count) on disk")
                    : "turn Optimized ON to enable tiered offloading"
            )
            SectionCard {
                if state.magnitudeModels.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.vizAmber.opacity(0.16))
                                .frame(width: 34, height: 34)
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.vizAmber)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(state.optimizationEnabled ? "Model Optimization Ready" : "Model Optimization Off")
                                    .font(.system(size: 12.5, weight: .semibold))
                                StatusPill(
                                    text: state.magnitudeOn ? "ENGINE ONLINE" : "STANDBY",
                                    color: state.magnitudeOn ? Theme.success : Theme.textSecondary
                                )
                            }
                            Text(state.magnitudeAvailableModels.isEmpty
                                 ? "Toggle Optimized ON in the header to launch and operate models with tiered VRAM / RAM / NVMe sparse-MoE offloading."
                                 : "0 loaded · \(state.magnitudeAvailableModels.count) available on disk. Toggle Optimized ON in the header or open Model Optimization to load one.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button("Model Optimization") {
                            state.workspace = .magnitude
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(state.magnitudeModels, id: \.self) { modelID in
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Theme.vizAmber.opacity(0.16))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "square.stack.3d.up.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.vizAmber)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(modelID)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        StatusPill(text: "OPTIMIZED", color: Theme.vizAmber)
                                    }
                                    Text("Running with tiered VRAM / RAM / NVMe offloading · ready in AI Studio Chat")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Button("Chat") { state.openInChat(modelID) }
                                    .buttonStyle(GoldButtonStyle())
                                Button("Unload") { Task { await state.unloadOptimizedModel(modelID) } }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(state.busyLabels.contains("magnitude:unload") || state.busyLabels.contains("magnitude:unload:\(modelID)"))
                                Button("Settings") { state.workspace = .magnitude }
                                    .buttonStyle(QuietButtonStyle())
                            }
                            .padding(.vertical, 5)
                            if modelID != state.magnitudeModels.last { Divider() }
                        }
                    }
                }
            }
        }
    }

    private var footnote: some View {
        Text("Unload never stops a generation. A model held by a lease is left resident until the job releases it; creative runtimes are stopped from their own workspace or Settings.")
            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
    }

    private func sectionTitle(_ title: String, count: Int, note: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title).font(.system(size: 12.5, weight: .semibold))
            Text("\(count)").font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Theme.goldSoft, in: Capsule())
            Text(note).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct ModelActivitySheet: View {
    let model: StudioModel
    let api: APIClient
    @State private var activityData: APIClient.ModelActivity?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Using \(model.id)").font(.system(size: 16, weight: .semibold))
                if let error { ErrorBanner(message: error) }
                if let activity = activityData {
                    Text(activity.studioOwned ? "Studio-owned" : "External model (not studio-owned)")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    if let last = activity.lastUsedAt {
                        Text("Last used \(UsageFormat.localTimestamp(last))")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        Button("Unload") { Task { _ = try? await api.unload(model: model.id); activityData = try? await api.activity(model: model.id) } }
                            .buttonStyle(QuietButtonStyle())
                        Button("Force Unload") { Task { _ = try? await api.unload(model: model.id, force: true); activityData = try? await api.activity(model: model.id) } }
                            .buttonStyle(QuietButtonStyle())
                    }
                    if activity.leases.isEmpty && activity.users.isEmpty {
                        Text("No active lease or job. This model is idle.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                    if !activity.leases.isEmpty {
                        Text("Active leases").font(.system(size: 12, weight: .semibold))
                        ForEach(activity.leases, id: \.id) { lease in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("owner \(lease.owner) · job \(lease.jobID)")
                                    .font(.system(size: 11, design: .monospaced))
                                Text("since \(lease.acquiredAt) · expires \(lease.expiresAt)")
                                    .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    if !activity.users.isEmpty {
                        Text("Running / queued jobs").font(.system(size: 12, weight: .semibold))
                        ForEach(activity.users, id: \.id) { user in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(user.capability) · \(user.state) · client \(user.client)")
                                    .font(.system(size: 11))
                                Text("owner \(user.owner) · \(user.createdAt)")
                                    .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                } else if error == nil {
                    ProgressView()
                }
            }
            .padding(20)
        }
        .frame(minWidth: 520, minHeight: 420)
        .background(Theme.background)
        .task {
            activityData = try? await api.activity(model: model.id)
        }
    }
}

private struct ImportLocalModelSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let onImported: () -> Void

    @State private var selectedURL: URL?
    @State private var customName = ""
    @State private var mode: LocalModelManager.ImportMode = .move
    @State private var importing = false
    @State private var errorMessage: String?
    @State private var importedLocation: LocalModelManager.DiskLocation?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.goldSoft).frame(width: 36, height: 36)
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 15)).foregroundStyle(Theme.gold)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Downloaded Model").font(.system(size: 16, weight: .semibold))
                    Text("Import a .gguf file or MLX / Safetensors folder into ~/.lmstudio/models/local-imports")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }

            Divider()

            SectionCard(title: "1. Select downloaded model") {
                HStack(spacing: 8) {
                    Button("Choose .gguf File or Model Folder…") {
                        pickSource()
                    }
                    .buttonStyle(GoldButtonStyle())
                    if let url = selectedURL {
                        Text(url.lastPathComponent)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    } else {
                        Text("No file or folder selected")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                }
                if let url = selectedURL {
                    Text(url.path)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                }
            }

            SectionCard(title: "2. Model name & import method") {
                HStack {
                    Text("Folder name").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    TextField("e.g. qwen3-8b-q4", text: $customName)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Import method").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: $mode) {
                        ForEach(LocalModelManager.ImportMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .labelsHidden()
                }
                Text("Destination: \(LocalModelManager.localImportsRoot.path)/\(customName.isEmpty ? "<name>" : customName)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
            }

            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            if let loc = importedLocation {
                SectionCard {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Model imported (\(loc.format) · \(loc.formattedSize))")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(loc.displayPath)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button("Show in Finder") { LocalModelManager.revealInFinder(loc) }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
            }

            Spacer()
            Divider()
            HStack {
                Button("Open Models Folder") { LocalModelManager.openModelsRoot() }
                    .buttonStyle(QuietButtonStyle())
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(importing ? "Importing…" : "Add to AI Studio") {
                    runImport()
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(selectedURL == nil || importing)
            }
        }
        .padding(18)
        .frame(minWidth: 560, minHeight: 430)
        .background(Theme.background)
    }

    private func pickSource() {
        let panel = NSOpenPanel()
        panel.title = "Select a downloaded .gguf file or MLX model folder"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            selectedURL = url
            customName = url.deletingPathExtension().lastPathComponent
            errorMessage = nil
            importedLocation = nil
        }
    }

    private func runImport() {
        guard let url = selectedURL else { return }
        importing = true
        errorMessage = nil
        let name = customName
        let chosenMode = mode
        Task {
            do {
                let loc = try await Task.detached(priority: .userInitiated) {
                    try LocalModelManager.importModel(from: url, customName: name, mode: chosenMode)
                }.value
                importedLocation = loc
                state.toast = "Imported \(loc.folderURL.lastPathComponent) (\(loc.formattedSize))"
                onImported()
            } catch {
                errorMessage = error.localizedDescription
            }
            importing = false
        }
    }
}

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
        state.models + registryOnly
    }
    private var residentAvailable: [StudioModel] {
        searchModels.filter {
            !$0.isLoaded && ModelFacts.isResidentRuntime($0, registry: registry)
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
                if !waiting.isEmpty { waitingSection }
                availableSection
                if showOnDemand && !onDemand.isEmpty { onDemandSection }
                footnote
            }
            .padding(18)
        }
        .background(Color.clear)
        .onAppear { registry.loadIfNeeded() }
        .task { await openRequestedDetail() }
        .sheet(item: $detailModel) { model in
            ModelDetailView(model: model)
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
                subtitle: "Resident state from the LM Studio runtime · lease-aware load & unload",
                symbol: "cpu.fill",
                colors: [Theme.vizCyan, Theme.vizBlue],
                badge: "\(loaded.count) resident"
            ) {
                HStack(spacing: 8) {
                    TextField("Filter models", text: $search)
                        .textFieldStyle(.roundedBorder).frame(width: 190)
                    Toggle("On-demand", isOn: $showOnDemand).toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    Button { Task { await state.refresh(full: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }.buttonStyle(QuietButtonStyle())
                }
            }
            MemoryAllocationBar(
                freePct: state.status?.memory?.freePct ?? 0,
                admissionMb: state.status?.memory?.admissionMb ?? 0,
                loadedCount: loaded.count,
                totalCount: allModels.count
            )
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Metric(label: "Resident", value: "\(loaded.count)",
                   detail: loaded.isEmpty ? "nothing loaded" : "in LM Studio runtime",
                   tint: loaded.isEmpty ? Theme.textSecondary : Theme.success)
            Metric(label: "Available", value: "\(allModels.filter { !$0.isLoaded }.count)",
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
        .task {
            while !Task.isCancelled {
                for model in loaded where activities[model.id] == nil {
                    if let a = try? await state.api.activity(model: model.id) {
                        activities[model.id] = a
                    }
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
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
                                Button("Load") { Task { await state.quickLoad(model.id) } }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 11, weight: .semibold))
                                    .disabled(state.busyLabels.contains("load:\(model.id)"))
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
            while !Task.isCancelled {
                activityData = try? await api.activity(model: model.id)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}

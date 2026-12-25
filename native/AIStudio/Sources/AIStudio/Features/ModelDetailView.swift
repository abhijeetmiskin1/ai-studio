import AppKit
import SwiftUI

/// Full model page. Five tabs answer five different questions and never
/// substitute one for another: identity, live state, measured usage,
/// performance evidence and load configuration.
struct ModelDetailView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var registry = RegistryStore.shared
    @StateObject private var prefs = PreferencesStore.shared

    let model: StudioModel
    @State private var tab: Tab = .overview
    @State private var context = 8192
    @State private var ttl = 600
    @State private var usageSummary: UsageSummary?
    @State private var usageRow: UsageModelRow?
    @State private var usageEvents: [UsageEventRow] = []
    @State private var matchedUsageModel: String?
    @State private var usageError: String?
    @State private var loadingUsage = false
    @State private var diskLocation: LocalModelManager.DiskLocation?
    @State private var loadingDiskLocation = false
    @State private var confirmDelete = false
    @State private var exportingModel = false
    @State private var storageMessage: String?

    enum Tab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case live = "Live"
        case usage = "Usage"
        case performance = "Performance"
        case configuration = "Configuration"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .overview: return "info.circle"
            case .live: return "bolt.horizontal.circle"
            case .usage: return "chart.bar.xaxis"
            case .performance: return "speedometer"
            case .configuration: return "slider.horizontal.3"
            }
        }
    }

    private var reg: RegistryModel? { registry.model(id: model.id) }
    private var leases: [Lease] { state.leases.filter { $0.model == model.id } }
    private var activeJob: Job? { state.activeJob(for: model.id) }

    var body: some View {
        VStack(spacing: 0) {
            heading
            Divider()
            Picker("Page", selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Label(item.rawValue, systemImage: item.symbol).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.top, 12)
            content
                .padding(14)
            Divider()
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 700, minHeight: 560)
        .background(Theme.background)
        .onAppear {
            registry.loadIfNeeded()
            context = model.maxContext.map { min($0, 8192) } ?? 8192
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "--detail-tab"), i + 1 < args.count,
               let requested = Tab.allCases.first(where: {
                   $0.rawValue.lowercased() == args[i + 1].lowercased()
               }) {
                tab = requested
            }
        }
        .task { await loadUsage() }
        .task(id: model.id) { await loadDiskLocation() }
        .confirmationDialog(
            "Move model to Trash?",
            isPresented: $confirmDelete,
            presenting: diskLocation
        ) { loc in
            Button("Move to Trash (\(loc.formattedSize))", role: .destructive) {
                deleteModel(loc)
            }
            Button("Cancel", role: .cancel) {}
        } message: { loc in
            Text("This moves \(loc.folderURL.path) to macOS Trash (reversible). Freeing \(loc.formattedSize).")
        }
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.goldSoft).frame(width: 44, height: 44)
                Image(systemName: ModelFacts.kind(model, registry: registry).symbol)
                    .font(.system(size: 18)).foregroundStyle(Theme.gold)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.id).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                Text("\(reg?.publisher ?? model.publisher ?? "Unknown publisher") · \(ModelFacts.kind(model, registry: registry).rawValue)")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if state.isModelOptimized(model.id) {
                StatusPill(text: "OPTIMIZED", color: Theme.vizAmber)
            } else {
                StatusPill(text: model.isLoaded ? "LOADED" : "IDLE",
                           color: model.isLoaded ? Theme.success : Theme.textSecondary)
            }
            if !leases.isEmpty { StatusPill(text: "LEASED", color: Theme.gold) }
            if reg?.verified == true { StatusPill(text: "VERIFIED", color: Theme.success) }
        }
        .padding(16)
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .overview: overviewTab
        case .live: liveTab
        case .usage: usageTab
        case .performance: performanceTab
        case .configuration: configurationTab
        }
    }

    // MARK: Overview

    private var overviewTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SectionCard(title: "Storage & Location", subtitle: "Exact path on disk · reveal in Finder or move to Trash") {
                    if loadingDiskLocation {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Locating weights on disk…").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                    } else if let loc = diskLocation {
                        field("Store", loc.storeName)
                        field("Disk path", loc.displayPath)
                        field("Folder", loc.folderURL.path)
                        field("Measured size", "\(loc.formattedSize) (\(loc.fileCount) files)")
                        field("Detected format", loc.format)
                        HStack(spacing: 8) {
                            Button {
                                LocalModelManager.revealInFinder(loc)
                            } label: {
                                Label("Show in Finder", systemImage: "folder")
                            }
                            .buttonStyle(GoldButtonStyle())

                            Button {
                                exportModel(loc)
                            } label: {
                                Label(exportingModel ? "Copying…" : "Copy / Export…", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(exportingModel)
                            .help("Copy this model folder to /Users/Shared or another folder for use in another macOS user account")

                            Button("Copy Path") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(loc.displayPath, forType: .string)
                                storageMessage = "Copied path to clipboard"
                            }
                            .buttonStyle(QuietButtonStyle())

                            Spacer()

                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("Move to Trash", systemImage: "trash")
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(model.isLoaded || state.isModelOptimized(model.id) || !leases.isEmpty)
                            .help(model.isLoaded || state.isModelOptimized(model.id)
                                  ? "Unload this model first before moving it to Trash"
                                  : "Safely move model folder to macOS Trash")
                        }
                        .padding(.top, 4)
                    } else {
                        Text("Model folder not matched automatically in ~/.lmstudio/models or ExternalModels.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 8) {
                            Button("Open ~/.lmstudio/models") { LocalModelManager.openModelsRoot() }
                                .buttonStyle(QuietButtonStyle())
                            Button("Open ExternalModels") {
                                NSWorkspace.shared.open(LocalModelManager.externalModelsRoot)
                            }
                            .buttonStyle(QuietButtonStyle())
                        }
                    }
                    if let storageMessage {
                        Text(storageMessage).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                    }
                }
                SectionCard(title: "Identity") {
                    field("Model ID", model.id)
                    field("Publisher", reg?.publisher ?? model.publisher ?? "Unknown")
                    field("Source", reg?.source ?? "Not recorded")
                    field("Revision", reg?.revision ?? "Unverified")
                    field("Licence", reg?.license ?? "Unverified")
                    field("Integrity", reg?.integrity ?? "Unverified")
                    field("Community modified", reg?.communityModified == true ? "Yes" : "No")
                }
                SectionCard(title: "Technical") {
                    field("Architecture", model.arch ?? "Unknown")
                    field("Type", model.type ?? "Unknown")
                    field("Quantization", model.quantization ?? reg?.quant ?? "Unknown")
                    field("Context", model.maxContext.map(String.init) ?? "Unknown")
                    field("Size on disk", diskLocation?.formattedSize ?? sizeText)
                    field("Runtime", ModelFacts.runtimeLabel(model, registry: registry))
                    field("Format", diskLocation?.format ?? reg?.format ?? "Unknown")
                }
                SectionCard(title: "Verified evidence") {
                    field("Capabilities verified", (reg?.capabilitiesVerified ?? []).isEmpty
                          ? "None recorded" : (reg?.capabilitiesVerified ?? []).joined(separator: ", "))
                    field("Known limitations", (reg?.knownLimitations ?? []).isEmpty
                          ? "None recorded" : (reg?.knownLimitations ?? []).joined(separator: "; "))
                    Text("Registry claims are recorded provenance, not a live probe. Run a verification from the CLI to refresh them.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    // MARK: Live

    private var liveTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let isOpt = state.isModelOptimized(model.id)
                SectionCard(title: "Resident state") {
                    HStack(spacing: 20) {
                        Metric(label: "State",
                               value: isOpt ? "Optimized" : (model.isLoaded ? "Loaded" : "Idle"),
                               detail: isOpt
                                 ? "VRAM / RAM / NVMe engine"
                                 : (ModelFacts.isResidentRuntime(model, registry: registry)
                                    ? "LM Studio runtime" : "on-demand runtime"),
                               tint: isOpt ? Theme.vizAmber : (model.isLoaded ? Theme.success : Theme.textSecondary))
                        Metric(label: "Leases", value: "\(leases.count)",
                               detail: leases.first.map { "job \($0.jobId ?? "—")" } ?? "none")
                        Metric(label: "Active job", value: activeJob?.state ?? "None",
                               detail: activeJob?.capability ?? "idle")
                    }
                    ForEach(leases) { lease in
                        Divider()
                        field("Lease \(lease.id.prefix(8))", "job \(lease.jobId ?? "—") · expires \(UsageFormat.localTimestamp(lease.expiresAt))")
                    }
                }
                if let job = activeJob {
                    SectionCard(title: "Current request") {
                        field("Job", job.id)
                        field("Capability", job.capability ?? "—")
                        field("State", job.state ?? "—")
                        field("Wait reason", job.waitReason ?? "—")
                        field("Attempts", job.attempts.map(String.init) ?? "0")
                        field("Estimated memory", job.estMemoryMb.map { "\($0) MB" } ?? "—")
                    }
                }
                HStack(spacing: 8) {
                    if isOpt {
                        Button("Chat") { state.openInChat(model.id); dismiss() }
                            .buttonStyle(GoldButtonStyle())
                        Button("Unload Optimized") { Task { await state.unloadOptimizedModel(model.id) } }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(state.busyLabels.contains("magnitude:unload") || state.busyLabels.contains("magnitude:unload:\(model.id)"))
                        Text("Running in AI Studio's tiered VRAM / RAM / NVMe engine.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    } else if ModelFacts.isResidentRuntime(model, registry: registry) {
                        if model.isLoaded {
                            Button("Unload") { Task { await state.unload(model.id) } }
                                .buttonStyle(QuietButtonStyle())
                                .disabled(!leases.isEmpty)
                            Text(leases.isEmpty ? "Unload releases the resident weights."
                                 : "A lease is active; unload is blocked by design.")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                        } else {
                            Button(state.optimizationEnabled ? "Load Optimized" : "Load") {
                                Task { await state.quickLoad(model.id, context: context) }
                            }
                            .buttonStyle(GoldButtonStyle())
                            Text(state.optimizationEnabled
                                 ? "Launches with tiered VRAM / RAM / NVMe offloading."
                                 : "Queued through the scheduler; admission is enforced.")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                        }
                    } else {
                        Text("This runtime starts on demand from its own workspace; it is not an LM Studio resident.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    if let job = activeJob, !job.isTerminal {
                        Button("Cancel request") { Task { await state.cancel(job) } }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: Usage

    private var usageTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loadingUsage {
                    ProgressView("Reading usage ledger…").frame(maxWidth: .infinity)
                } else if let usageError {
                    ErrorBanner(message: usageError) { Task { await loadUsage() } }
                } else if let summary = usageSummary, (summary.requests ?? 0) > 0 {
                    HStack(spacing: 10) {
                        Metric(label: "Requests", value: "\(summary.requests ?? 0)",
                               detail: "\(summary.completed ?? 0) completed")
                        Metric(label: "Input tokens", value: UsageFormat.tokens(summary.inputTokens))
                        Metric(label: "Output tokens", value: UsageFormat.tokens(summary.outputTokens))
                        Metric(label: "Reasoning", value: UsageFormat.tokens(summary.reasoningTokens))
                        Metric(label: "P95 latency", value: UsageFormat.ms(summary.p95Ms),
                               detail: "p50 \(UsageFormat.ms(summary.p50Ms))")
                    }
                    HStack(spacing: 10) {
                        Metric(label: "Throughput", value: UsageFormat.tps(summary.avgTps))
                        Metric(label: "Inference time", value: UsageFormat.duration(summary.inferMs))
                        Metric(label: "Queue time", value: UsageFormat.duration(summary.queueMs))
                        Metric(label: "Active days", value: "\(summary.activeDays ?? 0)")
                    }
                    SectionCard(title: "Recent events") {
                        if usageEvents.isEmpty {
                            Text("No individual events in the ledger for this model.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        VStack(spacing: 0) {
                            ForEach(usageEvents) { event in
                                HStack(spacing: 8) {
                                    Text(UsageFormat.localTimestamp(event.startedAt))
                                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                                        .frame(width: 120, alignment: .leading)
                                    StatusPill(text: event.status ?? "—", color: Theme.stateColor(event.status))
                                    Text(event.capability ?? "—").font(.system(size: 10.5))
                                    if let client = event.client {
                                        Text(client).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    Text("\(UsageFormat.tokens(event.outputTokens)) out")
                                        .font(.system(size: 10)).monospacedDigit()
                                    Text(event.measurement ?? "").font(.system(size: 9)).foregroundStyle(Theme.textSecondary)
                                }
                                .padding(.vertical, 4)
                                if event.id != usageEvents.last?.id { Divider() }
                            }
                        }
                    }
                    Text("Lifetime totals for this model, filtered from the persistent ledger. Token counts are exact only where the runtime reported usage.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                    if let matchedUsageModel, matchedUsageModel != model.id {
                        Text("Usage is recorded under the runtime identifier \(matchedUsageModel).")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    EmptyState(symbol: "chart.bar", title: "No recorded usage",
                               message: "Usage tracking records this model after its next completed request. Historical jobs were backfilled where runtime token counts existed.")
                }
            }
        }
    }

    private func loadUsage() async {
        loadingUsage = true
        defer { loadingUsage = false }
        do {
            let allRows = try await state.api.usageModels([:])
            let queryID = resolveUsageID(in: allRows)
            matchedUsageModel = queryID
            async let summary = state.api.usageSummary(["model": queryID])
            async let events = state.api.usageEvents(["model": queryID, "limit": "20"])
            usageSummary = try await summary
            usageRow = allRows.first { $0.model == queryID }
            usageEvents = try await events
            usageError = nil
        } catch {
            usageError = error.localizedDescription
        }
    }

    /// Registry identifiers and runtime identifiers differ for creative models
    /// (for example `mflux-community/z-image-turbo-mflux-q4` versus
    /// `z-image-turbo`). Resolve against the ledger rather than inventing data.
    private func resolveUsageID(in rows: [UsageModelRow]) -> String {
        let target = model.id.lowercased()
        if let exact = rows.first(where: { $0.model.lowercased() == target }) {
            return exact.model
        }
        if let contained = rows.first(where: {
            target.contains($0.model.lowercased()) || $0.model.lowercased().contains(target)
        }) {
            return contained.model
        }
        let tokens: [String]
        switch ModelFacts.kind(model, registry: registry) {
        case .image: tokens = ["z-image", "flux"]
        case .music: tokens = ["ace-step", "acestep"]
        case .speech: tokens = ["kokoro", "qwen3-tts", "tts"]
        case .transcription: tokens = ["whisper"]
        default: tokens = []
        }
        if let match = rows.first(where: { row in
            tokens.contains { row.model.lowercased().contains($0) }
        }) {
            return match.model
        }
        return model.id
    }

    // MARK: Performance

    private var performanceTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SectionCard(title: "Measured locally") {
                    let measured = state.usage.first { $0.model == model.id }
                    field("Peak memory", measured?.peakMemoryMb.map { "\($0) MB" } ?? "Not measured")
                    field("Load count", measured?.loadCount.map(String.init) ?? "—")
                    field("Last used", measured?.lastUsedAt.map { UsageFormat.localTimestamp($0) } ?? "—")
                    field("Average throughput", UsageFormat.tps(usageSummary?.avgTps))
                    field("P95 inference", UsageFormat.ms(usageSummary?.p95Ms))
                    field("Recorded requests", usageSummary.map { "\($0.requests ?? 0)" } ?? "—")
                }
                SectionCard(title: "Benchmark evidence") {
                    if let bench = benchmark {
                        field("Benchmark", bench.name)
                        field("Weighted score", bench.data?.weightedScore.map { String(format: "%.1f / 100", $0) } ?? "—")
                        field("Generation", bench.data?.throughput?.tokensPerSecond.map { String(format: "%.1f tok/s", $0) } ?? "—")
                        field("Time to first token", bench.data?.throughput?.ttft.map { String(format: "%.2f s", $0) } ?? "—")
                    } else {
                        Text("No benchmark run recorded for this model. Scores are never estimated here; run the benchmark from the CLI or Jobs.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Text("Memory and throughput combine measured runtime values with scheduler receipts. Empty values mean the runtime did not report them.")
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var benchmark: BenchmarksEnvelope.Entry? {
        state.benchmarks.first {
            $0.data?.model == model.id || $0.name.localizedCaseInsensitiveContains(model.id)
        }
    }

    // MARK: Configuration

    private var configurationTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SectionCard(title: "Load configuration",
                             subtitle: "Applied to the next load request; the scheduler decides admission.") {
                    HStack {
                        Text("Context length").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Picker("", selection: $context) {
                            ForEach([2048, 4096, 8192, 16384, 32768], id: \.self) { Text("\($0)").tag($0) }
                        }.labelsHidden().frame(width: 120)
                    }
                    HStack {
                        Text("Resident TTL").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Picker("", selection: $ttl) {
                            Text("5 min").tag(300)
                            Text("10 min").tag(600)
                            Text("30 min").tag(1200)
                            Text("60 min").tag(3600)
                        }.labelsHidden().frame(width: 120)
                    }
                    HStack {
                        Text("Admission headroom").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("\(state.status?.memory?.admissionMb ?? 0) MB")
                            .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                    HStack {
                        Text("Optimized Mode").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { state.optimizationEnabled },
                            set: { enabled in Task { await state.setOptimizationEnabled(enabled) } }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                    }
                    HStack(spacing: 8) {
                        Button(state.optimizationEnabled ? "Load Optimized" : "Load with this configuration") {
                            Task { await state.quickLoad(model.id, context: context) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(state.isModelOptimized(model.id) || (model.isLoaded && !state.optimizationEnabled) || !ModelFacts.isResidentRuntime(model, registry: registry))
                        Button(prefs.prefs.favorites.contains(model.id) ? "Remove favorite" : "Add favorite") {
                            prefs.toggleFavorite(model.id)
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                }
                SectionCard(title: "Runtime") {
                    field("Engine", ModelFacts.runtimeLabel(model, registry: registry))
                    field("Residency", ModelFacts.isResidentRuntime(model, registry: registry)
                          ? "LM Studio runtime (load/unload)" : "On-demand process")
                    field("Acceleration", model.id.lowercased().contains("27b") ? "Metal (MLX)" : "Metal")
                }
                SectionCard(title: "Actions") {
                    HStack(spacing: 8) {
                        Button("Copy identifier") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(model.id, forType: .string)
                        }.buttonStyle(QuietButtonStyle())
                        if let source = reg?.source, let url = URL(string: "https://huggingface.co/\(source)") {
                            Button("Open upstream") { NSWorkspace.shared.open(url) }
                                .buttonStyle(QuietButtonStyle())
                        }
                        Button("Open models folder") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory())
                                .appendingPathComponent(".lmstudio/models"))
                        }.buttonStyle(QuietButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                .frame(width: 150, alignment: .leading)
            Text(value).font(.system(size: 11)).foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sizeText: String {
        guard let gb = reg?.sizeGB else { return "Unknown" }
        return String(format: "%.1f GB", gb)
    }

    private func loadDiskLocation() async {
        loadingDiskLocation = true
        let id = model.id
        let found = await Task.detached(priority: .userInitiated) {
            LocalModelManager.locate(modelID: id)
        }.value
        diskLocation = found
        loadingDiskLocation = false
    }

    @MainActor
    private func exportModel(_ loc: LocalModelManager.DiskLocation) {
        let panel = NSOpenPanel()
        panel.title = "Choose destination folder to copy \(loc.folderURL.lastPathComponent)"
        panel.prompt = "Copy Model Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let sharedDir = URL(fileURLWithPath: "/Users/Shared")
        if FileManager.default.fileExists(atPath: sharedDir.path) {
            panel.directoryURL = sharedDir
        }
        guard panel.runModal() == .OK, let destDir = panel.url else { return }
        exportingModel = true
        storageMessage = "Copying \(loc.formattedSize) to \(destDir.path)…"
        Task {
            do {
                let copied = try await Task.detached(priority: .userInitiated) {
                    try LocalModelManager.exportModel(loc, toDirectory: destDir)
                }.value
                storageMessage = "Copied to \(copied.path) (readable by all users)"
                state.toast = "Copied \(loc.folderURL.lastPathComponent) to \(destDir.lastPathComponent)"
                NSWorkspace.shared.open(copied)
            } catch {
                storageMessage = "Copy failed: \(error.localizedDescription)"
            }
            exportingModel = false
        }
    }

    private func deleteModel(_ loc: LocalModelManager.DiskLocation) {
        do {
            try LocalModelManager.trashModel(loc)
            diskLocation = nil
            storageMessage = "Moved \(loc.folderURL.lastPathComponent) to Trash"
            state.toast = "Moved \(model.id) to Trash"
            Task { await state.refresh(full: true) }
            dismiss()
        } catch {
            storageMessage = "Delete failed: \(error.localizedDescription)"
        }
    }
}

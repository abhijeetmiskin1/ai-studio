import AppKit
import SwiftUI

/// Native AI Studio Model Optimization workspace.
/// Full native implementation of tiered VRAM -> Unified RAM -> NVMe sparse-MoE
/// execution, Hugging Face discovery, quant/placement inspection, speculative
/// decoding drafters, multi-app zero-duplication weight sharing, one-click coding
/// agent connections, and live TTFT / tok/s loopback benchmarking.
struct MagnitudeView: View {
    enum SubTab: String, CaseIterable, Identifiable {
        case overview = "Overview & Models"
        case discover = "Discover & HF Search"
        case hardware = "Hardware & Folders"
        case engine = "Connections & Engine"
        var id: String { rawValue }
    }

    @EnvironmentObject private var state: AppState
    @State private var subTab: SubTab = .overview
    @State private var installed = false
    @State private var versionText = ""
    @State private var busyMessage: String?
    @State private var actionOutput = ""
    @State private var errorMessage: String?

    @State private var hardwareOutput = ""
    @State private var recommendOutput = ""
    @State private var familiesOutput = ""
    @State private var modelsListOutput = ""
    @State private var foldersOutput = ""
    @State private var connectionsOutput = ""
    @State private var searchQuery = ""
    @State private var searchOutput = ""
    @State private var inspectModelID = ""
    @State private var inspectOutput = ""
    @State private var pullModelID = ""
    @State private var customModelID = ""
    @State private var drafterModelID = ""
    @State private var drafterChoice = "auto"
    @State private var statusOutput = ""
    @State private var logOutput = ""
    @State private var lastBenchmarks: [String: ServiceManager.OptimizedBenchmarkResult] = [:]

    private let ports = StudioPortConfig.shared

    private let autoFolders: [(id: String, name: String, symbol: String)] = [
        ("lm-studio", "LM Studio", "cube.box"),
        ("huggingface-cache", "Hugging Face Cache", "tray.2"),
        ("ollama", "Ollama", "shippingbox"),
        ("llama-cpp", "llama.cpp", "terminal"),
    ]

    private var optimizationBinding: Binding<Bool> {
        Binding(
            get: { state.optimizationEnabled },
            set: { newValue in
                Task { await toggleOptimization(newValue) }
            }
        )
    }

    private var residentLocalModels: [StudioModel] {
        state.models.filter { $0.type == nil || $0.type == "llm" || $0.type == "vlm" }
    }

    private var latestBenchmarkLabel: String {
        guard let latest = lastBenchmarks.values.first(where: { $0.error == nil }) else {
            return "—"
        }
        return String(format: "%.1f tok/s", latest.tokensPerSecond)
    }

    private var latestBenchmarkDetail: String {
        guard let latest = lastBenchmarks.values.first(where: { $0.error == nil }) else {
            return "run live speed test"
        }
        return "TTFT \(latest.ttftMs) ms · \(latest.completionTokens) tok"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroHeader
                if !state.loadedModels.isEmpty && (state.optimizationEnabled || state.magnitudeOn) {
                    memoryCoexistenceBanner
                }
                if let err = errorMessage ?? state.lastError, !err.isEmpty {
                    ErrorBanner(message: err, retry: {
                        errorMessage = nil
                        state.lastError = nil
                        Task { await refreshAll() }
                    })
                }
                subTabBar
                contentArea
            }
            .padding(18)
        }
        .background(Color.clear)
        .task {
            await refreshInstallationAndStatus()
        }
    }

    // MARK: Hero Header & Master ON/OFF Toggle

    private var heroHeader: some View {
        WorkspaceHeroHeader(
            title: "Model Optimization",
            subtitle: "Tiered VRAM · Unified RAM · NVMe sparse-MoE execution, HF discovery, speculative decoding & live benchmarking",
            symbol: "square.stack.3d.up.fill",
            colors: [Theme.vizAmber, Theme.gold],
            badge: state.optimizationEnabled
                ? (state.magnitudeOn ? "Optimized · ON" : "Enabled · Standby")
                : "Optimized · OFF"
        ) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Optimized Mode")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(state.optimizationEnabled ? "Active for model loads" : "Standard runtime")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Toggle("", isOn: optimizationBinding)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .disabled(busyMessage != nil)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(state.optimizationEnabled ? Theme.vizAmber.opacity(0.6) : Theme.separator, lineWidth: 0.8)
                )

                Button {
                    Task { await refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(busyMessage != nil)
                .help("Refresh optimization engine status and models")
            }
        }
    }

    private var subTabBar: some View {
        HStack(spacing: 12) {
            Picker("Section", selection: $subTab) {
                ForEach(SubTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 620)

            Spacer()

            if let busy = busyMessage {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(busy)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.vizAmber)
                }
            } else if !installed && !state.magnitudeOn {
                Button {
                    Task { await installRuntime() }
                } label: {
                    Label("Install Optimization Runtime", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(GoldButtonStyle())
            } else if !installed && state.magnitudeOn {
                Button {
                    Task { await installRuntime() }
                } label: {
                    Label("Install CLI Controls", systemImage: "terminal")
                }
                .buttonStyle(QuietButtonStyle())
                .help("Install local CLI binary so AI Studio can load, pull, and unload optimized models directly")
            }
        }
    }

    private var memoryCoexistenceBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "memorychip")
                .foregroundStyle(Theme.warning)
            Text("Standard runtime currently holds \(state.loadedModels.count) model\(state.loadedModels.count == 1 ? "" : "s") in Unified Memory. Unload standard models before loading large MoE weights in Optimized Mode.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer()
            Button("Unload Standard Models") {
                Task { await state.unloadAll(force: true) }
            }
            .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.warning.opacity(0.28), lineWidth: 0.7))
    }

    // MARK: Content Tabs

    @ViewBuilder
    private var contentArea: some View {
        switch subTab {
        case .overview:
            overviewAndModelsView
        case .discover:
            discoverAndSearchView
        case .hardware:
            hardwareAndFoldersView
        case .engine:
            connectionsAndEngineView
        }
    }

    // MARK: 1. Overview & Models

    private var overviewAndModelsView: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionCard(
                title: "RAM Saver, 2x Context & Power Mode",
                subtitle: "Applies automatically to every standard model load in Live Models and Chat — pick one preset below."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ramPresetButton(
                            id: "eco",
                            title: "Eco · Min RAM",
                            detail: "8K–16K context · lowest RAM & battery · 3m idle unload",
                            symbol: "leaf.fill",
                            tint: Theme.success,
                            selected: state.powerProfile == "eco"
                        )
                        ramPresetButton(
                            id: "balanced",
                            title: "Balanced · 2x Context",
                            detail: "16K–24K (2x) context · saves ~2.4 GB RAM · recommended",
                            symbol: "memorychip",
                            tint: Theme.accent,
                            selected: state.powerProfile == "balanced" && state.lowRamMode
                        )
                        ramPresetButton(
                            id: "performance",
                            title: "Performance · Max 2x",
                            detail: "32K–64K (2x) context · 512 batch · fastest throughput",
                            symbol: "bolt.fill",
                            tint: Theme.vizAmber,
                            selected: state.powerProfile == "performance" && !state.lowRamMode
                        )
                    }
                    HStack(spacing: 12) {
                        Toggle("Low-RAM Memory Saver (Flash Attention + auto-evict idle models)", isOn: $state.lowRamMode)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Button {
                            state.workspace = .optimizationLab
                        } label: {
                            Label("Open Optimization Lab", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                }
            }

            HStack(spacing: 10) {
                Metric(
                    label: "Optimization Engine",
                    value: state.magnitudeOn ? "Online" : (installed ? "Standby" : "Setup Needed"),
                    detail: state.magnitudeOn ? "Loopback :\(ports.magnitudePort)" : "Toggle ON to start",
                    tint: state.magnitudeOn ? Theme.success : Theme.vizAmber
                )
                Metric(
                    label: "Loaded in Memory",
                    value: "\(state.magnitudeModels.count)",
                    detail: state.magnitudeModels.isEmpty
                        ? (state.magnitudeAvailableModels.isEmpty ? "no active optimized model" : "\(state.magnitudeAvailableModels.count) available on disk")
                        : "active · \(state.magnitudeAvailableModels.count) on disk",
                    tint: state.magnitudeModels.isEmpty ? Theme.textSecondary : Theme.vizAmber
                )
                Metric(
                    label: "Memory Headroom",
                    value: "\(state.status?.memory?.freePct ?? 0)%",
                    detail: "admission \(state.status?.memory?.admissionMb ?? 0) MB",
                    tint: (state.status?.memory?.freePct ?? 100) < 15 ? Theme.warning : Theme.textPrimary
                )
                Metric(
                    label: "Measured Speed",
                    value: latestBenchmarkLabel,
                    detail: latestBenchmarkDetail,
                    tint: lastBenchmarks.isEmpty ? Theme.textSecondary : Theme.vizCyan
                )
            }

            // 3-Tier Offloading Pipeline Card
            SectionCard(
                title: "Tiered Sparse-MoE Execution Architecture",
                subtitle: "When Optimized Mode is ON, AI Studio compiles per-chip kernels and spreads weights across three memory tiers — plus auto-routes Managed Gateway (:17817) traffic."
            ) {
                HStack(spacing: 10) {
                    tierCard(
                        tier: "TIER 1",
                        title: "GPU / Metal VRAM",
                        detail: "Hot attention layers, flexing KV cache, shared prefix cache & active router experts.",
                        symbol: "cpu.fill",
                        tint: Theme.vizAmber
                    )
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    tierCard(
                        tier: "TIER 2",
                        title: "Unified System RAM",
                        detail: "Warm MoE experts and overflow layers stream with zero-copy Apple Silicon prefetch.",
                        symbol: "memorychip",
                        tint: Theme.vizCyan
                    )
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    tierCard(
                        tier: "TIER 3",
                        title: "NVMe SSD Stream",
                        detail: "Cold experts stream directly from NVMe storage so 30B–400B+ MoE models fit locally.",
                        symbol: "internaldrive.fill",
                        tint: Theme.vizPurple
                    )
                }
            }

            // Active Optimized Models + Live Benchmark
            SectionCard(
                title: "Loaded in Memory (\(state.magnitudeModels.count))",
                subtitle: "Models currently resident in VRAM / Unified RAM on the Optimization Engine — chat natively, benchmark tok/s, inspect placement, or unload."
            ) {
                if state.magnitudeModels.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Theme.vizAmber)
                        Text(state.magnitudeOn
                             ? (state.magnitudeAvailableModels.isEmpty
                                ? "No model is currently loaded in memory. Pick any local model below or search Hugging Face in Discover."
                                : "No model is currently loaded in memory — \(state.magnitudeAvailableModels.count) optimized model\(state.magnitudeAvailableModels.count == 1 ? "" : "s") available on disk below.")
                             : "Turn on Optimized Mode above to start the tiered optimization engine.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(state.magnitudeModels, id: \.self) { modelID in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Theme.vizAmber.opacity(0.16))
                                            .frame(width: 30, height: 30)
                                        Image(systemName: "square.stack.3d.up.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(Theme.vizAmber)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(modelID)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(Theme.textPrimary)
                                            StatusPill(text: "OPTIMIZED", color: Theme.vizAmber)
                                            if let bench = lastBenchmarks[modelID], bench.error == nil {
                                                StatusPill(
                                                    text: String(format: "%.1f tok/s · %dms TTFT", bench.tokensPerSecond, bench.ttftMs),
                                                    color: Theme.vizCyan
                                                )
                                            }
                                        }
                                        Text("Tiered VRAM / RAM / NVMe active · auto-routed in Chat & Managed Gateway (:17817)")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    Button("Chat") {
                                        state.openInChat(modelID)
                                    }
                                    .buttonStyle(GoldButtonStyle())

                                    Button("Benchmark") {
                                        Task { await runLiveBenchmark(modelID) }
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(busyMessage != nil)
                                    .help("Measure live TTFT and decode tokens/sec on this active optimized model")

                                    Button("Inspect") {
                                        inspectModelID = modelID
                                        subTab = .discover
                                        Task { await inspectModel(modelID) }
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(!installed || busyMessage != nil)
                                    .help("Inspect quant ladder and VRAM / RAM / NVMe byte placement")

                                    Button("Copy ID") {
                                        copyToClipboard(modelID, label: "model ID")
                                    }
                                    .buttonStyle(QuietButtonStyle())

                                    Button("Unload") {
                                        Task { await state.unloadOptimizedModel(modelID) }
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(state.busyLabels.contains("magnitude:unload") || state.busyLabels.contains("magnitude:unload:\(modelID)"))
                                }
                            }
                            .padding(.vertical, 6)
                            if modelID != state.magnitudeModels.last { Divider() }
                        }
                    }
                }
            }

            if !state.magnitudeAvailableModels.isEmpty {
                let unloadedAvailable = state.magnitudeAvailableModels.filter { !state.magnitudeModels.contains($0) }
                SectionCard(
                    title: "Available on Disk (\(state.magnitudeAvailableModels.count))",
                    subtitle: "Models discovered across your enabled folders — ready to load into memory on demand without consuming RAM until loaded."
                ) {
                    if unloadedAvailable.isEmpty {
                        Text("All discovered optimized models are currently loaded above.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(unloadedAvailable, id: \.self) { modelID in
                                HStack(spacing: 9) {
                                    Image(systemName: "internaldrive")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .frame(width: 18)
                                    Text(modelID)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    if modelID.lowercased().contains("ternary-bonsai") || modelID.lowercased().contains("ptq1") {
                                        StatusPill(text: "PTQ1_0 · USE PRISMML", color: Theme.warning)
                                    }
                                    StatusPill(text: "ON DISK", color: Theme.textSecondary)
                                    Button("Inspect") {
                                        inspectModelID = modelID
                                        subTab = .discover
                                        Task { await inspectModel(modelID) }
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .disabled(!installed || busyMessage != nil)

                                    Button("Load") {
                                        Task { await state.launchOptimizedModel(modelID) }
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.vizAmber)
                                    .disabled(state.busyLabels.contains("magnitude:\(modelID)"))
                                }
                                .padding(.vertical, 5)
                                if modelID != unloadedAvailable.last { Divider() }
                            }
                        }
                    }
                }
            }

            // Launch Local Models & Speculative Decoding Drafters
            SectionCard(
                title: "Launch Local Models & Speculative Decoding",
                subtitle: "Launch any installed GGUF / MoE model with tiered offloading, configure speculative drafters, or load a specific model ID."
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        TextField("Load specific optimized model ID", text: $customModelID)
                            .textFieldStyle(.roundedBorder)
                        let trimmedCustom = customModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button("Load Optimized") {
                            guard !trimmedCustom.isEmpty else { return }
                            Task { await state.launchOptimizedModel(trimmedCustom) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busyMessage != nil || trimmedCustom.isEmpty || state.busyLabels.contains("magnitude:\(trimmedCustom)"))

                        Button("Remove") {
                            guard !trimmedCustom.isEmpty else { return }
                            Task { await runCLIAction(label: "Removing \(trimmedCustom)…", args: ["models", "rm", trimmedCustom]) }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed || trimmedCustom.isEmpty)
                    }

                    // Speculative Decoding Drafter Controls
                    HStack(spacing: 8) {
                        TextField("Model ID for speculative drafter", text: $drafterModelID)
                            .textFieldStyle(.roundedBorder)
                        Picker("Drafter", selection: $drafterChoice) {
                            Text("Auto Drafter").tag("auto")
                            Text("Disable Drafter").tag("none")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                        Button("Apply Drafter") {
                            let target = drafterModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !target.isEmpty else { return }
                            Task { await runCLIAction(label: "Configuring speculative drafter for \(target)…", args: ["models", "drafter", target, drafterChoice]) }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed || drafterModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !residentLocalModels.isEmpty {
                        Divider()
                        VStack(spacing: 0) {
                            ForEach(residentLocalModels) { model in
                                let isOpt = state.isModelOptimized(model.id)
                                HStack(spacing: 9) {
                                    Image(systemName: isOpt ? "square.stack.3d.up.fill" : "cube.box")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(isOpt ? Theme.vizAmber : Theme.textSecondary)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(model.id)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .lineLimit(1)
                                        Text("\(model.quantization ?? "GGUF") · \(model.publisher ?? "local")")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    if isOpt {
                                        StatusPill(text: "RUNNING", color: Theme.success)
                                        Button("Chat") { state.openInChat(model.id) }
                                            .buttonStyle(.borderless)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Theme.vizAmber)
                                    } else {
                                        Button("Inspect") {
                                            inspectModelID = model.id
                                            subTab = .discover
                                            Task { await inspectModel(model.id) }
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .disabled(!installed || busyMessage != nil)

                                        Button("Load Optimized") {
                                            Task { await state.launchOptimizedModel(model.id) }
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.vizAmber)
                                        .disabled(state.busyLabels.contains("magnitude:\(model.id)"))
                                    }
                                }
                                .padding(.vertical, 5)
                                if model.id != residentLocalModels.last?.id { Divider() }
                            }
                        }
                    }

                    if !actionOutput.isEmpty {
                        terminalBox(actionOutput)
                    }
                }
            }
        }
    }

    // MARK: 2. Discover & HF Search

    private var discoverAndSearchView: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionCard(
                title: "Search Hugging Face & Pull Optimized Models",
                subtitle: "Search Hugging Face with automatic hardware fit scoring, inspect quant & VRAM/RAM/NVMe byte placement, or pull & cancel downloads."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Search Hugging Face (e.g. qwen3, deepseek, llama, glm, gemma)", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                Task { await searchHuggingFace() }
                            }
                        Button("Search HF") {
                            Task { await searchHuggingFace() }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busyMessage != nil || !installed || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 8) {
                        TextField("Model ID or HF repo[:QUANT] to pull (e.g. Qwen/Qwen3-30B-A3B)", text: $pullModelID)
                            .textFieldStyle(.roundedBorder)
                        let trimmedPull = pullModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button("Pull Model") {
                            guard !trimmedPull.isEmpty else { return }
                            Task { await runCLIAction(label: "Pulling \(trimmedPull)…", args: ["models", "pull", trimmedPull]) }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busyMessage != nil || !installed || trimmedPull.isEmpty)

                        Button("Cancel Pull") {
                            guard !trimmedPull.isEmpty else { return }
                            Task { await runCLIAction(label: "Cancelling \(trimmedPull)…", args: ["models", "cancel", trimmedPull]) }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed || trimmedPull.isEmpty)
                    }

                    if !searchOutput.isEmpty {
                        terminalBox(searchOutput)
                    }
                }
            }

            SectionCard(
                title: "Quant & Memory Placement Inspector",
                subtitle: "See every quantization's size, predicted tok/s, context depth, and exact VRAM / Unified RAM / NVMe byte split before downloading."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Model ID or Hugging Face URL / owner/repo[:QUANT]", text: $inspectModelID)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                let target = inspectModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !target.isEmpty { Task { await inspectModel(target) } }
                            }
                        Button("Inspect Placement") {
                            let target = inspectModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !target.isEmpty else { return }
                            Task { await inspectModel(target) }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed || inspectModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    terminalBox(inspectOutput.isEmpty ? "Enter a model ID or HF repo above and click Inspect Placement." : inspectOutput)
                }
            }

            SectionCard(
                title: "Hardware-Matched Recommendations & Families",
                subtitle: "Top sparse-MoE and quantized models ranked for your Apple Silicon memory and NVMe speed."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            Task { await refreshRecommendationsAndFamilies() }
                        } label: {
                            Label("Refresh Recommendations", systemImage: "sparkles")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)
                        Spacer()
                    }
                    terminalBox(recommendOutput.isEmpty ? "Click Refresh Recommendations to score models for your hardware." : recommendOutput)
                    if !familiesOutput.isEmpty {
                        Text("Supported Model Families")
                            .font(ThemeFont.micro)
                            .foregroundStyle(Theme.textSecondary)
                        terminalBox(familiesOutput)
                    }
                }
            }
        }
        .task {
            if installed && state.magnitudeOn && recommendOutput.isEmpty {
                await refreshRecommendationsAndFamilies()
            }
        }
    }

    // MARK: 3. Hardware & Folders

    private var hardwareAndFoldersView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Button {
                    Task { await refreshHardwareAndFolders() }
                } label: {
                    Label("Scan Hardware & Folders", systemImage: "arrow.clockwise")
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(busyMessage != nil || !installed)

                if !installed {
                    Text("Install the optimization runtime CLI to inspect hardware tiering and shared folders.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }

            SectionCard(
                title: "Zero-Duplication Multi-App Weight Sharing",
                subtitle: "Reuse GGUF weights already downloaded by LM Studio, Hugging Face, Ollama, or llama.cpp without copying gigabytes of files."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(autoFolders, id: \.id) { folder in
                            HStack(spacing: 8) {
                                Image(systemName: folder.symbol)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.vizAmber)
                                    .frame(width: 20)
                                Text(folder.name)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Button("Enable") {
                                    Task { await runCLIAction(label: "Enabling \(folder.name) folder…", args: ["models", "folders", "enable", folder.id]) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                                .disabled(busyMessage != nil || !installed)

                                Button("Disable") {
                                    Task { await runCLIAction(label: "Disabling \(folder.name) folder…", args: ["models", "folders", "disable", folder.id]) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                                .disabled(busyMessage != nil || !installed)
                            }
                            .padding(9)
                            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            pickAndAddCustomFolder()
                        } label: {
                            Label("Add Custom GGUF Folder…", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)
                        Spacer()
                    }

                    terminalBox(foldersOutput.isEmpty ? "Click Scan Hardware & Folders to view active model directories." : foldersOutput)
                }
            }

            SectionCard(
                title: "Hardware Tier Profile",
                subtitle: "Detected Apple Silicon Unified Memory, GPU VRAM budget, and NVMe SSD throughput."
            ) {
                terminalBox(hardwareOutput.isEmpty ? "Click Scan Hardware & Folders to inspect your machine's tiering profile." : hardwareOutput)
            }

            SectionCard(
                title: "Full Optimized Model Inventory",
                subtitle: "All local GGUF / MoE weights discovered across every enabled folder."
            ) {
                terminalBox(modelsListOutput.isEmpty ? "No inventory loaded yet." : modelsListOutput)
            }
        }
        .task {
            if installed && state.magnitudeOn && (hardwareOutput.isEmpty || hardwareOutput.contains("No Magnitude service")) {
                await refreshHardwareAndFolders()
            }
        }
    }

    // MARK: 4. Connections & Engine

    private var connectionsAndEngineView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // AI Studio Managed Gateway Advantage Banner
            HStack(spacing: 10) {
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.vizAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI Studio Managed Gateway Auto-Routing (:17817)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Any client already connected to AI Studio's Managed Gateway automatically routes to your active Optimized model with X-Studio-Engine: optimized and full Usage telemetry — zero reconfiguration required.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            .padding(12)
            .background(Theme.vizAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.vizAmber.opacity(0.32), lineWidth: 0.8))

            // One-Click Agent Harness Connections
            SectionCard(
                title: "One-Click Coding Agent Connections",
                subtitle: "Directly wire Claude Code, Codex, OpenCode, Cline, Pi, Hermes, OpenClaw, or Oh My Pi to the local optimization engine."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(ServiceManager.supportedAgentHarnesses, id: \.id) { agent in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(agent.name)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(agent.subtitle)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Button("Connect") {
                                    Task { await runCLIAction(label: "Connecting \(agent.name)…", args: ["connections", "connect", agent.id]) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                                .disabled(busyMessage != nil || !installed)

                                Button("Remove") {
                                    Task { await runCLIAction(label: "Disconnecting \(agent.name)…", args: ["connections", "remove", agent.id]) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                                .disabled(busyMessage != nil || !installed)
                            }
                            .padding(9)
                            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            Task { await runCLIAction(label: "Syncing all connected agents…", args: ["connections", "sync"]) }
                        } label: {
                            Label("Sync All Agents", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)

                        Button {
                            Task { await refreshConnections() }
                        } label: {
                            Label("Refresh Status", systemImage: "list.bullet")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)
                    }

                    if !connectionsOutput.isEmpty {
                        terminalBox(connectionsOutput)
                    }
                }
            }

            SectionCard(
                title: "Optimized Inference Endpoints (Loopback Only)",
                subtitle: "Direct loopback endpoints for OpenAI and Anthropic SDKs, plus AI Studio's unified Managed Gateway."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    endpointRow(label: "AI Studio Managed Gateway (Auto-Routes Optimized + Standard)", value: "http://127.0.0.1:\(ports.gatewayPort)/v1")
                    endpointRow(label: "Direct Optimized OpenAI Base URL", value: ports.magnitudeOpenAIURL.absoluteString)
                    endpointRow(label: "Direct Optimized Anthropic Base URL (Claude Code)", value: ports.magnitudeAnthropicURL.absoluteString)
                    snippetCard(
                        title: "Claude Code (zsh)",
                        code: "ANTHROPIC_BASE_URL=\(ports.magnitudeAnthropicURL.absoluteString) ANTHROPIC_API_KEY=local claude"
                    )
                    snippetCard(
                        title: "ZCode / OpenAI SDK",
                        code: "OPENAI_BASE_URL=\(ports.magnitudeOpenAIURL.absoluteString)\nOPENAI_API_KEY=local"
                    )
                }
            }

            SectionCard(
                title: "Optimization Engine Lifecycle & Updates",
                subtitle: "Managed background runtime (\(versionText.isEmpty ? "local binary" : versionText)) bound strictly to 127.0.0.1:\(ports.magnitudePort)."
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        if !installed {
                            Button {
                                Task { await installRuntime() }
                            } label: {
                                Label("Install Optimization Runtime", systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(busyMessage != nil)
                        }
                        Button {
                            Task { await restartRuntime() }
                        } label: {
                            Label("Restart Engine", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)

                        Button {
                            Task { await runCLIAction(label: "Checking for runtime updates…", args: ["update", "check"]) }
                        } label: {
                            Label("Check Updates", systemImage: "sparkles")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)

                        Button {
                            Task { await runCLIAction(label: "Updating optimization runtime…", args: ["update"]) }
                        } label: {
                            Label("Update Engine", systemImage: "arrow.up.circle")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busyMessage != nil || !installed)

                        Button {
                            Task { await refreshLogsAndStatus() }
                        } label: {
                            Label("Refresh Logs", systemImage: "doc.text.magnifyingglass")
                        }
                        .buttonStyle(QuietButtonStyle())

                        Button("Copy Log Tail") {
                            copyToClipboard(logOutput, label: "engine logs")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(logOutput.isEmpty)
                    }

                    if !statusOutput.isEmpty {
                        terminalBox(statusOutput)
                    }
                    terminalBox(logOutput.isEmpty ? "No runtime logs recorded yet." : logOutput)
                }
            }
        }
        .task {
            await refreshLogsAndStatus()
            if installed && state.magnitudeOn && connectionsOutput.isEmpty {
                await refreshConnections()
            }
        }
    }

    // MARK: UI Components

    private func ramPresetButton(
        id: String,
        title: String,
        detail: String,
        symbol: String,
        tint: Color,
        selected: Bool
    ) -> some View {
        Button {
            state.applyOptimizationPreset(id)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(tint)
                    }
                }
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? tint.opacity(0.10) : Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? tint.opacity(0.75) : Theme.separator, lineWidth: selected ? 1.3 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    private func tierCard(tier: String, title: String, detail: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(tier)
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 0.7))
    }

    private func terminalBox(_ text: String) -> some View {
        ScrollView([.vertical, .horizontal]) {
            Text(text)
                .font(ThemeFont.mono)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(maxHeight: 220)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator, lineWidth: 0.6))
    }

    private func endpointRow(label: String, value: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(value)
                    .font(ThemeFont.mono)
                    .foregroundStyle(Theme.accent)
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Copy") { copyToClipboard(value, label: label) }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(10)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
    }

    private func snippetCard(title: String, code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(ThemeFont.micro)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button("Copy") { copyToClipboard(code, label: title) }
                    .buttonStyle(QuietButtonStyle())
            }
            Text(code)
                .font(ThemeFont.mono)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func copyToClipboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.toast = "Copied \(label)"
    }

    private func pickAndAddCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add Model Folder"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await runCLIAction(label: "Adding folder \(url.lastPathComponent)…", args: ["models", "folders", "add", url.path])
            }
        }
    }

    // MARK: Actions

    private func toggleOptimization(_ enabled: Bool) async {
        busyMessage = enabled ? "Enabling…" : "Disabling…"
        errorMessage = nil
        defer { busyMessage = nil }
        await state.setOptimizationEnabled(enabled)
        await refreshInstallationAndStatus()
    }

    private func refreshAll() async {
        await refreshInstallationAndStatus()
        switch subTab {
        case .overview:
            break
        case .discover:
            if installed && state.magnitudeOn { await refreshRecommendationsAndFamilies() }
        case .hardware:
            if installed && state.magnitudeOn { await refreshHardwareAndFolders() }
        case .engine:
            await refreshLogsAndStatus()
            if installed && state.magnitudeOn { await refreshConnections() }
        }
    }

    private func refreshInstallationAndStatus() async {
        installed = await ServiceManager.shared.magnitudeInstalled()
        if installed {
            let ver = await ServiceManager.shared.runMagnitudeCLI(["--version"])
            versionText = ver.output.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            versionText = ""
        }
        let up = await ServiceManager.shared.magnitudeUp()
        state.magnitudeOn = up
        if up {
            async let loaded = ServiceManager.shared.magnitudeModels(force: true)
            async let avail = ServiceManager.shared.magnitudeAvailableModels()
            state.magnitudeModels = await loaded
            state.magnitudeAvailableModels = await avail
        } else {
            state.magnitudeModels = []
            state.magnitudeAvailableModels = []
        }
    }

    private func runLiveBenchmark(_ modelID: String) async {
        busyMessage = "Benchmarking \(modelID)…"
        errorMessage = nil
        defer { busyMessage = nil }
        let res = await ServiceManager.shared.benchmarkOptimizedModel(modelID)
        lastBenchmarks[modelID] = res
        if let err = res.error {
            errorMessage = "Benchmark failed for \(modelID): \(err)"
        } else {
            actionOutput = String(
                format: "Benchmark [%@] — %.1f tok/s | TTFT %d ms | Total %d ms | %d tokens",
                modelID, res.tokensPerSecond, res.ttftMs, res.totalMs, res.completionTokens
            )
            state.toast = String(format: "%@: %.1f tok/s (TTFT %dms)", modelID, res.tokensPerSecond, res.ttftMs)
        }
    }

    private func searchHuggingFace() async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !q.hasPrefix("-") else { return }
        busyMessage = "Searching Hugging Face for \(q)…"
        errorMessage = nil
        defer { busyMessage = nil }
        let res = await ServiceManager.shared.runMagnitudeCLI(["models", "search", q, "--limit", "12"])
        searchOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if res.code != 0 {
            errorMessage = searchOutput.isEmpty ? "Search failed (exit \(res.code))" : searchOutput
        }
    }

    private func inspectModel(_ modelID: String) async {
        let target = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !target.hasPrefix("-") else { return }
        busyMessage = "Inspecting \(target)…"
        errorMessage = nil
        defer { busyMessage = nil }
        let res = await ServiceManager.shared.runMagnitudeCLI(["models", "show", target])
        inspectOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if res.code != 0 {
            errorMessage = inspectOutput.isEmpty ? "Inspect failed (exit \(res.code))" : inspectOutput
        }
    }

    private func installRuntime() async {
        busyMessage = "Installing runtime…"
        errorMessage = nil
        defer { busyMessage = nil }
        let res = await ServiceManager.shared.installMagnitude()
        actionOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        await refreshInstallationAndStatus()
        if res.code == 0 && installed {
            state.toast = "Optimization runtime installed"
            await state.setOptimizationEnabled(true)
            await refreshInstallationAndStatus()
        } else {
            errorMessage = actionOutput.isEmpty ? "Runtime installation failed (exit \(res.code))." : actionOutput
        }
    }

    private func restartRuntime() async {
        busyMessage = "Restarting engine…"
        errorMessage = nil
        defer { busyMessage = nil }
        _ = await ServiceManager.shared.stopMagnitude()
        try? await Task.sleep(nanoseconds: 500_000_000)
        let res = await ServiceManager.shared.startMagnitude()
        actionOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        await refreshInstallationAndStatus()
        if state.magnitudeOn {
            state.toast = "Optimization engine restarted"
        } else {
            errorMessage = actionOutput.isEmpty ? "Engine did not restart cleanly." : actionOutput
        }
    }

    private func runCLIAction(label: String, args: [String]) async {
        busyMessage = label
        errorMessage = nil
        defer { busyMessage = nil }
        let res = await ServiceManager.shared.runMagnitudeCLI(args)
        actionOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if res.code != 0 {
            errorMessage = actionOutput.isEmpty ? "Command failed (exit \(res.code))" : actionOutput
        } else {
            state.toast = "Completed optimization action"
            await refreshInstallationAndStatus()
            if subTab == .hardware {
                await refreshHardwareAndFolders()
            } else if subTab == .engine {
                await refreshConnections()
            }
        }
    }

    private func refreshRecommendationsAndFamilies() async {
        guard installed else { return }
        async let rec = ServiceManager.shared.runMagnitudeCLI(["models", "recommend"])
        async let fam = ServiceManager.shared.runMagnitudeCLI(["models", "families"])
        recommendOutput = (await rec).output.trimmingCharacters(in: .whitespacesAndNewlines)
        familiesOutput = (await fam).output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refreshHardwareAndFolders() async {
        guard installed else { return }
        async let hw = ServiceManager.shared.runMagnitudeCLI(["hardware"])
        async let list = ServiceManager.shared.runMagnitudeCLI(["models", "list", "--all"])
        async let folders = ServiceManager.shared.runMagnitudeCLI(["models", "folders", "list"])
        hardwareOutput = (await hw).output.trimmingCharacters(in: .whitespacesAndNewlines)
        modelsListOutput = (await list).output.trimmingCharacters(in: .whitespacesAndNewlines)
        foldersOutput = (await folders).output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refreshConnections() async {
        guard installed else { return }
        let res = await ServiceManager.shared.runMagnitudeCLI(["connections", "list"])
        connectionsOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refreshLogsAndStatus() async {
        let st = await ServiceManager.shared.run(["magnitude", "status"])
        statusOutput = st.output.trimmingCharacters(in: .whitespacesAndNewlines)
        logOutput = await ServiceManager.shared.readMagnitudeLog()
    }
}

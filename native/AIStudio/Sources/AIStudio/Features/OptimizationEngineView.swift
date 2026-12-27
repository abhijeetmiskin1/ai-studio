import AppKit
import SwiftUI

/// Unified Model Optimization hub combining AI Studio's Native Engine 2.0
/// (1-click presets, live RAM/2x context estimator, benchmarking, API verification, HF search)
/// with Optimization Lab's advanced backend matrix, compression registry, MoE inspector,
/// saved profiles, and repository radar — zero duplicate tabs or controls.
struct OptimizationEngineView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var labVM = OptimizationLabViewModel()

    enum SectionTab: String, CaseIterable, Identifiable {
        case overview = "Overview & Load"
        case benchmarks = "Benchmarks & API"
        case backends = "Backends & MoE"
        case diagnostics = "Diagnostics & HF"

        var id: String { rawValue }
    }

    struct ProfileEstimate: Decodable {
        let context: Int
        let estimate_mb: Int
        let savings_mb: Int
        let kv_quant: String
        let eval_batch: Int?
        let ttl_s: Int?
    }

    struct ModelEstimatePayload: Decodable {
        let model: String
        let ultra_low_ram: ProfileEstimate?
        let eco: ProfileEstimate
        let balanced: ProfileEstimate
        let speed: ProfileEstimate?
        let quality: ProfileEstimate?
        let performance: ProfileEstimate
    }

    struct AutoTunePayload: Decodable {
        let model: String
        let recommended_profile: String
        let recommended_label: String
        let context: Int
        let eval_batch: Int
        let kv_quant: String
        let ttl_s: Int
        let estimate_mb: Int
        let safe_budget_mb: Int
        let fits_safely: Bool
        let reason: String
    }

    struct LastLoadReceipt: Decodable {
        struct Requested: Decodable {
            let context_length: Int?
            let eval_batch_size: Int?
            let flash_attention: Bool?
            let offload_kv_cache_to_gpu: Bool?
            let ttl: Int?
            let kv_cache_quantization: String?
        }
        let model: String?
        let applied_at: String?
        let method: String?
        let power_profile: String?
        let requested: Requested?
    }

    @State private var activeTab: SectionTab = .overview
    @State private var tabOpacity: Double = 1.0
    @State private var selectedModelToLoad: String = ""
    @State private var modelEstimate: ModelEstimatePayload?
    @State private var autoTuneResult: AutoTunePayload?
    @State private var autoTuning: Bool = false
    @State private var lastLoadReceipt: LastLoadReceipt?
    @State private var showAdvancedTuning: Bool = false
    @State private var cliOutput: String = ""
    @State private var cliRunning: Bool = false
    @State private var apiTestOutput: String = ""
    @State private var apiTesting: Bool = false
    @State private var hfQuery: String = ""
    @State private var benchmarkResult: ServiceManager.OptimizedBenchmarkResult?
    @State private var benchmarking: Bool = false
    @State private var copiedEndpoint: String?

    private let mac = LocalMacProfile.current
    private var gatewayPort: String { String(StudioPortConfig.shared.gatewayPort) }
    private var openAIEndpoint: String { StudioPortConfig.shared.gatewayOpenAIURL.absoluteString }
    private var anthropicEndpoint: String { StudioPortConfig.shared.gatewayAnthropicURL.absoluteString }

    private var availableLocalModels: [String] {
        var list = state.models.map(\.id)
        for m in state.loadedModels where !list.contains(m.id) {
            list.insert(m.id, at: 0)
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            topChrome
            Divider().background(Theme.separator)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let banner = labVM.statusBanner {
                        statusBannerRow(text: banner, tint: Theme.success, icon: "checkmark.circle.fill")
                    }
                    if let err = labVM.errorMessage {
                        statusBannerRow(text: err, tint: Theme.warning, icon: "exclamationmark.triangle.fill")
                    }

                    Group {
                        switch activeTab {
                        case .overview:
                            overviewTabContent
                        case .benchmarks:
                            benchmarksTabContent
                        case .backends:
                            backendsTabContent
                        case .diagnostics:
                            diagnosticsTabContent
                        }
                    }
                    .opacity(tabOpacity)
                }
                .padding(24)
                .frame(maxWidth: 1120, alignment: .leading)
            }
        }
        .background(Theme.background)
        .onAppear {
            if selectedModelToLoad.isEmpty {
                selectedModelToLoad = state.loadedModels.first?.id ?? state.models.first?.id ?? ""
            }
            if !selectedModelToLoad.isEmpty {
                fetchEstimate(for: selectedModelToLoad)
                labVM.selectedModelID = selectedModelToLoad
            }
            if cliOutput.isEmpty {
                runEngineCommand(["hardware"])
            }
            fetchLastLoadReceipt()
        }
        .task {
            if labVM.snapshot == nil {
                await labVM.load()
            }
        }
        .onChange(of: selectedModelToLoad) { _, newValue in
            if !newValue.isEmpty {
                fetchEstimate(for: newValue)
                labVM.selectedModelID = newValue
            } else {
                modelEstimate = nil
            }
        }
        .onChange(of: state.loadedModels.map(\.id)) { _, _ in
            fetchLastLoadReceipt()
        }
        .onChange(of: activeTab) { _, newTab in
            if !reduceMotion {
                tabOpacity = 0.86
                withAnimation(.easeOut(duration: 0.14)) {
                    tabOpacity = 1.0
                }
            }
            if (newTab == .backends || newTab == .diagnostics), labVM.snapshot == nil, !labVM.isLoading {
                Task { await labVM.load() }
            }
        }
    }

    // MARK: - Top Header & Segmented Tab Bar

    private var topChrome: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Model Optimization")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        StatusPill(text: state.optimizationEnabled ? "ACTIVE" : "PAUSED",
                                   color: state.optimizationEnabled ? Theme.success : Theme.textSecondary)
                        StatusPill(text: state.optimizationModeTitle, color: Theme.vizAmber)
                        if ProcessInfo.processInfo.isLowPowerModeEnabled || state.thermalState == .serious || state.thermalState == .critical {
                            StatusPill(text: "AUTO-ECO", color: Theme.warning)
                        }
                    }
                    Text("Unified Low-RAM KV quantization, 2× adaptive context, benchmarking, backend matrix, and MoE inspector synced across Chat, CLI, and API.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Toggle("Native Engine", isOn: Binding(
                    get: { state.optimizationEnabled },
                    set: { val in Task { await state.setOptimizationEnabled(val) } }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12.5, weight: .medium))

                Button {
                    Task {
                        await state.refresh(full: true)
                        await labVM.load()
                    }
                    runEngineCommand(["hardware"])
                    if !selectedModelToLoad.isEmpty { fetchEstimate(for: selectedModelToLoad) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(QuietButtonStyle())
            }

            Picker("Section", selection: $activeTab) {
                ForEach(SectionTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Theme.surface)
    }

    private func statusBannerRow(text: String, tint: Color, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                labVM.statusBanner = nil
                labVM.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.35), lineWidth: 0.7))
    }

    // MARK: - Tab 1: Overview & Load

    private var overviewTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            liveSystemMetricsStrip
            presetCardsRow
            activeModelsAndLoaderCard
            if let saved = labVM.snapshot?.lab.savedProfiles, !saved.isEmpty {
                savedProfilesCard(saved)
            }
        }
    }

    private var liveSystemMetricsStrip: some View {
        let mem = state.status?.memory
        let freePct = mem?.freePct.map { "\($0)% free" } ?? "Checking…"
        let swapText = mem?.swapUsedMb.map { "\($0) MB swap" } ?? "0 MB swap"
        return HStack(spacing: 12) {
            metricCard(
                icon: "cpu",
                tint: Theme.vizCyan,
                label: "Apple Silicon",
                value: mac.chipName,
                detail: "\(mac.ramGB) GB Unified RAM · \(mac.freeDiskGB) GB free"
            )
            metricCard(
                icon: "memorychip",
                tint: (mem?.freePct ?? 50) < 20 ? Theme.warning : Theme.success,
                label: "Live Memory Headroom",
                value: freePct,
                detail: "\(swapText) · \(state.loadedModels.count) resident"
            )
            metricCard(
                icon: "network",
                tint: state.gatewayOn ? Theme.success : Theme.warning,
                label: "Managed API Gateway",
                value: state.gatewayOn ? "Online · :\(gatewayPort)" : "Standby · :\(gatewayPort)",
                detail: "Auto Low-RAM + 2× Context"
            )
        }
    }

    private func metricCard(icon: String, tint: Color, label: String, value: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                Text(value)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator))
    }

    private var presetCardsRow: some View {
        SectionCard(
            title: "1-Click Optimization Profiles",
            subtitle: state.optimizationModeSubtitle
        ) {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    presetTile(
                        id: "ultra_low_ram",
                        title: "Less RAM · Ultra Low",
                        badge: "MIN MEMORY",
                        icon: "leaf.fill",
                        tint: Theme.success,
                        selected: state.effectivePowerProfile == "ultra_low_ram",
                        estimate: modelEstimate?.ultra_low_ram ?? modelEstimate?.eco,
                        bullets: [
                            "4K–8K adaptive ctx · single-slot eviction",
                            "Batch 64 · Flash Attention · 2m idle TTL",
                            "Q4_0 KV cache estimate (lowest RAM)"
                        ]
                    )
                    presetTile(
                        id: "speed",
                        title: "Speed · Max tok/s",
                        badge: "FASTEST",
                        icon: "hare.fill",
                        tint: Theme.vizCyan,
                        selected: state.effectivePowerProfile == "speed",
                        estimate: modelEstimate?.speed ?? modelEstimate?.performance,
                        bullets: [
                            "12K–32K ctx · keeps prefill snappy",
                            "Batch 1024 · GPU KV offload · 10m TTL",
                            "Warm resident slot avoids cold reloads"
                        ]
                    )
                    presetTile(
                        id: "quality",
                        title: "Best Results · FP16 KV",
                        badge: "MAX QUALITY",
                        icon: "sparkles",
                        tint: Theme.vizPurple,
                        selected: state.effectivePowerProfile == "quality",
                        estimate: modelEstimate?.quality ?? modelEstimate?.performance,
                        bullets: [
                            "32K–64K full adaptive context window",
                            "Batch 512 · Flash Attention · 15m TTL",
                            "FP16 KV estimate (zero KV quant loss)"
                        ]
                    )
                    presetTile(
                        id: "balanced",
                        title: "All-Round · Balanced 2×",
                        badge: "RECOMMENDED",
                        icon: "bolt.shield.fill",
                        tint: Theme.vizAmber,
                        selected: state.effectivePowerProfile == "balanced",
                        estimate: modelEstimate?.balanced,
                        bullets: [
                            "16K–24K (2×) adaptive context budget",
                            "Batch 256 · Flash Attention · 5m TTL",
                            "Best daily mix of RAM, speed & quality"
                        ]
                    )
                }
                Text("Applied directly via LM Studio REST: context_length, eval_batch_size, flash_attention, offload_kv_cache_to_gpu, and idle TTL. KV quantization figures are modeled RAM estimates.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func presetTile(
        id: String,
        title: String,
        badge: String,
        icon: String,
        tint: Color,
        selected: Bool,
        estimate: ProfileEstimate?,
        bullets: [String]
    ) -> some View {
        Button {
            state.applyOptimizationPreset(id)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(tint)
                    } else {
                        StatusPill(text: badge, color: tint)
                    }
                }
                if let est = estimate {
                    HStack(spacing: 8) {
                        Text("\(est.context / 1024)K ctx · ~\(String(format: "%.1f", Double(est.estimate_mb) / 1024.0)) GB")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                        if est.savings_mb > 0 {
                            Text("saves ~\(est.savings_mb) MB")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.success)
                        } else {
                            Text("FP16 full KV")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(tint)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(bullets, id: \.self) { b in
                        Text("• \(b)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (selected ? tint.opacity(0.12) : Theme.background.opacity(0.55)),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? tint : Theme.separator, lineWidth: selected ? 1.5 : 0.8)
            )
        }
        .buttonStyle(StudioPressButtonStyle(pressScale: 0.985, hoverScale: 1.006))
    }

    private var activeModelsAndLoaderCard: some View {
        SectionCard(
            title: "Active Optimized Models & Live RAM Estimator",
            subtitle: "Preview estimated RAM usage and 2× context budgets before loading with Flash Attention"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Picker("Model", selection: $selectedModelToLoad) {
                        if availableLocalModels.isEmpty {
                            Text("No local models found").tag("")
                        } else {
                            ForEach(availableLocalModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 420)

                    Button {
                        let target = selectedModelToLoad
                        guard !target.isEmpty else { return }
                        Task {
                            _ = await state.launchOptimizedModel(target)
                            runEngineCommand(["status"])
                            fetchLastLoadReceipt()
                        }
                    } label: {
                        Label("Load Optimized", systemImage: "bolt.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(selectedModelToLoad.isEmpty || state.busyLabels.contains("load:\(selectedModelToLoad)"))

                    if !selectedModelToLoad.isEmpty {
                        Button {
                            runAutoTune(for: selectedModelToLoad)
                        } label: {
                            Label(autoTuning ? "Tuning…" : "Auto-Tune", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(autoTuning)

                        Button("Inspect") {
                            activeTab = .diagnostics
                            runEngineCommand(["show", selectedModelToLoad])
                        }
                        .buttonStyle(QuietButtonStyle())
                    }

                    if !state.loadedModels.isEmpty {
                        Button("Unload All") {
                            Task {
                                await state.unloadOptimizedModel(nil)
                                runEngineCommand(["status"])
                            }
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    Spacer()
                }

                if let tuned = autoTuneResult, tuned.model == selectedModelToLoad {
                    HStack(spacing: 8) {
                        Image(systemName: tuned.fits_safely ? "wand.and.stars" : "exclamationmark.triangle.fill")
                            .foregroundStyle(tuned.fits_safely ? Theme.vizCyan : Theme.warning)
                        Text("Auto-Tune picked **\(tuned.recommended_label)** (\(tuned.context / 1024)K ctx · batch \(tuned.eval_batch) · \(tuned.kv_quant.uppercased()) KV) — \(tuned.reason)")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.vizCyan.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.vizCyan.opacity(0.32), lineWidth: 0.7))
                }

                if let est = modelEstimate {
                    HStack(spacing: 10) {
                        estimatePill(title: "Less RAM", est: est.ultra_low_ram ?? est.eco, tint: Theme.success, active: state.effectivePowerProfile == "ultra_low_ram")
                        estimatePill(title: "Speed", est: est.speed ?? est.performance, tint: Theme.vizCyan, active: state.effectivePowerProfile == "speed")
                        estimatePill(title: "Best Results", est: est.quality ?? est.performance, tint: Theme.vizPurple, active: state.effectivePowerProfile == "quality")
                        estimatePill(title: "All-Round", est: est.balanced, tint: Theme.vizAmber, active: state.effectivePowerProfile == "balanced")
                    }
                }

                DisclosureGroup(isExpanded: $showAdvancedTuning) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Context Window")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                Picker("Context", selection: $state.customContextOverride) {
                                    Text("Auto (Profile)").tag(0)
                                    Text("4K (4096)").tag(4096)
                                    Text("8K (8192)").tag(8192)
                                    Text("16K (16384)").tag(16384)
                                    Text("24K (24576)").tag(24576)
                                    Text("32K (32768)").tag(32768)
                                    Text("48K (49152)").tag(49152)
                                    Text("64K (65536)").tag(65536)
                                }
                                .labelsHidden()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("KV Cache Precision")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                Picker("KV Precision", selection: $state.kvQuantMode) {
                                    Text("Auto (Profile)").tag("auto")
                                    Text("Q4_0 · Min RAM").tag("q4_0")
                                    Text("Q8_0 · Balanced").tag("q8_0")
                                    Text("FP16 · Max Quality").tag("fp16")
                                }
                                .labelsHidden()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Eval Batch Size")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                Picker("Eval Batch", selection: $state.customEvalBatch) {
                                    Text("Auto (Profile)").tag(0)
                                    Text("64 (Min RAM)").tag(64)
                                    Text("128 (Eco)").tag(128)
                                    Text("256 (Balanced)").tag(256)
                                    Text("512 (Quality)").tag(512)
                                    Text("1024 (Max Speed)").tag(1024)
                                }
                                .labelsHidden()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Idle Unload TTL")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                Picker("TTL", selection: $state.customTTLSeconds) {
                                    Text("Auto (Profile)").tag(0)
                                    Text("2 min").tag(120)
                                    Text("5 min").tag(300)
                                    Text("10 min").tag(600)
                                    Text("15 min").tag(900)
                                    Text("30 min").tag(1800)
                                }
                                .labelsHidden()
                            }
                        }

                        HStack(spacing: 18) {
                            Toggle("Flash Attention", isOn: $state.flashAttentionEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Toggle("GPU KV Offload", isOn: $state.offloadKVCacheToGPU)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Toggle("Single-Slot Auto-Evict", isOn: $state.unloadOthersOnLoad)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Spacer()
                            if state.hasCustomOptimizationOverrides {
                                Button("Reset Defaults") {
                                    state.resetAdvancedOptimizationOverrides()
                                }
                                .buttonStyle(QuietButtonStyle())
                            }
                        }
                        .font(.system(size: 12))
                    }
                    .padding(.top, 8)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(Theme.vizAmber)
                        Text("Advanced Engine Tuning")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        if state.hasCustomOptimizationOverrides {
                            StatusPill(text: "CUSTOM", color: Theme.vizAmber)
                        }
                    }
                }
                .padding(10)
                .background(Theme.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))

                if let rec = lastLoadReceipt, let recModel = rec.model, !recModel.isEmpty, let req = rec.requested {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Theme.success)
                        Text("Verified Last Load (\(rec.method ?? "rest")): **\(recModel)** · \((req.context_length ?? 0) / 1024)K ctx · batch \(req.eval_batch_size ?? 0) · \((req.kv_cache_quantization ?? "auto").uppercased()) KV · \(req.ttl ?? 0)s TTL · FA \((req.flash_attention ?? true) ? "ON" : "OFF")")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }

                Divider().opacity(0.4)

                if state.loadedModels.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "memorychip")
                            .foregroundStyle(Theme.textTertiary)
                        Text("No model currently resident in RAM. Select a model above and click Load Optimized, or send an API request to port \(gatewayPort) for automatic Low-RAM cold loading.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(state.loadedModels, id: \.id) { model in
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.circle.fill")
                                .foregroundStyle(Theme.vizAmber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.id)
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Active · \(state.optimizationModeTitle)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Button("Benchmark") {
                                activeTab = .benchmarks
                                runBenchmark(for: model.id)
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(benchmarking)

                            Button("Chat") {
                                state.openInChat(model.id)
                            }
                            .buttonStyle(QuietButtonStyle())

                            Button("Unload") {
                                Task {
                                    await state.unload(model.id, force: true)
                                    runEngineCommand(["status"])
                                }
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(state.busyLabels.contains("unload:\(model.id)"))
                        }
                        .padding(10)
                        .background(Theme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    private func estimatePill(title: String, est: ProfileEstimate, tint: Color, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(active ? tint : Theme.textSecondary)
                Spacer()
                Text(est.kv_quant + " KV")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
            }
            Text("\(est.context / 1024)K ctx · ~\(String(format: "%.1f", Double(est.estimate_mb) / 1024.0)) GB RAM")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
            Text("Saves ~\(est.savings_mb) MB vs FP16")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.success)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((active ? tint.opacity(0.10) : Theme.background.opacity(0.55)), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? tint.opacity(0.6) : Theme.separator))
    }

    private func savedProfilesCard(_ saved: [SavedOptimizationProfile]) -> some View {
        SectionCard(
            title: "Saved Profiles (\(saved.count))",
            subtitle: "Reusable per-model configurations stored without modifying original model weights"
        ) {
            VStack(spacing: 8) {
                ForEach(saved) { prof in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(prof.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text("Backend: \(prof.backend ?? "auto") · Quant: \(prof.quantization ?? "default") · Context: \(prof.contextLength ?? 16384) · KV: \(prof.kvCache ?? "default")")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        if let mid = prof.modelID, !mid.isEmpty {
                            Button("Apply") {
                                Task {
                                    let ctx = prof.contextLength ?? 16384
                                    if (prof.backend ?? "").lowercased().contains("studio_native") {
                                        let detail = await state.launchOptimizedModel(mid)
                                        labVM.statusBanner = detail.isEmpty ? "Applied saved profile \(prof.name)." : detail
                                    } else {
                                        await state.loadModel(mid, context: ctx)
                                        labVM.statusBanner = "Applied saved profile \(prof.name) (context \(ctx))."
                                    }
                                }
                            }
                            .buttonStyle(QuietButtonStyle())
                        }
                        Button("Delete") {
                            Task { await labVM.deleteProfile(name: prof.name) }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.failure)
                    }
                    .padding(10)
                    .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Tab 2: Benchmarks & API

    private var benchmarksTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            benchmarkAndAPIVerifyCard
            apiEndpointsCard
        }
    }

    private var benchmarkAndAPIVerifyCard: some View {
        SectionCard(
            title: "Live Benchmark & Managed API Verification",
            subtitle: "Verify real TTFT, decode tok/s, and X-Studio-Optimization headers on 127.0.0.1:\(gatewayPort)"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        let target = state.loadedModels.first?.id ?? selectedModelToLoad
                        if !target.isEmpty { runBenchmark(for: target) }
                    } label: {
                        Label(benchmarking ? "Benchmarking…" : "Run Live Benchmark", systemImage: "speedometer")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(benchmarking || (state.loadedModels.isEmpty && selectedModelToLoad.isEmpty))

                    Button {
                        runAPITest()
                    } label: {
                        Label(apiTesting ? "Running 3-Protocol Suite…" : "Verify 3-Protocol API (:\(gatewayPort))", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(apiTesting)

                    if !state.gatewayOn {
                        Button("Start API Gateway (:\(gatewayPort))") {
                            Task {
                                _ = await ServiceManager.shared.startGateway()
                                await state.refresh(full: true)
                            }
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    Spacer()
                }

                if let res = benchmarkResult {
                    if let err = res.error {
                        Text("Benchmark error: \(err)")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.failure)
                    } else {
                        HStack(spacing: 14) {
                            metricBadge("Model", res.model)
                            metricBadge("TTFT", "\(res.ttftMs) ms")
                            metricBadge("Decode Speed", String(format: "%.1f tok/s", res.tokensPerSecond))
                            metricBadge("Tokens", "\(res.completionTokens)")
                            metricBadge("Total", "\(res.totalMs) ms")
                        }
                    }
                }

                if !apiTestOutput.isEmpty {
                    Text(apiTestOutput)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(apiTestOutput.contains("PASSED") ? Theme.success : Theme.warning)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func metricBadge(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }

    private var apiEndpointsCard: some View {
        SectionCard(
            title: "Optimized Local API Endpoints & 1-Click Agent Harnesses",
            subtitle: "All OpenAI & Anthropic API clients automatically get Low-RAM cold loading and 2× adaptive context via the Managed Gateway"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                endpointRow(label: "OpenAI-Compatible", value: openAIEndpoint)
                endpointRow(label: "Anthropic-Compatible", value: anthropicEndpoint)

                Divider().opacity(0.4)

                HStack(spacing: 8) {
                    Text("1-Click Agent Config:")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach([
                        ("claude-code", "Claude Code"),
                        ("codex", "Codex CLI"),
                        ("opencode", "OpenCode"),
                        ("cline", "Cline / Cursor")
                    ], id: \.0) { item in
                        Button(copiedEndpoint == "harness:\(item.0)" ? "Copied \(item.1)" : "Copy \(item.1)") {
                            copyHarnessConfig(item.0)
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - Tab 3: Backends & MoE

    @ViewBuilder
    private var backendsTabContent: some View {
        if let snap = labVM.snapshot {
            VStack(alignment: .leading, spacing: 18) {
                SectionCard(
                    title: "Intelligent Backend Recommendation",
                    subtitle: "Automatic runtime selection based on unified memory and model architecture"
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 8) {
                                StatusPill(text: "Selected: \(snap.recommendation.selectedBackend)", color: Theme.accent)
                                StatusPill(text: "Mode: \(snap.recommendation.selectionMode)", color: Theme.vizCyan)
                                StatusPill(text: String(format: "Size: %.1f GB", snap.recommendation.modelSizeGB), color: Theme.vizAmber)
                                if snap.recommendation.isMoE {
                                    StatusPill(text: "Sparse MoE", color: Theme.vizPurple)
                                }
                            }
                            Spacer()
                            Picker("Manual Override", selection: $labVM.manualBackendOverride) {
                                Text("Auto (Recommended)").tag("")
                                ForEach(snap.backends) { b in
                                    Text(b.name).tag(b.id)
                                }
                            }
                            .frame(width: 210)
                            .onChange(of: labVM.manualBackendOverride) { _, _ in Task { await labVM.load() } }
                        }
                        if !snap.nativeEngine.caveats.isEmpty {
                            ForEach(snap.nativeEngine.caveats, id: \.self) { c in
                                Text("• \(c)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }

                SectionCard(
                    title: "Apple Silicon Backend Capability Matrix",
                    subtitle: "Live detection of installed runtimes, KV quantization, speculative decoding, and MoE SSD streaming"
                ) {
                    VStack(spacing: 10) {
                        ForEach(snap.backends) { b in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(b.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                                    StatusPill(text: b.license, color: Theme.vizBlue)
                                    Spacer()
                                    StatusPill(text: b.running ? "Running" : (b.installed ? "Installed" : "Not Installed"),
                                               color: b.running ? Theme.success : (b.installed ? Theme.accent : Theme.textTertiary))
                                }
                                Text("\(b.performanceProfile) · macOS \(b.requiredMacosVersion) · KV Quant: \(b.kvCacheQuantSupport ? "Yes" : "No") · Speculative: \(b.speculativeDecoding ? "Yes" : "No")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                                HStack(spacing: 6) {
                                    if b.promptCaching { StatusPill(text: "Prompt Cache", color: Theme.success) }
                                    if b.moeDiskStreaming { StatusPill(text: "MoE SSD Streaming", color: Theme.vizAmber) }
                                    if b.visionSupport { StatusPill(text: "Vision", color: Theme.vizPurple) }
                                }
                            }
                            .padding(11)
                            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                SectionCard(
                    title: "Compression & Quantization Registry",
                    subtitle: "Hardware-gated workflows distinguishing Download, Convert, Quantize, Fine-tune, and Distill"
                ) {
                    VStack(spacing: 10) {
                        ForEach(snap.optimizers) { opt in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(opt.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                                    StatusPill(text: opt.operationType.uppercased(), color: Theme.vizPurple)
                                    StatusPill(text: opt.license, color: Theme.vizBlue)
                                    Spacer()
                                    StatusPill(text: opt.supportedOnThisDevice ? "Supported" : "External GPU",
                                               color: opt.supportedOnThisDevice ? Theme.success : Theme.warning)
                                }
                                Text("Methods: \(opt.methods.joined(separator: ", "))")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Quality: \(opt.expectedQualityImpact) · Temp RAM: \(opt.tempMemoryRequirement) · Disk: \(opt.storageOverhead)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(11)
                            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                SectionCard(
                    title: "Sparse MoE Architecture Inspector",
                    subtitle: "Total vs. active parameters, expert routing, and 24 GB Apple Silicon memory placement"
                ) {
                    VStack(spacing: 10) {
                        ForEach(snap.moeModels) { moe in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(moe.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                                    StatusPill(text: "\(String(format: "%.1f", moe.totalParamsB))B / \(String(format: "%.1f", moe.activeParamsB))B active (\(String(format: "%.1f", moe.activeRatioPct))%)", color: Theme.vizAmber)
                                    Spacer()
                                    StatusPill(text: moe.quantization, color: Theme.vizCyan)
                                }
                                Text("Experts: \(moe.numExperts) total · \(moe.activeExpertsPerToken) active/token · \(moe.sharedExperts) shared · \(moe.routingArchitecture)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("24 GB Mac Placement: \(moe.memoryPlacement24GB)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(11)
                            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        } else if labVM.isLoading {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Inspecting local backends, compression capabilities, and MoE architectures…")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 36)
            .frame(maxWidth: .infinity)
        } else {
            SectionCard(title: "Backends & MoE Inspector") {
                HStack {
                    Text("Load hardware and backend diagnostics to inspect runtimes, compression tools, and MoE layouts.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Load Snapshot") { Task { await labVM.load() } }
                        .buttonStyle(GoldButtonStyle())
                }
            }
        }
    }

    // MARK: - Tab 4: Diagnostics & HF

    private var diagnosticsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            hardwareAndEngineInspectorCard
            if let snap = labVM.snapshot, !snap.trending.isEmpty {
                SectionCard(
                    title: "Open-Source Repository Radar",
                    subtitle: "Curated inference & optimization repos with license and security review gates (auto-install strictly disabled)"
                ) {
                    VStack(spacing: 10) {
                        ForEach(snap.trending) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(item.repo)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Theme.textPrimary)
                                    StatusPill(text: item.license, color: Theme.vizBlue)
                                    StatusPill(text: "★ \(item.approxStars)", color: Theme.vizAmber)
                                    Spacer()
                                    StatusPill(text: item.securityStatus, color: Theme.success)
                                    StatusPill(text: "Auto-Install: OFF", color: Theme.textSecondary)
                                }
                                Text("\(item.category) · Platforms: \(item.platforms) · Status: \(item.reviewStatus)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                                Text(item.notes)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textPrimary)
                            }
                            .padding(11)
                            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    private var hardwareAndEngineInspectorCard: some View {
        SectionCard(
            title: "Native Engine Diagnostics & Model Discovery",
            subtitle: "Direct output from AI Studio's built-in studio_engine.py"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button("Hardware & RAM") { runEngineCommand(["hardware"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("Engine Status") { runEngineCommand(["status"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("Recommend Models") { runEngineCommand(["recommend"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("Local Models") { runEngineCommand(["models_list"]) }
                        .buttonStyle(QuietButtonStyle())
                    if cliRunning {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    TextField("Search Hugging Face GGUF / MLX models (e.g. qwen3, gemma-4)…", text: $hfQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13))
                        .onSubmit {
                            let q = hfQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !q.isEmpty { runEngineCommand(["search", q]) }
                        }
                    Button("Search HF") {
                        let q = hfQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !q.isEmpty { runEngineCommand(["search", q]) }
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(hfQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cliRunning)
                }

                ScrollView {
                    Text(cliOutput.isEmpty ? "Click a button above to inspect AI Studio Native Engine state." : cliOutput)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(minHeight: 160, maxHeight: 280)
                .background(Theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))
            }
        }
    }

    // MARK: - Helpers & Actions

    private func copyHarnessConfig(_ harness: String) {
        Task {
            let res = await ServiceManager.shared.runEngineCLI(["harness_config", harness])
            let text = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            await MainActor.run {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copiedEndpoint = "harness:\(harness)"
                cliOutput = text
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    if copiedEndpoint == "harness:\(harness)" { copiedEndpoint = nil }
                }
            }
        }
    }

    private func endpointRow(label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
            Spacer()
            Button(copiedEndpoint == value ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copiedEndpoint = value
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if copiedEndpoint == value { copiedEndpoint = nil }
                }
            }
            .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    private func runEngineCommand(_ args: [String]) {
        cliRunning = true
        Task {
            let res = await ServiceManager.shared.runEngineCLI(args)
            await MainActor.run {
                cliRunning = false
                cliOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    private func fetchEstimate(for model: String) {
        Task {
            let res = await ServiceManager.shared.runEngineCLI(["estimate", model])
            guard res.code == 0, let data = res.output.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(ModelEstimatePayload.self, from: data) else { return }
            await MainActor.run {
                modelEstimate = decoded
            }
        }
    }

    private func runAutoTune(for model: String) {
        autoTuning = true
        Task {
            let res = await ServiceManager.shared.runEngineCLI(["auto_tune", model])
            await MainActor.run {
                autoTuning = false
                guard res.code == 0, let data = res.output.data(using: .utf8),
                      let decoded = try? JSONDecoder().decode(AutoTunePayload.self, from: data) else {
                    let detail = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    labVM.errorMessage = detail.isEmpty ? "Auto-Tune failed (exit \(res.code))." : "Auto-Tune failed: \(detail)"
                    return
                }
                labVM.errorMessage = nil
                autoTuneResult = decoded
                state.resetAdvancedOptimizationOverrides()
                state.applyOptimizationPreset(decoded.recommended_profile)
                labVM.statusBanner = "Auto-Tune selected \(decoded.recommended_label) (\(decoded.context / 1024)K ctx, \(decoded.kv_quant.uppercased()) KV)."
            }
        }
    }

    private func fetchLastLoadReceipt() {
        Task {
            let res = await ServiceManager.shared.runEngineCLI(["last_load"])
            guard res.code == 0, let data = res.output.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(LastLoadReceipt.self, from: data),
                  decoded.model != nil else { return }
            await MainActor.run {
                lastLoadReceipt = decoded
            }
        }
    }

    private func runAPITest() {
        apiTesting = true
        Task {
            if !state.gatewayOn {
                _ = await ServiceManager.shared.startGateway()
                await state.refresh(full: true)
            }
            let target = state.loadedModels.first?.id ?? selectedModelToLoad
            let args = target.isEmpty ? ["api_test"] : ["api_test", target]
            let res = await ServiceManager.shared.runEngineCLI(args)
            await MainActor.run {
                apiTesting = false
                apiTestOutput = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    private func runBenchmark(for model: String) {
        benchmarking = true
        Task {
            if !state.gatewayOn {
                _ = await ServiceManager.shared.startGateway()
            }
            let res = await ServiceManager.shared.benchmarkOptimizedModel(model)
            await MainActor.run {
                benchmarking = false
                benchmarkResult = res
            }
        }
    }
}

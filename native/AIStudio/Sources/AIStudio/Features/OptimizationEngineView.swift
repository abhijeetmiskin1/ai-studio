import AppKit
import SwiftUI

/// Built-in AI Studio Native Optimization Engine 2.0 view.
/// 100% native Low-RAM + 2x Adaptive Context engine with live RAM/context estimation,
/// Gateway API verification, live TTFT/tok/s benchmarking, and HF search.
struct OptimizationEngineView: View {
    @EnvironmentObject private var state: AppState

    struct ProfileEstimate: Decodable {
        let context: Int
        let estimate_mb: Int
        let savings_mb: Int
        let kv_quant: String
    }

    struct ModelEstimatePayload: Decodable {
        let model: String
        let eco: ProfileEstimate
        let balanced: ProfileEstimate
        let performance: ProfileEstimate
    }

    @State private var selectedModelToLoad: String = ""
    @State private var modelEstimate: ModelEstimatePayload?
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
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                liveSystemMetricsStrip
                presetCardsRow
                activeModelsAndLoaderCard
                benchmarkAndAPIVerifyCard
                hardwareAndEngineInspectorCard
                apiEndpointsCard
            }
            .padding(24)
            .frame(maxWidth: 1120, alignment: .leading)
        }
        .background(Theme.background)
        .onAppear {
            if selectedModelToLoad.isEmpty {
                selectedModelToLoad = state.loadedModels.first?.id ?? state.models.first?.id ?? ""
            }
            if !selectedModelToLoad.isEmpty {
                fetchEstimate(for: selectedModelToLoad)
            }
            if cliOutput.isEmpty {
                runEngineCommand(["hardware"])
            }
        }
        .onChange(of: selectedModelToLoad) { _, newValue in
            if !newValue.isEmpty {
                fetchEstimate(for: newValue)
            } else {
                modelEstimate = nil
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Model Optimization Engine")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    StatusPill(text: "BUILT-IN · READY", color: Theme.success)
                    StatusPill(text: state.optimizationModeTitle, color: Theme.vizAmber)
                }
                Text("100% native AI Studio optimization engine — Low-RAM KV quantization, 2× adaptive context lengths, Flash Attention, and automatic idle eviction synced across Chat, CLI, and API.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Toggle("Native Engine", isOn: Binding(
                get: { state.optimizationEnabled },
                set: { val in Task { await state.setOptimizationEnabled(val) } }
            ))
            .toggleStyle(.switch)
            .font(.system(size: 13, weight: .medium))

            Button {
                Task { await state.refresh(full: true) }
                runEngineCommand(["hardware"])
                if !selectedModelToLoad.isEmpty { fetchEstimate(for: selectedModelToLoad) }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(QuietButtonStyle())
        }
    }

    // MARK: - Live System Metrics Strip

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
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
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

    // MARK: - 1-Click Presets

    private var presetCardsRow: some View {
        SectionCard(
            title: "1-Click Optimization Profiles",
            subtitle: state.optimizationModeSubtitle
        ) {
            HStack(spacing: 12) {
                presetTile(
                    id: "eco",
                    title: "Eco · Min RAM & Battery",
                    icon: "leaf.fill",
                    tint: Theme.success,
                    selected: state.effectivePowerProfile == "eco",
                    bullets: [
                        "8K–16K adaptive context (2× vs 4K)",
                        "Q4_0 KV cache + 128 eval batch",
                        "Auto-unloads idle models in 3m"
                    ]
                )
                presetTile(
                    id: "balanced",
                    title: "Balanced · Low-RAM + 2× Context",
                    icon: "bolt.shield.fill",
                    tint: Theme.vizAmber,
                    selected: state.effectivePowerProfile == "balanced" && state.lowRamMode,
                    bullets: [
                        "16K–24K adaptive context (2×)",
                        "Q8_0 KV cache + Flash Attention",
                        "Auto-evicts idle models in 5m"
                    ]
                )
                presetTile(
                    id: "performance",
                    title: "Performance · Max 2× Context",
                    icon: "gauge.with.needle.fill",
                    tint: Theme.vizCyan,
                    selected: state.effectivePowerProfile == "performance" && !state.lowRamMode,
                    bullets: [
                        "32K–64K adaptive context (2×)",
                        "512 eval batch + full GPU offload",
                        "10m idle TTL for sustained speed"
                    ]
                )
            }
        }
    }

    private func presetTile(
        id: String,
        title: String,
        icon: String,
        tint: Color,
        selected: Bool,
        bullets: [String]
    ) -> some View {
        Button {
            state.applyOptimizationPreset(id)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(tint)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(bullets, id: \.self) { b in
                        Text("• \(b)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (selected ? tint.opacity(0.12) : Theme.background.opacity(0.6)),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? tint : Theme.separator, lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Active Models, Quick Load & Live RAM/2x Context Preview

    private var activeModelsAndLoaderCard: some View {
        SectionCard(
            title: "Active Optimized Models & Live RAM Estimator",
            subtitle: "Preview exact RAM usage and 2× context budgets before loading with Flash Attention"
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
                        }
                    } label: {
                        Label("Load Optimized", systemImage: "bolt.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(selectedModelToLoad.isEmpty || state.busyLabels.contains("load:\(selectedModelToLoad)"))

                    if !selectedModelToLoad.isEmpty {
                        Button("Inspect") {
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

                if let est = modelEstimate {
                    HStack(spacing: 10) {
                        estimatePill(title: "Eco (Min RAM)", est: est.eco, tint: Theme.success, active: state.effectivePowerProfile == "eco")
                        estimatePill(title: "Balanced 2×", est: est.balanced, tint: Theme.vizAmber, active: state.effectivePowerProfile == "balanced")
                        estimatePill(title: "Performance 2×", est: est.performance, tint: Theme.vizCyan, active: state.effectivePowerProfile == "performance")
                    }
                }

                Divider().opacity(0.4)

                if state.loadedModels.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "memorychip")
                            .foregroundStyle(Theme.textTertiary)
                        Text("No model currently resident in RAM. Select a model above and click Load Optimized, or send an API request to port \(gatewayPort) for automatic Low-RAM cold loading.")
                            .font(.system(size: 13))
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

    // MARK: - Live Benchmark & API Verification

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

    // MARK: - Hardware & Engine Inspector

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
                .frame(minHeight: 150, maxHeight: 260)
                .background(Theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))
            }
        }
    }

    // MARK: - Managed API Endpoints & Agent Harness Setup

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

    // MARK: - Actions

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

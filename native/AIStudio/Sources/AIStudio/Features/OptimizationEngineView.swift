import AppKit
import SwiftUI

/// Built-in AI Studio Native Optimization Engine 2.0 view.
/// Replaces all external third-party runtimes with AI Studio's own Low-RAM + 2x Adaptive Context engine.
struct OptimizationEngineView: View {
    @EnvironmentObject private var state: AppState

    @State private var selectedModelToLoad: String = ""
    @State private var cliOutput: String = ""
    @State private var cliRunning: Bool = false
    @State private var benchmarkResult: ServiceManager.OptimizedBenchmarkResult?
    @State private var benchmarking: Bool = false
    @State private var copiedEndpoint: String?

    private var gatewayPort: Int { StudioPortConfig.shared.gatewayPort }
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
                presetCardsRow
                activeModelsAndLoaderCard
                benchmarkCard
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
            if cliOutput.isEmpty {
                runEngineCommand(["status"])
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
                Text("100% native AI Studio optimization engine — Low-RAM KV quantization, 2× adaptive context lengths, Flash Attention, and automatic idle eviction with zero external dependencies.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Toggle("Native Engine", isOn: Binding(
                get: { state.optimizationEnabled },
                set: { val in Task { await state.setOptimizationEnabled(val) } }
            ))
            .toggleStyle(.switch)
            .font(.system(size: 12, weight: .medium))

            Button {
                Task { await state.refresh(full: true) }
                runEngineCommand(["status"])
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(QuietButtonStyle())
        }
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
                            .font(.system(size: 11))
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

    // MARK: - Active Models & Quick Load

    private var activeModelsAndLoaderCard: some View {
        SectionCard(
            title: "Active Optimized Models & Quick Load",
            subtitle: "Load any local model with automatic RAM budgeting, Flash Attention, and 2× adaptive context"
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

                Divider().opacity(0.4)

                if state.loadedModels.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "memorychip")
                            .foregroundStyle(Theme.textTertiary)
                        Text("No model currently resident in RAM. Select a model above and click Load Optimized, or send an API request to port \(gatewayPort) for automatic Low-RAM cold loading.")
                            .font(.system(size: 11.5))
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
                                    .font(.system(size: 10.5))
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

    // MARK: - Live Benchmark

    private var benchmarkCard: some View {
        SectionCard(
            title: "Live Gateway & Native Engine Benchmark",
            subtitle: "Measures real TTFT and decode tokens/sec through AI Studio's Managed Gateway (:\(gatewayPort))"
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
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.failure)
                    } else {
                        HStack(spacing: 18) {
                            metricBadge("Model", res.model)
                            metricBadge("TTFT", "\(res.ttftMs) ms")
                            metricBadge("Decode Speed", String(format: "%.1f tok/s", res.tokensPerSecond))
                            metricBadge("Tokens", "\(res.completionTokens)")
                            metricBadge("Total", "\(res.totalMs) ms")
                        }
                    }
                }
            }
        }
    }

    private func metricBadge(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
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
            title: "Native Engine Diagnostics & Recommendations",
            subtitle: "Direct output from AI Studio's built-in studio_engine.py"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button("Status") { runEngineCommand(["status"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("Hardware & RAM") { runEngineCommand(["hardware"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("Recommend Models") { runEngineCommand(["recommend"]) }
                        .buttonStyle(QuietButtonStyle())
                    Button("List Local Models") { runEngineCommand(["models_list"]) }
                        .buttonStyle(QuietButtonStyle())
                    if cliRunning {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                }

                ScrollView {
                    Text(cliOutput.isEmpty ? "Click a button above to inspect AI Studio Native Engine state." : cliOutput)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(minHeight: 140, maxHeight: 260)
                .background(Theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))
            }
        }
    }

    // MARK: - Managed API Endpoints

    private var apiEndpointsCard: some View {
        SectionCard(
            title: "Optimized Local API Endpoints",
            subtitle: "All API clients automatically get Low-RAM cold loading and 2× adaptive context via the Managed Gateway"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                endpointRow(label: "OpenAI-Compatible", value: openAIEndpoint)
                endpointRow(label: "Anthropic-Compatible", value: anthropicEndpoint)
            }
        }
    }

    private func endpointRow(label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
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

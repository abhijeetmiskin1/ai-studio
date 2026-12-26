import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HeroNeuralWaveBanner()

                if case .offline(let message) = state.connection {
                    ErrorBanner(message: message) {
                        Task { await state.start() }
                    }
                }

                radialGauges

                nativeEngineControlStrip

                if let memory = state.status?.memory, let rec = memory.recommendation, !rec.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                        Text(formatRecommendation(rec))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(
                            colors: [Theme.accentSoft.opacity(0.65), Theme.vizPurple.opacity(0.10)],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.28), lineWidth: 0.75)
                    )
                }

                SectionCard(title: "Quick launch studios", subtitle: "Jump directly to any workspace — every run uses the local scheduler & leases") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 10)], spacing: 10) {
                        QuickStudioTile(title: "Chat", symbol: "bubble.left.and.bubble.right.fill", colors: [Theme.accent, Theme.vizAmber]) { state.workspace = .chat }
                        QuickStudioTile(title: "Live Models", symbol: "bolt.horizontal.circle", colors: [Theme.vizCyan, Theme.vizBlue]) { state.workspace = .liveModels }
                        QuickStudioTile(title: "Optimization", symbol: "bolt.shield.fill", colors: [Theme.vizAmber, Theme.success]) { state.workspace = .optimizationEngine }
                        QuickStudioTile(title: "Library", symbol: "books.vertical.fill", colors: [Theme.accent, Theme.vizAmber]) { state.workspace = .library }
                        QuickStudioTile(title: "Images", symbol: "photo.artframe", colors: [Theme.vizBlue, Theme.vizCyan]) { state.workspace = .images }
                        QuickStudioTile(title: "Video", symbol: "film", colors: [Theme.vizCyan, Theme.vizPurple]) { state.workspace = .video }
                        QuickStudioTile(title: "Voice", symbol: "waveform", colors: [Theme.vizGreen, Theme.vizCyan]) { state.workspace = .voice }
                        QuickStudioTile(title: "Training", symbol: "cpu", colors: [Theme.vizPurple, Theme.vizBlue]) { state.workspace = .training }
                        QuickStudioTile(title: "API Server", symbol: "network", colors: [Theme.vizCyan, Theme.vizGreen]) { state.workspace = .apiServer }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    SectionCard(title: "Loaded models", subtitle: "Resident & Optimized models active on this Mac") {
                        if state.loadedModels.isEmpty {
                            HStack(spacing: 10) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 18, weight: .light))
                                    .foregroundStyle(Theme.textTertiary)
                                Text("No models loaded. Load one from Live Models, Model Library, or Model Optimization.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(.vertical, 4)
                        } else {
                            ForEach(state.loadedModels) { model in
                                HStack(spacing: 8) {
                                    Circle().fill(Theme.success).frame(width: 7, height: 7)
                                    Text(model.id)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    if let q = model.quantization, !q.isEmpty {
                                        StatusPill(text: q, color: Theme.vizBlue)
                                    }
                                    if let ctx = model.maxContext, ctx > 0 {
                                        Text(formatContext(ctx))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Button("Chat") { state.openInChat(model.id) }
                                        .buttonStyle(.borderless)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Button("Unload") { Task { await state.unload(model.id) } }
                                        .buttonStyle(.borderless)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        Divider()
                        HStack(spacing: 8) {
                            Button("Open Models") { state.workspace = .models }
                                .buttonStyle(GoldButtonStyle())
                            Button("Model Optimization") { state.workspace = .optimizationEngine }
                                .buttonStyle(QuietButtonStyle())
                            if !state.loadedModels.isEmpty {
                                Button("Unload Studio Models") { Task { await state.unloadAll() } }
                                    .buttonStyle(QuietButtonStyle())
                            }
                        }
                    }

                    SectionCard(title: "Recent jobs", subtitle: "Dual-lane scheduler activity") {
                        if state.jobs.isEmpty {
                            Text("No jobs yet.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                        } else {
                            ForEach(state.jobs.prefix(5)) { job in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Theme.stateColor(job.state))
                                        .frame(width: 7, height: 7)
                                    Text(job.capability ?? "job")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(job.model ?? "")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                    StatusPill(
                                        text: (job.state ?? "").capitalized,
                                        color: Theme.stateColor(job.state)
                                    )
                                }
                            }
                            Divider()
                            Button("Open Jobs") { state.workspace = .jobs }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                }

                ArchitectureDiagramView()

                secondaryMetrics
            }
            .padding(22)
        }
        .background(Color.clear)
    }

    private var nativeEngineControlStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.vizAmber)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Native Engine 2.0")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(state.optimizationModeTitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Divider().frame(height: 22)

            HStack(spacing: 6) {
                inlineProfileButton(id: "eco", label: "Eco", tint: Theme.success, active: state.effectivePowerProfile == "eco")
                inlineProfileButton(id: "balanced", label: "Balanced 2×", tint: Theme.vizAmber, active: state.effectivePowerProfile == "balanced" && state.lowRamMode)
                inlineProfileButton(id: "performance", label: "Perf 2×", tint: Theme.vizCyan, active: state.effectivePowerProfile == "performance" && !state.lowRamMode)
            }

            Spacer()

            StatusPill(
                text: state.gatewayOn ? "Gateway :\(String(StudioPortConfig.shared.gatewayPort)) ON" : "Gateway Standby",
                color: state.gatewayOn ? Theme.success : Theme.warning
            )

            Button(state.gatewayOn ? "Stop API" : "Start API") {
                Task {
                    if state.gatewayOn {
                        await ServiceManager.shared.stopGateway()
                    } else {
                        _ = await ServiceManager.shared.startGateway()
                    }
                    await state.refresh(full: true)
                }
            }
            .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.8)
        )
    }

    private func inlineProfileButton(id: String, label: String, tint: Color, active: Bool) -> some View {
        Button(label) {
            state.applyOptimizationPreset(id)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? tint : Theme.textSecondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(active ? tint.opacity(0.14) : Theme.background.opacity(0.6), in: Capsule())
        .overlay(Capsule().strokeBorder(active ? tint.opacity(0.6) : Theme.separator, lineWidth: active ? 1 : 0.7))
    }

    private var radialGauges: some View {
        let m = state.status?.memory
        let s = state.status
        let freePct = Double(m?.freePct ?? 0) / 100.0
        let swapUsed = Double(m?.swapUsedMb ?? 0)
        let swapTotal = max(Double(m?.swapUsedMb ?? 0) + 1024, 6144.0)
        let swapRatio = min(1.0, swapUsed / swapTotal)
        let compPct = Double(m?.compressorPct ?? 0) / 100.0
        let diskFree = s?.disk?.freeGb ?? 0
        let diskTotal = max(s?.disk?.totalGb ?? 1, 1)
        let diskFreeRatio = min(1.0, diskFree / diskTotal)

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            RadialGaugeCard(
                title: "Memory Headroom",
                valueText: "\(m?.freePct ?? 0)%",
                subtitle: "Admission \(formatMB(m?.admissionMb ?? 0))",
                progress: freePct,
                colors: (m?.freePct ?? 100) < 15 ? [Theme.failure, Theme.warning] : [Theme.vizCyan, Theme.success],
                symbol: "memorychip"
            )
            RadialGaugeCard(
                title: "Swap Pressure",
                valueText: formatMB(m?.swapUsedMb ?? 0),
                subtitle: "Growth \(formatMB(m?.swapGrowthMb ?? 0))",
                progress: swapRatio,
                colors: (m?.swapGrowthMb ?? 0) > 256 ? [Theme.warning, Theme.failure] : [Theme.vizPurple, Theme.vizBlue],
                symbol: "arrow.triangle.swap"
            )
            RadialGaugeCard(
                title: "Compressor",
                valueText: "\(m?.compressorPct ?? 0)%",
                subtitle: "Physical RAM share",
                progress: compPct,
                colors: [Theme.vizAmber, Theme.accent],
                symbol: "archivebox.fill"
            )
            RadialGaugeCard(
                title: "Disk Free",
                valueText: String(format: "%.1f GB", diskFree),
                subtitle: String(format: "of %.0f GB total", diskTotal),
                progress: diskFreeRatio,
                colors: [Theme.vizGreen, Theme.vizCyan],
                symbol: "internaldrive.fill"
            )
        }
    }

    private var secondaryMetrics: some View {
        let s = state.status
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            Metric(label: "Operating Mode", value: (s?.mode ?? "—").capitalized,
                   detail: "backend admission policy", tint: Theme.accent)
            Metric(label: "Installed Models", value: "\(state.models.count)",
                   detail: state.loadedModels.isEmpty ? "idle" : (state.optimizationEnabled ? "native optimized" : "resident"),
                   tint: Theme.vizBlue)
            Metric(label: "Active Jobs", value: "\(state.activeJobs.count)",
                   detail: "\(s?.jobsWaiting ?? 0) waiting · \(s?.jobCounts?["QUEUED"] ?? 0) queued", tint: Theme.vizPurple)
            Metric(label: "Model Leases", value: "\(s?.leasesActive ?? 0)",
                   detail: "protect in-flight workloads", tint: Theme.vizCyan)
        }
    }

    private func formatMB(_ mb: Int) -> String {
        if mb >= 1024 { return String(format: "%.1f GB", Double(mb) / 1024.0) }
        return "\(mb) MB"
    }

    private func formatContext(_ ctx: Int) -> String {
        if ctx >= 1024 { return "\(ctx / 1024)K ctx" }
        return "\(ctx) ctx"
    }

    private func formatRecommendation(_ text: String) -> String {
        text
            .replacingOccurrences(of: "BALANCED", with: "Balanced")
            .replacingOccurrences(of: "ECO", with: "Eco")
            .replacingOccurrences(of: "POWER", with: "Power")
            .replacingOccurrences(of: "CREATIVE", with: "Creative")
    }
}

private struct QuickStudioTile: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        let tint = colors.first ?? Theme.accent
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(hovering ? 0.24 : 0.15))
                        .frame(width: 34, height: 34)

                    Image(systemName: symbol)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(tint)
                }

                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(hovering ? tint.opacity(0.08) : Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(hovering ? tint.opacity(0.45) : Theme.separator, lineWidth: hovering ? 1.0 : 0.8)
            )
            .scaleEffect(hovering ? 1.015 : 1.0)
            .animation(.easeOut(duration: 0.14), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

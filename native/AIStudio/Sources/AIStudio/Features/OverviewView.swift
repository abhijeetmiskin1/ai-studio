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

                if let memory = state.status?.memory, let rec = memory.recommendation, !rec.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                        Text(rec)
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

                ArchitectureDiagramView()

                HStack(alignment: .top, spacing: 14) {
                    SectionCard(title: "Loaded models", subtitle: "Resident in the local runtime") {
                        if state.loadedModels.isEmpty {
                            HStack(spacing: 10) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 18, weight: .light))
                                    .foregroundStyle(Theme.textTertiary)
                                Text("No models loaded. Load one from Live Models or Models to begin.")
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
                                    Spacer()
                                    if let q = model.quantization, !q.isEmpty {
                                        StatusPill(text: q, color: Theme.vizBlue)
                                    }
                                    if let ctx = model.maxContext {
                                        Text("ctx \(ctx)")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        Divider()
                        HStack(spacing: 8) {
                            Button("Open Models") { state.workspace = .models }
                                .buttonStyle(GoldButtonStyle())
                            Button("Unload Studio Models") { Task { await state.unloadAll() } }
                                .buttonStyle(QuietButtonStyle())
                                .disabled(state.loadedModels.isEmpty)
                        }
                    }

                    SectionCard(title: "Recent jobs", subtitle: "Dual-lane scheduler activity") {
                        if state.jobs.isEmpty {
                            Text("No jobs yet.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                        } else {
                            ForEach(state.jobs.prefix(6)) { job in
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

                SectionCard(title: "Quick launch studios", subtitle: "Every action runs through the scheduler with memory admission & leases") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 10) {
                        QuickStudioTile(title: "Chat", symbol: "bubble.left.and.sparkles.fill", colors: [Theme.accent, Theme.vizAmber]) { state.workspace = .chat }
                        QuickStudioTile(title: "Images", symbol: "photo.artframe", colors: [Theme.vizBlue, Theme.vizCyan]) { state.workspace = .images }
                        QuickStudioTile(title: "Voice", symbol: "waveform", colors: [Theme.vizCyan, Theme.vizGreen]) { state.workspace = .voice }
                        QuickStudioTile(title: "Transcribe", symbol: "text.bubble.fill", colors: [Theme.vizGreen, Theme.vizBlue]) { state.workspace = .transcription }
                        QuickStudioTile(title: "Music", symbol: "music.note", colors: [Theme.vizRose, Theme.vizPurple]) { state.workspace = .music }
                        QuickStudioTile(title: "Developer", symbol: "chevron.left.forwardslash.chevron.right", colors: [Theme.vizPurple, Theme.vizBlue]) { state.workspace = .developer }
                        QuickStudioTile(title: "Training", symbol: "slider.horizontal.3", colors: [Theme.vizAmber, Theme.vizRose]) { state.workspace = .training }
                    }
                }

                secondaryMetrics
            }
            .padding(22)
        }
        .background(Color.clear)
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
                subtitle: "Admission \(m?.admissionMb ?? 0) MB",
                progress: freePct,
                colors: (m?.freePct ?? 100) < 15 ? [Theme.failure, Theme.warning] : [Theme.vizCyan, Theme.success],
                symbol: "memorychip"
            )
            RadialGaugeCard(
                title: "Swap Pressure",
                valueText: "\(m?.swapUsedMb ?? 0) MB",
                subtitle: "Growth \(m?.swapGrowthMb ?? 0) MB",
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
                   detail: "\(state.loadedModels.count) resident now", tint: Theme.vizBlue)
            Metric(label: "Active Jobs", value: "\(state.activeJobs.count)",
                   detail: "\(s?.jobsWaiting ?? 0) waiting · \(s?.jobCounts?["QUEUED"] ?? 0) queued", tint: Theme.vizPurple)
            Metric(label: "Model Leases", value: "\(s?.leasesActive ?? 0)",
                   detail: "protect in-flight workloads", tint: Theme.vizCyan)
        }
    }
}

private struct QuickStudioTile: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .frame(width: 36, height: 36)
                        .shadow(color: (colors.first ?? Theme.accent).opacity(hovering ? 0.5 : 0.25), radius: hovering ? 10 : 5, y: 3)

                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                (hovering ? Theme.surfaceRaised : Theme.surface),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(hovering ? (colors.first ?? Theme.accent).opacity(0.45) : Theme.separator, lineWidth: hovering ? 1.1 : 0.75)
            )
            .scaleEffect(hovering ? 1.03 : 1.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

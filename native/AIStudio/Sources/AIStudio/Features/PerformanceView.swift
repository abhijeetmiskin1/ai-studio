import Charts
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject private var state: AppState

    private struct Point: Identifiable {
        var id: Date { date }
        let date: Date
        let free: Int
        let swap: Int
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        return f
    }()
    private static let isoFracFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private var points: [Point] {
        return state.memoryHistory.compactMap { sample in
            guard let raw = sample.at,
                  let date = Self.isoFormatter.date(from: raw) ?? Self.isoFracFormatter.date(from: raw) else {
                return nil
            }
            let clampedFree = min(100, max(0, sample.freePct ?? 0))
            let clampedSwap = max(0, sample.swapUsedMb ?? 0)
            return Point(date: date, free: clampedFree, swap: clampedSwap)
        }
        .sorted { $0.date < $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Performance & Telemetry",
                    subtitle: "Live memory pressure probe, swap telemetry & local runtime headroom",
                    symbol: "speedometer",
                    colors: [pressureColor, Theme.vizCyan],
                    badge: pressureLabel
                )
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    Metric(label: "Free", value: "\(state.status?.memory?.freePct ?? 0)%",
                           detail: "macOS free percentage", tint: pressureColor)
                    Metric(label: "Admission", value: formatMB(state.status?.memory?.admissionMb),
                           detail: "Scheduler memory budget")
                    Metric(label: "Swap", value: formatMB(state.status?.memory?.swapUsedMb),
                           detail: "Growth \(formatMB(state.status?.memory?.swapGrowthMb))")
                    Metric(label: "Compressor", value: "\(state.status?.memory?.compressorPct ?? 0)%",
                           detail: "Compressed share of RAM")
                }
                SectionCard(title: "Memory free %", subtitle: "Bounded history, newest last") {
                    if points.count < 2 {
                        Text("Collecting samples…").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary).frame(height: 140)
                    } else {
                        Chart(points) { point in
                            LineMark(x: .value("time", point.date), y: .value("free", point.free))
                                .foregroundStyle(Theme.gold)
                            AreaMark(x: .value("time", point.date), y: .value("free", point.free))
                                .foregroundStyle(Theme.gold.opacity(0.10))
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 160)
                        .clipped()
                    }
                }
                SectionCard(title: "Swap used (MB)", subtitle: "Growth indicates pressure") {
                    if points.count < 2 {
                        Text("Collecting samples…").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary).frame(height: 120)
                    } else {
                        Chart(points) { point in
                            LineMark(x: .value("time", point.date), y: .value("swap", point.swap))
                                .foregroundStyle(Theme.failure)
                        }
                        .frame(height: 140)
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    SectionCard(title: "Inference") {
                        field("Loaded models", "\(state.loadedModels.count)")
                        field("Optimization engine", state.optimizationEnabled ? "Built-in Active (\(state.optimizationModeTitle))" : "Standard")
                        field("Active inference", "\(state.activeJobs.count)")
                        field("Waiting", "\(state.status?.jobsWaiting ?? 0)")
                        field("Leases", "\(state.leases.count)")
                        if let usage = state.usage.first {
                            field("Last measured", "\(usage.model) · \(usage.peakMemoryMb ?? 0) MB")
                        }
                    }
                    SectionCard(title: "Top processes") {
                        Text(state.status?.memory?.top ?? "Not available")
                            .font(.system(size: 12)).monospaced()
                            .foregroundStyle(Theme.textSecondary)
                        Text("GPU utilization is not exposed by the runtimes, so it is omitted.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                            .padding(.top, 4)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
        }
    }

    private var pressureLabel: String {
        switch state.status?.memory?.pressure?.lowercased() {
        case "red", "critical": return "High Pressure"
        case "yellow", "warning", "warn": return "Elevated"
        case "green", "normal": return "Healthy"
        default: return "Unknown"
        }
    }

    private var pressureColor: Color {
        switch state.status?.memory?.pressure?.lowercased() {
        case "red", "critical": return Theme.failure
        case "yellow", "warning", "warn": return Theme.warning
        default: return Theme.success
        }
    }

    private func formatMB(_ mb: Int?) -> String {
        guard let mb else { return "0 MB" }
        if mb >= 1024 { return String(format: "%.1f GB", Double(mb) / 1024.0) }
        return "\(mb) MB"
    }
}

struct RuntimesView: View {
    @EnvironmentObject private var state: AppState
    @State private var working: String?
    @State private var message: String?
    @State private var lmStudioUp = false
    @State private var computeUp = false

    private struct Service: Identifiable {
        let id: String
        let name: String
        let detail: String
        let running: Bool
        let owned: Bool
        let port: String
    }

    private var services: [Service] {
        let up = state.connection.isReady
        let services = state.status?.services
        return [
            Service(id: "api", name: "AI Studio API", detail: "Management API & dashboard", running: up, owned: true, port: "\(StudioPortConfig.shared.apiPort)"),
            Service(id: "worker", name: "Dual-Lane Worker", detail: "Control & main queue lanes", running: state.status?.worker ?? false, owned: true, port: "—"),
            Service(id: "lmstudio", name: "LM Studio", detail: "llama.cpp & MLX engines", running: lmStudioUp, owned: false, port: "1234"),
            Service(id: "calc", name: "Calculator", detail: "Deterministic math engine", running: services?.calc ?? false, owned: true, port: "\(StudioPortConfig.shared.calcPort)"),
            Service(id: "compute", name: "Compute Fabric", detail: "Provider, node & quota service", running: computeUp, owned: true, port: "\(StudioPortConfig.shared.computePort)"),
            Service(id: "gateway", name: "Managed Gateway", detail: "Opt-in streaming proxy", running: (services?.gateway ?? false) || state.gatewayOn, owned: true, port: "\(StudioPortConfig.shared.gatewayPort)"),
            Service(id: "engine", name: "Model Optimization", detail: "Built-in AI Studio Native Engine (Low-RAM + 2x Context)", running: state.optimizationEnabled, owned: true, port: "built-in"),
            Service(id: "music", name: "ACE-Step", detail: "On-demand music runtime", running: services?.music ?? false, owned: true, port: "\(StudioPortConfig.shared.musicPort)"),
            Service(id: "mflux", name: "MFlux", detail: "On-demand image runtime", running: true, owned: false, port: "—"),
            Service(id: "mlxaudio", name: "MLX-Audio", detail: "On-demand speech runtime", running: true, owned: false, port: "—"),
            Service(id: "mcp", name: "MCP Server", detail: "Stdio, started by clients", running: false, owned: false, port: "—"),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Runtimes & Services",
                    subtitle: "Loopback service topology · MFlux & MLX-Audio launch on demand",
                    symbol: "server.rack",
                    colors: [Theme.vizGreen, Theme.vizBlue],
                    badge: "\(services.filter(\.running).count)/\(services.count) active"
                )

                SectionCard {
                    ForEach(services) { service in
                        HStack(spacing: 10) {
                            Circle().fill(service.running ? Theme.success : Theme.textSecondary)
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(service.name).font(.system(size: 13, weight: .medium))
                                Text(service.detail).font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Text(service.port).font(.system(size: 11.5)).monospacedDigit()
                                .foregroundStyle(Theme.textSecondary).frame(width: 54, alignment: .trailing)
                            Text(service.owned ? "Studio" : "External")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                .frame(width: 58, alignment: .trailing)
                            StatusPill(text: service.running ? "UP" : "DOWN",
                                       color: service.running ? Theme.success : Theme.textSecondary)
                            Group {
                                switch service.id {
                                case "calc":
                                    Button(service.running ? "Stop" : "Start") {
                                        Task {
                                            working = service.id
                                            if service.running { await ServiceManager.shared.stopCalc() }
                                            else { _ = await ServiceManager.shared.startCalc() }
                                            await state.refresh()
                                            working = nil
                                        }
                                    }
                                case "compute":
                                    Button(service.running ? "Stop" : "Start") {
                                        Task {
                                            working = service.id
                                            if service.running { await ServiceManager.shared.stopCompute() }
                                            else { _ = await ServiceManager.shared.startCompute() }
                                            await probeCompute()
                                            await state.refresh()
                                            working = nil
                                        }
                                    }
                                case "gateway":
                                    Button(service.running ? "Stop" : "Start") {
                                        Task {
                                            working = service.id
                                            if service.running { await ServiceManager.shared.stopGateway() }
                                            else { _ = await ServiceManager.shared.startGateway() }
                                            await state.refresh()
                                            working = nil
                                        }
                                    }
                                case "engine":
                                    Button(service.running ? "Disable" : "Enable") {
                                        Task {
                                            working = service.id
                                            await state.setOptimizationEnabled(!service.running)
                                            await state.refresh()
                                            working = nil
                                        }
                                    }
                                case "music":
                                    Button(service.running ? "Stop" : "Start") {
                                        Task {
                                            working = service.id
                                            if service.running { await ServiceManager.shared.stopMusic() }
                                            else { _ = await ServiceManager.shared.startMusic() }
                                            await state.refresh()
                                            working = nil
                                        }
                                    }
                                default:
                                    Color.clear.frame(width: 44, height: 1)
                                }
                            }
                            .buttonStyle(.borderless).font(.system(size: 12.5))
                            .disabled(working == service.id)
                            .frame(width: 44, alignment: .trailing)
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                    if let message {
                        Text(message).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        Button("Stop Studio Services") {
                            Task {
                                working = "all"
                                await ServiceManager.shared.stopStudioOwned()
                                message = "Studio services stopped. LM Studio was left running."
                                await probeCompute()
                                await state.refresh(full: true)
                                working = nil
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Button("Check Health") {
                            Task {
                                await state.refresh(full: true)
                                await probeLMStudio()
                                await probeCompute()
                                message = state.connection.isReady ? "Backend healthy." : "Backend unreachable."
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                }

                SectionCard(title: "Loaded models") {
                    if state.loadedModels.isEmpty {
                        Text("None loaded.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(state.loadedModels) { model in
                            HStack {
                                Text(model.id).font(.system(size: 13))
                                Spacer()
                                Text(model.quantization ?? "").font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .task {
            await probeLMStudio()
            await probeCompute()
        }
    }

    private func probeCompute() async {
        computeUp = await ServiceManager.shared.computeUp()
    }

    private func probeLMStudio() async {
        guard let url = URL(string: "http://127.0.0.1:1234/v1/models") else {
            lmStudioUp = false
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            lmStudioUp = (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
        } catch {
            lmStudioUp = false
        }
    }
}

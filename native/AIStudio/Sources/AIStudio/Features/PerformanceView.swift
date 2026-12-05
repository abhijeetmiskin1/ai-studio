import Charts
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject private var state: AppState

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let free: Int
        let swap: Int
    }

    private var points: [Point] {
        let formatter = ISO8601DateFormatter()
        return state.memoryHistory.compactMap { sample in
            let date = sample.at.flatMap { formatter.date(from: $0) } ?? Date()
            return Point(date: date, free: sample.freePct ?? 0, swap: sample.swapUsedMb ?? 0)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Performance & Telemetry",
                    subtitle: "Live memory pressure probe, swap telemetry & local runtime headroom",
                    symbol: "speedometer",
                    colors: [Theme.vizBlue, Theme.vizCyan],
                    badge: (state.status?.memory?.pressure ?? "unknown").uppercased()
                )
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    Metric(label: "Free", value: "\(state.status?.memory?.freePct ?? 0)%",
                           detail: "macOS free percentage", tint: pressureColor)
                    Metric(label: "Admission", value: "\(state.status?.memory?.admissionMb ?? 0) MB",
                           detail: "budget the scheduler may use")
                    Metric(label: "Swap", value: "\(state.status?.memory?.swapUsedMb ?? 0) MB",
                           detail: "growth \(state.status?.memory?.swapGrowthMb ?? 0) MB")
                    Metric(label: "Compressor", value: "\(state.status?.memory?.compressorPct ?? 0)%",
                           detail: "compressed share of RAM")
                }
                SectionCard(title: "Memory free %", subtitle: "Bounded history, newest last") {
                    if points.count < 2 {
                        Text("Collecting samples…").font(.system(size: 11))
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
                    }
                }
                SectionCard(title: "Swap used (MB)", subtitle: "Growth indicates pressure") {
                    if points.count < 2 {
                        Text("Collecting samples…").font(.system(size: 11))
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
                        field("Active inference", "\(state.activeJobs.count)")
                        field("Waiting", "\(state.status?.jobsWaiting ?? 0)")
                        field("Leases", "\(state.leases.count)")
                        if let usage = state.usage.first {
                            field("Last measured", "\(usage.model) · \(usage.peakMemoryMb ?? 0) MB")
                        }
                    }
                    SectionCard(title: "Top processes") {
                        Text(state.status?.memory?.top ?? "Not available")
                            .font(.system(size: 10.5)).monospaced()
                            .foregroundStyle(Theme.textSecondary)
                        Text("GPU utilisation is not exposed by the runtimes, so it is not shown.")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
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
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.system(size: 11, weight: .medium)).monospacedDigit()
        }
    }

    private var pressureColor: Color {
        switch state.status?.memory?.pressure {
        case "red": return Theme.failure
        case "yellow": return Theme.warning
        default: return Theme.success
        }
    }
}

struct RuntimesView: View {
    @EnvironmentObject private var state: AppState
    @State private var working: String?
    @State private var message: String?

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
            Service(id: "api", name: "AI Studio API", detail: "management API + dashboard", running: up, owned: true, port: "17802"),
            Service(id: "worker", name: "Dual-lane worker", detail: "control + main queue lanes", running: state.status?.worker ?? false, owned: true, port: "—"),
            Service(id: "lmstudio", name: "LM Studio", detail: "llama.cpp + MLX engines", running: up, owned: false, port: "1234"),
            Service(id: "calc", name: "Calculator", detail: "deterministic engine", running: services?.calc ?? false, owned: true, port: "17809"),
            Service(id: "compute", name: "Compute Fabric", detail: "provider/node/quota service", running: up, owned: true, port: "17810"),
            Service(id: "gateway", name: "Managed gateway", detail: "opt-in streaming proxy", running: services?.gateway ?? false, owned: true, port: "17817"),
            Service(id: "music", name: "ACE-Step", detail: "on-demand music runtime", running: services?.music ?? false, owned: true, port: "8001"),
            Service(id: "mflux", name: "MFlux", detail: "on-demand image processes", running: true, owned: false, port: "—"),
            Service(id: "mlxaudio", name: "MLX-Audio", detail: "on-demand speech processes", running: true, owned: false, port: "—"),
            Service(id: "mcp", name: "MCP server", detail: "stdio, started by clients", running: false, owned: false, port: "—"),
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
                                Text(service.name).font(.system(size: 12, weight: .medium))
                                Text(service.detail).font(.system(size: 10))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Text(service.port).font(.system(size: 10)).monospacedDigit()
                                .foregroundStyle(Theme.textSecondary).frame(width: 54, alignment: .trailing)
                            Text(service.owned ? "Studio" : "External")
                                .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                                .frame(width: 58, alignment: .trailing)
                            StatusPill(text: service.running ? "UP" : "DOWN",
                                       color: service.running ? Theme.success : Theme.textSecondary)
                            Group {
                                switch service.id {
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
                                    EmptyView()
                                }
                            }
                            .buttonStyle(.borderless).font(.system(size: 11))
                            .disabled(working == service.id)
                            .frame(width: 44, alignment: .trailing)
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                    if let message {
                        Text(message).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        Button("Stop Studio Services") {
                            Task {
                                working = "all"
                                await ServiceManager.shared.stopStudioOwned()
                                message = "Studio services stopped. LM Studio was left running."
                                await state.refresh(full: true)
                                working = nil
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Button("Check Health") {
                            Task {
                                await state.refresh(full: true)
                                message = state.connection.isReady ? "Backend healthy." : "Backend unreachable."
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                }

                SectionCard(title: "Loaded models") {
                    if state.loadedModels.isEmpty {
                        Text("None loaded.").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(state.loadedModels) { model in
                            HStack {
                                Text(model.id).font(.system(size: 11.5))
                                Spacer()
                                Text(model.quantization ?? "").font(.system(size: 10))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }
}

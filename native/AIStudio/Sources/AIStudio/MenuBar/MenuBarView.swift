import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var today: UsageSummary?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(connectionColor).frame(width: 7, height: 7)
                Text(state.connection.isReady ? "Backend connected" : "Backend offline")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Text((state.status?.mode ?? "—").capitalized)
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            }
            if let memory = state.status?.memory {
                Text("\(state.loadedModels.count + state.magnitudeModels.count) loaded · \(state.activeJobs.count) active · \(memory.freePct ?? 0)% free · \(memory.swapUsedMb ?? 0) MB swap")
                    .font(.system(size: 10)).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            if let today {
                Text("Today · \(today.requests ?? 0) requests · \(UsageFormat.tokens(today.totalTokens)) tokens · \(UsageFormat.tps(today.avgTps))")
                    .font(.system(size: 10)).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Today · reading ledger…")
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            }
            Divider()
            Button("Open AI Studio") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("New Chat") {
                state.workspace = .chat
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("Live Models") {
                state.workspace = .liveModels
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("Model Optimization") {
                state.workspace = .magnitude
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("Usage") {
                state.workspace = .usage
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("Model Library") {
                state.workspace = .models
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Divider()
            Button(state.gatewayOn ? "Stop Managed API" : "Start Managed API") {
                Task {
                    if state.gatewayOn { await ServiceManager.shared.stopGateway() }
                    else { _ = await ServiceManager.shared.startGateway() }
                    await state.refresh()
                }
            }
            Button(state.optimizationEnabled ? "Turn Off Model Optimization" : "Turn On Model Optimization") {
                Task { await state.setOptimizationEnabled(!state.optimizationEnabled) }
            }
            if !state.magnitudeModels.isEmpty {
                Menu("Optimized Models (\(state.magnitudeModels.count))") {
                    ForEach(state.magnitudeModels, id: \.self) { modelID in
                        Button("Chat · \(modelID)") {
                            state.openInChat(modelID)
                            NSApp.activate(ignoringOtherApps: true)
                            openWindow(id: "main")
                        }
                    }
                    Divider()
                    Button(state.magnitudeModels.count == 1 ? "Unload \(state.magnitudeModels[0])" : "Unload All Optimized Models") {
                        let target = state.magnitudeModels.count == 1 ? state.magnitudeModels[0] : nil
                        Task { await state.unloadOptimizedModel(target) }
                    }
                }
            }
            if state.loadedModels.isEmpty && state.magnitudeModels.isEmpty {
                Text("No resident models").font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            } else if !state.loadedModels.isEmpty {
                Menu("Unload Resident Model") {
                    ForEach(state.loadedModels) { model in
                        Button(model.id) { Task { await state.unload(model.id) } }
                    }
                    Divider()
                    Button("Unload All Studio Models") { Task { await state.unloadAll() } }
                }
            }
            if let job = state.activeJobs.first {
                Button("Cancel \(job.capability ?? "job") \(job.id)") {
                    Task {
                        if let full = state.jobs.first(where: { $0.id == job.id }) {
                            await state.cancel(full)
                        }
                    }
                }
            }
            Menu("Operating Mode") {
                ForEach(["eco", "balanced", "power", "creative"], id: \.self) { mode in
                    Button(mode.capitalized) { Task { await state.setMode(mode) } }
                }
            }
            Divider()
            Button("Open Outputs Folder") {
                NSWorkspace.shared.open(StudioPaths.outputsRoot)
            }
            Button("Stop Studio Services") {
                Task { await ServiceManager.shared.stopStudioOwned(); await state.refresh(full: true) }
            }
            Divider()
            Button("Quit AI Studio") { NSApp.terminate(nil) }
        }
        .padding(10)
        .frame(width: 320)
        .task { await loadToday() }
    }

    @MainActor private static let utcISO: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private func loadToday() async {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        today = try? await state.api.usageSummary([
            "from": Self.utcISO.string(from: start),
            "to": Self.utcISO.string(from: Date())
        ])
    }

    private var connectionColor: Color {
        state.connection.isReady ? Theme.success : Theme.failure
    }
}

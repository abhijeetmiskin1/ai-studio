import SwiftUI

/// Native Google Colab managed compute. The official CLI runs a private
/// script on a fresh VM and releases it; this is not a live worker or a
/// GPU telemetry stream. Only free CPU and T4 shapes are admitted.
struct ColabComputeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var authenticated = false
    @State private var accelerator = "cpu"
    @State private var timeout = 600
    @State private var confirmGPU = false
    @State private var gpuAuthorized = false
    @State private var history: [ColabJob] = []
    @State private var job: ColabJob?
    @State private var result: [String: JSONValue]?
    @State private var artifact = ""
    @State private var usage = ""
    @State private var sessions: [String] = []
    @State private var status = ""
    @State private var busy = false
    @State private var error: String?
    @State private var mcpRunning = false
    @State private var mcpState: ColabConnectionState = .disconnected
    @State private var mcpTools: [String] = []
    @State private var mcpStatus = ""
    @State private var mcpResult: [String: JSONValue]?

    private var colabStateColor: Color {
        switch mcpState {
        case .notebookSessionAvailable: return Theme.success
        case .browserPaired: return Theme.vizCyan
        case .processStarted, .protocolInitialized, .websocketListenerAvailable: return Theme.warning
        case .error: return Color.red
        case .disconnected: return Theme.textSecondary
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Google Colab").font(.system(size: 18, weight: .semibold))
                        Text("Managed free-tier compute. Fresh VM per run, automatic release.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button("Close") { dismiss() }.buttonStyle(QuietButtonStyle())
                }
                if let error { ErrorBanner(message: error) }
                SectionCard(title: "Browser Notebook (MCP)", subtitle: "Official googlecolab/colab-mcp v1.0.2 pinned bridge; pairing token stays inside the server") {
                    HStack(spacing: 8) {
                        StatusPill(text: mcpState.displayLabel, color: colabStateColor)
                        Text(mcpState.detailDescription)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        Button(mcpRunning ? "Bridge Running" : "Start Bridge") { Task { await startBridge() } }
                            .buttonStyle(GoldButtonStyle()).disabled(busy || mcpRunning)
                        Button("Pair Existing Notebook") { Task { await pairBrowser() } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy || !mcpRunning)
                        Button("Discover Tools") { Task { await discoverTools() } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy || !mcpRunning)
                        Button("Run CPU Check") { Task { await runBrowserCPU() } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy || mcpTools.isEmpty || !mcpState.isBrowserPairedOrReady)
                        if mcpRunning {
                            Button("Disconnect") { disconnectBridge() }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    if !mcpStatus.isEmpty { Text(mcpStatus).font(.system(size: 11.5)) }
                    if !mcpTools.isEmpty {
                        Text("Tools: " + mcpTools.joined(separator: ", "))
                            .font(.system(size: 11, design: .monospaced)).lineLimit(8)
                    }
                    if let mcpResult {
                        Text(Self.pretty(mcpResult)).font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                SectionCard(title: "Account", subtitle: "OAuth consent stays in your local Terminal; the code is never shown here") {
                    HStack(spacing: 8) {
                        Button("Connect in Terminal") { Task { await connect() } }
                            .buttonStyle(GoldButtonStyle()).disabled(busy)
                        Button("Check Credentials") { Task { await check() } }
                            .buttonStyle(QuietButtonStyle())
                        Button("Usage & Balance") { Task { await loadUsage() } }
                            .buttonStyle(QuietButtonStyle())
                        Button("List Sessions") { Task { await loadSessions() } }
                            .buttonStyle(QuietButtonStyle())
                        if authenticated {
                            StatusPill(text: "connected", color: Theme.success, symbol: "checkmark.circle")
                        }
                    }
                    if !usage.isEmpty {
                        Text(usage).font(.system(size: 11, design: .monospaced)).lineLimit(12)
                    }
                    if !sessions.isEmpty {
                        Text("Active sessions: " + sessions.joined(separator: ", "))
                            .font(.system(size: 11))
                    }
                }
                SectionCard(title: "Workload", subtitle: "One authorized free CPU run and one authorized free T4 run; no paid fallback") {
                    Picker("Accelerator", selection: $accelerator) {
                        Text("CPU").tag("cpu")
                        Text("NVIDIA T4").tag("T4")
                    }
                    Stepper("Timeout \(timeout) s", value: $timeout, in: 60...1800, step: 60)
                    HStack(spacing: 8) {
                        Button(busy ? "Working…" : "Test CPU") { Task { await run("cpu_smoke", "cpu") } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy)
                        Button("Test T4 GPU") { confirmGPU = true }
                            .buttonStyle(GoldButtonStyle()).disabled(busy)
                    }
                }
                if let job {
                    SectionCard(title: "Submitted", subtitle: job.jobID) {
                        Text(job.response).font(.system(size: 11.5, design: .monospaced))
                        Text("Session: \(job.session)").font(.system(size: 11.5, design: .monospaced))
                        HStack(spacing: 8) {
                            Button("Refresh Status") { Task { await poll() } }.buttonStyle(QuietButtonStyle())
                            Button("Release Session") { Task { await release() } }.buttonStyle(QuietButtonStyle())
                        }
                        if !status.isEmpty { Text(status).font(.system(size: 11.5)) }
                    }
                }
                if let result {
                    SectionCard(title: "Verified result", subtitle: artifact.isEmpty ? "Matched to the submitted job" : "SHA-256 \(artifact)") {
                        Text(Self.pretty(result)).font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                if !history.isEmpty {
                    SectionCard(title: "Job history", subtitle: "Persisted across application restarts") {
                        ForEach(history) { item in
                            HStack(spacing: 8) {
                                Text(item.jobID).font(.system(size: 12, design: .monospaced))
                                Spacer()
                                Text(item.lastStatus ?? "RUNNING").font(.system(size: 11))
                                Text(item.accelerator).font(.system(size: 11))
                                Text(item.session).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 680, minHeight: 620)
        .background(Theme.background)
        .task {
            history = await ColabClient.shared.history()
            authenticated = await ColabClient.shared.authenticated()
        }
        .confirmationDialog("Authorize one free T4 smoke run?", isPresented: $confirmGPU) {
            Button("Authorize and Run") { gpuAuthorized = true; Task { await run("gpu_smoke", "T4", true) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This consumes the single authorized free T4 allocation. No paid compute, premium accelerator or model download is used.") }
    }

    @MainActor private func connect() async {
        busy = true; defer { busy = false }
        do { _ = try await ColabClient.shared.openLoginTerminal() }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func check() async {
        busy = true; defer { busy = false }
        let auth = await ColabClient.shared.whoami()
        authenticated = auth.authenticated ?? false
        error = auth.error
    }
    @MainActor private func loadUsage() async {
        busy = true; defer { busy = false }
        do { usage = try await ColabClient.shared.usage() }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func loadSessions() async {
        busy = true; defer { busy = false }
        do { sessions = try await ColabClient.shared.sessions() }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func run(_ workload: String, _ accel: String, _ authorized: Bool = false) async {
        busy = true; defer { busy = false }
        do {
            let submitted = try await ColabClient.shared.submit(workload: workload, accelerator: accel,
                                                               timeout: timeout, authorizedGPU: authorized)
            job = submitted
            result = try await ColabClient.shared.result(submitted)
            artifact = (try? await ColabClient.shared.artifactHash(submitted)) ?? ""
            await ColabClient.shared.updateStatus(submitted.jobID, status: "COMPLETE")
            history = await ColabClient.shared.history()
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func poll() async {
        busy = true; defer { busy = false }
        do {
            status = try await ColabClient.shared.status(job!.session)
            await ColabClient.shared.updateStatus(job!.jobID, status: status)
            history = await ColabClient.shared.history()
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func release() async {
        busy = true; defer { busy = false }
        do { _ = try await ColabClient.shared.stop(job!.session); status = "released" }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func startBridge() async {
        busy = true; defer { busy = false }
        do {
            try ColabMCPClient.shared.start()
            mcpRunning = ColabMCPClient.shared.isRunning()
            mcpState = ColabMCPClient.shared.connectionState
            mcpStatus = "Local stdio bridge initialized (NOT browser-paired yet). Click Pair Existing Notebook next."
        } catch {
            mcpRunning = ColabMCPClient.shared.isRunning()
            mcpState = ColabMCPClient.shared.connectionState
            self.error = error.localizedDescription
        }
    }
    @MainActor private func pairBrowser() async {
        busy = true; defer { busy = false }
        do {
            let ok = try ColabMCPClient.shared.openBrowserConnection()
            mcpState = ColabMCPClient.shared.connectionState
            mcpStatus = ok ? "Browser paired. Discover tools or run a notebook check to verify session." : "Pairing not completed within 60s. Retry in the notebook."
        } catch {
            mcpState = ColabMCPClient.shared.connectionState
            self.error = error.localizedDescription
        }
    }
    @MainActor private func discoverTools() async {
        busy = true; defer { busy = false }
        do {
            mcpTools = try ColabMCPClient.shared.tools()
            mcpState = ColabMCPClient.shared.connectionState
            mcpStatus = mcpTools.isEmpty ? "No notebook tools yet — pair first." : "\(mcpTools.count) tools available."
        } catch {
            mcpState = ColabMCPClient.shared.connectionState
            self.error = error.localizedDescription
        }
    }
    @MainActor private func runBrowserCPU() async {
        busy = true; defer { busy = false }
        let challenge = UUID().uuidString
        let code = """
        import os, platform, json
        print(json.dumps({"challenge": "\(challenge)", "os": platform.system(), "cpu_count": os.cpu_count()}))
        """
        do {
            let tool = mcpTools.first { $0.lowercased().contains("run") && ($0.lowercased().contains("cell") || $0.lowercased().contains("code")) }
            guard let tool else {
                mcpStatus = "This bridge exposes no code-execution tool; use the notebook UI."
                return
            }
            var args: [String: JSONValue] = [:]
            args["code"] = JSONValue.string(code)
            let result = try ColabMCPClient.shared.callTool(tool, arguments: args)
            mcpState = ColabMCPClient.shared.connectionState
            if case .object(let obj) = result { mcpResult = obj }
            let text = Self.prettyJSON(result)
            mcpStatus = text.contains(challenge) ? "CPU check verified (challenge matched)." : "Executed, but challenge was not returned."
        } catch {
            mcpState = ColabMCPClient.shared.connectionState
            self.error = error.localizedDescription
        }
    }
    @MainActor private func disconnectBridge() {
        ColabMCPClient.shared.stop()
        mcpRunning = false; mcpState = .disconnected; mcpTools = []; mcpStatus = "Disconnected."; mcpResult = nil
    }
    private static func prettyJSON(_ value: JSONValue) -> String {
        if case .object(let obj) = value { return pretty(obj) }
        return "{}"
    }
    private static func pretty(_ obj: [String: JSONValue]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
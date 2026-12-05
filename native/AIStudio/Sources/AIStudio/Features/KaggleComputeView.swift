import SwiftUI

/// Native Kaggle managed-batch compute. Kaggle runs a private notebook and
/// returns result.json; this is not a live worker or GPU telemetry stream.
struct KaggleComputeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var authenticated = false
    @State private var accelerator = "NvidiaTeslaT4"
    @State private var timeout = 600
    @State private var kernel = ""
    @State private var confirmGPU = false
    @State private var gpuAuthorized = false
    @State private var history: [KaggleJob] = []
    @State private var job: KaggleJob?
    @State private var result: [String: JSONValue]?
    @State private var status = ""
    @State private var logs = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kaggle Compute").font(.system(size: 18, weight: .semibold))
                        Text("Managed batch compute. Private notebooks, automatic result retrieval.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button("Close") { dismiss() }.buttonStyle(QuietButtonStyle())
                }
                if let error { ErrorBanner(message: error) }
                SectionCard(title: "Account", subtitle: "Uses the official Kaggle CLI credential; never displayed") {
                    HStack(spacing: 8) {
                        Button("Connect Kaggle") { Task { await login() } }
                            .buttonStyle(GoldButtonStyle()).disabled(busy)
                        Button("Check Credentials") { Task { await check() } }
                            .buttonStyle(QuietButtonStyle())
                        if authenticated {
                            Button("Disconnect") { Task { await revoke() } }
                                .buttonStyle(QuietButtonStyle())
                            StatusPill(text: "authenticated", color: Theme.success, symbol: "checkmark.circle")
                        }
                    }
                }
                SectionCard(title: "Workload", subtitle: "GPU submission requires owner authorization and consumes quota") {
                    Picker("Accelerator", selection: $accelerator) {
                        Text("CPU").tag("none")
                        Text("NVIDIA T4 x2").tag("NvidiaTeslaT4")
                        Text("NVIDIA P100").tag("NvidiaTeslaP100")
                        Text("TPU v5e-8").tag("TpuV5E8")
                    }
                    Stepper("Timeout \(timeout) s", value: $timeout, in: 60...1800, step: 60)
                    HStack(spacing: 8) {
                        Button(busy ? "Working…" : "Test CPU") { Task { await run("cpu_smoke", "none") } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy)
                        Button("Test GPU") { confirmGPU = true }
                            .buttonStyle(GoldButtonStyle()).disabled(busy || accelerator == "none")
                    }
                }
                if let job {
                    SectionCard(title: "Submitted", subtitle: job.jobID) {
                        Text(job.response).font(.system(size: 10, design: .monospaced))
                        Text("Kernel: \(job.kernel)").font(.system(size: 10, design: .monospaced))
                        HStack(spacing: 8) {
                            Button("Refresh Status") { Task { await poll() } }.buttonStyle(QuietButtonStyle())
                            Button("Download Result") { Task { await fetch() } }.buttonStyle(QuietButtonStyle())
                            Button("Logs") { Task { await readLogs() } }.buttonStyle(QuietButtonStyle())
                        }
                        if !status.isEmpty { Text(status).font(.system(size: 10)) }
                        if !logs.isEmpty { Text(logs).font(.system(size: 9.5, design: .monospaced)).lineLimit(20) }
                    }
                }
                if let result {
                    SectionCard(title: "Verified result", subtitle: "Downloaded and matched to the submitted job") {
                        Text(Self.pretty(result)).font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                if !history.isEmpty {
                    SectionCard(title: "Job history", subtitle: "Persisted across application restarts") {
                        ForEach(history) { item in
                            HStack(spacing: 8) {
                                Text(item.jobID).font(.system(size: 10.5, design: .monospaced))
                                Spacer()
                                Text(item.lastStatus ?? "QUEUED").font(.system(size: 9.5))
                                Text(item.accelerator).font(.system(size: 9.5))
                                Text(item.kernel).font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 680, minHeight: 620)
        .background(Theme.background)
        .task { history = await KaggleClient.shared.history() }
        .confirmationDialog("Authorize one GPU smoke job?", isPresented: $confirmGPU) {
            Button("Authorize and Run") { gpuAuthorized = true; Task { await run("gpu_smoke", accelerator, true) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This consumes Kaggle GPU quota. No paid fallback or model download is used.") }
    }

    @MainActor private func login() async {
        busy = true; defer { busy = false }
        do { _ = try await KaggleClient.shared.login(); await check() }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func revoke() async {
        busy = true; defer { busy = false }
        do { _ = try await KaggleClient.shared.revoke(); authenticated = false }
        catch { self.error = error.localizedDescription }
    }
    @MainActor private func check() async {
        busy = true; defer { busy = false }
        let auth = await KaggleClient.shared.whoami()
        authenticated = auth.authenticated ?? false
        error = auth.error
    }
    @MainActor private func run(_ workload: String, _ accel: String, _ authorized: Bool = false) async {
        busy = true; defer { busy = false }
        do {
            job = try await KaggleClient.shared.submit(accelerator: accel, timeout: timeout,
                                                       workload: workload, authorizedGPU: authorized)
            result = nil
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func poll() async {
        busy = true; defer { busy = false }
        do { status = try await KaggleClient.shared.status(job!.kernel); await KaggleClient.shared.updateStatus(job!.jobID, status: status); history = await KaggleClient.shared.history() } catch { self.error = error.localizedDescription }
    }
    @MainActor private func fetch() async {
        busy = true; defer { busy = false }
        do { result = try await KaggleClient.shared.output(job!.kernel, expected: job!) } catch { self.error = error.localizedDescription }
    }
    @MainActor private func readLogs() async {
        busy = true; defer { busy = false }
        do { logs = try await KaggleClient.shared.logs(job!.kernel) } catch { self.error = error.localizedDescription }
    }
    private static func pretty(_ obj: [String: JSONValue]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
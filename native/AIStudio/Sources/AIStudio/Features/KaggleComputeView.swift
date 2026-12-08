import SwiftUI

/// Native Kaggle managed-batch compute (GPU T4 x2 + Unsloth training + canonical telemetry import).
struct KaggleComputeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var authenticated = false
    @State private var username: String?
    @State private var quotaText: String?
    @State private var accelerator = "NvidiaTeslaT4"
    @State private var timeout = 600
    @State private var baseModel = "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit"
    @State private var maxSteps = 5
    @State private var selectedDatasetID = ""
    @State private var datasets: [(id: String, label: String)] = []
    @State private var confirmGPU = false
    @State private var confirmUnsloth = false
    @State private var history: [KaggleJob] = []
    @State private var job: KaggleJob?
    @State private var result: [String: JSONValue]?
    @State private var status = ""
    @State private var logs = ""
    @State private var telemetryNote = ""
    @State private var pollingTask: Task<Void, Never>?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kaggle GPU Compute").font(.system(size: 19, weight: .bold, design: .rounded))
                        Text("Managed batch GPU T4 x2 & Unsloth training with automatic telemetry import into registry/studio.db.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button("Close") { dismiss() }.buttonStyle(QuietButtonStyle())
                }
                if let error { ErrorBanner(message: error) }

                SectionCard(title: "Kaggle Account", subtitle: "Uses the official Kaggle CLI OAuth session; credentials are never displayed") {
                    HStack(spacing: 8) {
                        Button("Connect Kaggle") { Task { await login() } }
                            .buttonStyle(GoldButtonStyle()).disabled(busy)
                        Button("Check Credentials") { Task { await check() } }
                            .buttonStyle(QuietButtonStyle())
                        if authenticated {
                            Button("Disconnect") { Task { await revoke() } }
                                .buttonStyle(QuietButtonStyle())
                            StatusPill(text: username.map { "Connected · \($0)" } ?? "Authenticated", color: Theme.success, symbol: "checkmark.circle.fill")
                        }
                    }
                    if let quotaText, !quotaText.isEmpty {
                        Text(quotaText).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    }
                }

                SectionCard(title: "Accelerator & Workload", subtitle: "GPU T4 x2 provides two separate 16 GB GPUs (FP16 only, no BF16). Retired P100 is removed.") {
                    Picker("Accelerator", selection: $accelerator) {
                        Text("CPU (4 vCPU)").tag("none")
                        Text("GPU T4 x2 (2× 16 GB, FP16)").tag("NvidiaTeslaT4")
                        Text("TPU v5e-8").tag("TpuV5E8")
                    }
                    Picker("Unsloth Base Model (4-bit QLoRA)", selection: $baseModel) {
                        Text("Qwen2.5-0.5B-Instruct (4-bit)").tag("unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit")
                        Text("Llama-3.2-1B-Instruct (4-bit)").tag("unsloth/Llama-3.2-1B-Instruct-bnb-4bit")
                        Text("Qwen2.5-3B-Instruct (4-bit)").tag("unsloth/Qwen2.5-3B-Instruct-bnb-4bit")
                    }
                    Picker("Training Dataset (Dataset Lab SHA-256 Verified)", selection: $selectedDatasetID) {
                        Text("Built-in 8-row SFT smoke dataset").tag("")
                        ForEach(datasets, id: \.id) { ds in
                            Text(ds.label).tag(ds.id)
                        }
                    }
                    HStack(spacing: 16) {
                        Stepper("Timeout \(timeout) s", value: $timeout, in: 60...1800, step: 60)
                        Stepper("Steps \(maxSteps)", value: $maxSteps, in: 5...50, step: 5)
                    }
                    HStack(spacing: 8) {
                        Button(busy ? "Working…" : "Test CPU") { Task { await run("cpu_smoke", "none") } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy)
                        Button("GPU T4 x2 Smoke") { confirmGPU = true }
                            .buttonStyle(GoldButtonStyle()).disabled(busy || accelerator == "none")
                        Button("Unsloth T4 Train (\(maxSteps) steps)") { confirmUnsloth = true }
                            .buttonStyle(GoldButtonStyle()).disabled(busy || accelerator != "NvidiaTeslaT4")
                    }
                }

                if let job {
                    SectionCard(title: "Active Job", subtitle: "\(job.jobID) · \(job.accelerator)") {
                        Text("Kernel: \(job.kernel)").font(.system(size: 11, design: .monospaced))
                        Text(job.response).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 8) {
                            Button("Refresh Status") { Task { await pollOnce() } }.buttonStyle(QuietButtonStyle())
                            Button(pollingTask == nil ? "Auto-Poll" : "Stop Polling") {
                                if pollingTask != nil {
                                    pollingTask?.cancel(); pollingTask = nil
                                } else {
                                    startPolling()
                                }
                            }.buttonStyle(QuietButtonStyle())
                            Button("Download & Import Telemetry") { Task { await fetchAndImport() } }.buttonStyle(GoldButtonStyle())
                            Button("Logs") { Task { await readLogs() } }.buttonStyle(QuietButtonStyle())
                        }
                        if !status.isEmpty { StatusPill(text: status, color: Theme.vizCyan) }
                        if !telemetryNote.isEmpty { Text(telemetryNote).font(.system(size: 11)).foregroundStyle(Theme.success) }
                        if !logs.isEmpty {
                            Text(logs).font(.system(size: 9.5, design: .monospaced)).lineLimit(20).textSelection(.enabled)
                        }
                    }
                }

                if let result {
                    SectionCard(title: "Verified Output & GPU Hardware", subtitle: "Downloaded and matched to submitted job_id & challenge") {
                        Text(Self.pretty(result)).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                    }
                }

                if !history.isEmpty {
                    SectionCard(title: "Job History", subtitle: "Persisted across application restarts") {
                        ForEach(history) { item in
                            HStack(spacing: 8) {
                                Text(item.jobID).font(.system(size: 10.5, design: .monospaced))
                                Spacer()
                                StatusPill(text: item.lastStatus ?? "QUEUED", color: Theme.stateColor(item.lastStatus))
                                Text(item.accelerator).font(.system(size: 10))
                                Text(item.kernel).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 720, minHeight: 640)
        .background(Color.clear)
        .task {
            history = await KaggleClient.shared.history()
            await loadDatasets()
            await check()
        }
        .onDisappear { pollingTask?.cancel() }
        .confirmationDialog("Authorize GPU T4 x2 Smoke Test?", isPresented: $confirmGPU) {
            Button("Authorize and Submit") { Task { await submitManaged("gpu_smoke") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Submits a minimal CUDA FP16 verification script to Kaggle GPU T4 x2. Consumes a small amount of Kaggle GPU quota.") }
        .confirmationDialog("Authorize Unsloth T4 Training Smoke Test?", isPresented: $confirmUnsloth) {
            Button("Authorize and Submit") { Task { await submitManaged("unsloth_smoke") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Submits a 5-step Unsloth 4-bit QLoRA FP16 smoke test (Qwen2.5-0.5B) pinned to single T4 GPU. Consumes Kaggle GPU quota.") }
    }

    @MainActor private func login() async {
        busy = true; defer { busy = false }
        do { _ = try await KaggleClient.shared.login(); await check() }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func revoke() async {
        busy = true; defer { busy = false }
        do { _ = try await KaggleClient.shared.revoke(); authenticated = false; username = nil }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func check() async {
        busy = true; defer { busy = false }
        do {
            let data = try await NextGenClient.shared.runRaw(command: "kaggle-auth")
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                authenticated = (obj["authenticated"] as? Bool) ?? false
                username = obj["username"] as? String
                if let q = obj["quota"] as? [String: Any], let raw = q["raw"] as? String {
                    quotaText = raw
                }
                error = authenticated ? nil : (obj["error"] as? String)
                return
            }
        } catch {}
        let auth = await KaggleClient.shared.whoami()
        authenticated = auth.authenticated ?? false
        error = auth.error
    }

    @MainActor private func run(_ workload: String, _ accel: String, _ authorized: Bool = false) async {
        busy = true; defer { busy = false }
        do {
            job = try await KaggleClient.shared.submit(accelerator: accel, timeout: timeout, workload: workload, authorizedGPU: authorized)
            result = nil; telemetryNote = ""; error = nil
            history = await KaggleClient.shared.history()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func loadDatasets() async {
        do {
            let data = try await NextGenClient.shared.runRaw(command: "dataset-summary")
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["datasets"] as? [[String: Any]] {
                datasets = list.compactMap { d in
                    guard let id = d["dataset_id"] as? String, let name = d["name"] as? String else { return nil }
                    let rows = (d["total_rows"] as? Int) ?? 0
                    let mod = (d["modality"] as? String) ?? "sft"
                    return (id: id, label: "\(name) (\(rows) rows · \(mod))")
                }
            }
        } catch {}
    }

    @MainActor private func submitManaged(_ workload: String) async {
        busy = true; defer { busy = false }
        do {
            let paramsB: Double = baseModel.contains("3B") ? 3.0 : (baseModel.contains("1B") ? 1.0 : 0.5)
            var req: [String: Any] = [
                "workload": workload,
                "accelerator": accelerator,
                "timeout": timeout,
                "authorized_gpu": true,
                "base_model": baseModel,
                "params_b": paramsB,
                "max_steps": maxSteps,
            ]
            if !selectedDatasetID.isEmpty {
                req["dataset_id"] = selectedDatasetID
            }
            let data = try await NextGenClient.shared.runRaw(command: "kaggle-submit", payload: req)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if (obj["ok"] as? Bool) != true {
                error = (obj["error"] as? String) ?? "Kaggle submission failed"
                return
            }
            let kj = KaggleJob(
                jobID: (obj["job_id"] as? String) ?? "",
                challenge: (obj["challenge"] as? String) ?? "",
                accelerator: accelerator,
                timeout: timeout,
                response: (obj["push_output"] as? String) ?? "",
                kernel: (obj["kernel"] as? String) ?? "",
                lastStatus: "QUEUED"
            )
            await KaggleClient.shared.record(kj)
            job = kj
            history = await KaggleClient.shared.history()
            result = nil; telemetryNote = ""; status = "QUEUED"; error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task {
            var delay: UInt64 = 5
            for _ in 0..<40 {
                if Task.isCancelled { break }
                await pollOnce()
                let up = status.uppercased()
                if up.contains("COMPLETE") || up.contains("ERROR") || up.contains("FAIL") || up.contains("CANCEL") {
                    break
                }
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                delay = min(30, delay + 5)
            }
            await MainActor.run { pollingTask = nil }
        }
    }

    @MainActor private func pollOnce() async {
        guard let job else { return }
        do {
            status = try await KaggleClient.shared.status(job.kernel)
            await KaggleClient.shared.updateStatus(job.jobID, status: status)
            history = await KaggleClient.shared.history()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func fetchAndImport() async {
        guard let job else { return }
        busy = true; defer { busy = false }
        do {
            let data = try await NextGenClient.shared.runRaw(command: "kaggle-fetch", payload: [
                "kernel": job.kernel,
                "job_id": job.jobID,
                "challenge": job.challenge,
            ])
            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (obj["ok"] as? Bool) == true {
                    if let res = obj["result"] as? [String: Any] {
                        result = res.compactMapValues { JSONValue.fromAny($0) }
                    }
                    let rid = (obj["telemetry_run_id"] as? String) ?? "recorded"
                    let dbOk = (obj["db_integrity"] as? String) ?? "ok"
                    telemetryNote = "Telemetry imported to registry/studio.db (run \(rid), integrity: \(dbOk))"
                    error = nil
                    return
                } else {
                    error = (obj["error"] as? String) ?? "Output download failed"
                    return
                }
            }
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func readLogs() async {
        guard let job else { return }
        busy = true; defer { busy = false }
        do { logs = try await KaggleClient.shared.logs(job.kernel) } catch { self.error = error.localizedDescription }
    }

    private static func pretty(_ obj: [String: JSONValue]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

private extension JSONValue {
    static func fromAny(_ value: Any) -> JSONValue? {
        switch value {
        case let s as String: return .string(s)
        case let b as Bool: return .bool(b)
        case let n as NSNumber: return .number(n.doubleValue)
        case let a as [Any]: return .array(a.compactMap { fromAny($0) })
        case let d as [String: Any]: return .object(d.compactMapValues { fromAny($0) })
        default: return nil
        }
    }
}

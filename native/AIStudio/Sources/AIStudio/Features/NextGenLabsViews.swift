import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. Evaluation Lab (Inspect AI + Promptfoo + Local Registry Suites)

struct EvaluationLabView: View {
    @EnvironmentObject private var state: AppState
    @State private var summary: EvalSummaryEnvelope?
    @State private var selectedEvalRun: EvalRunDetail?
    @State private var selectedSuite = "reasoning"
    @State private var selectedModel = ""
    @State private var running = false
    @State private var error: String?
    @State private var notice: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Evaluation Lab",
                    subtitle: "Studio Native benchmarks bound to MODEL_REGISTRY.json (optional Inspect AI & Promptfoo CLI detection)",
                    symbol: "checkmark.seal.fill",
                    colors: [Theme.vizPurple, Theme.vizCyan],
                    badge: "\(summary?.runs.count ?? 0) runs"
                ) {
                    Button { Task { await reload() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(QuietButtonStyle())
                }

                if let error { ErrorBanner(message: error) { Task { await reload() } } }
                if let notice {
                    StatusPill(text: notice, color: Theme.success, symbol: "checkmark.circle.fill")
                }

                if let b = summary?.backends {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        Metric(label: "Registry Models", value: "\(b.registryModelCount)", detail: "Local model registry")
                        Metric(label: "Inspect AI CLI", value: b.inspectAiInstalled ? "Installed" : "Optional", detail: b.inspectAiInstalled ? "MIT · native arm64" : "uv pip install inspect-ai", tint: b.inspectAiInstalled ? Theme.success : Theme.textSecondary)
                        Metric(label: "Promptfoo CLI", value: b.promptfooInstalled ? "Installed" : (b.npxAvailable ? "npx ready" : "Optional"), detail: "Air-gapped local red-team", tint: (b.promptfooInstalled || b.npxAvailable) ? Theme.vizCyan : Theme.textSecondary)
                        Metric(label: "Live Local Models", value: "\(b.liveLmstudioModels.count + b.liveGatewayModels.count)", detail: "LM Studio / Gateway")
                    }
                }

                SectionCard(title: "Run Repeatable Benchmark Suite", subtitle: "Evaluates coding, reasoning, structured JSON, tool calling, agent planning, prompt A/B & local red-teaming") {
                    HStack(spacing: 10) {
                        Picker("Suite", selection: $selectedSuite) {
                            ForEach(summary?.backends.suites ?? ["reasoning", "coding", "structured_json", "tool_calling", "agent_workflows", "prompt_compare", "redteam"], id: \.self) {
                                Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0)
                            }
                        }
                        .frame(width: 210)

                        Picker("Model", selection: $selectedModel) {
                            ForEach(availableModels, id: \.self) { Text($0).tag($0) }
                        }
                        .frame(maxWidth: 320)

                        Spacer()

                        Button(running ? "Evaluating…" : "Run Suite") {
                            Task { await runSelected() }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(running || selectedModel.isEmpty)
                    }
                }

                SectionCard(title: "Evaluation History", subtitle: "Click any evaluation run to inspect per-sample scores, latencies & linked OTel traces") {
                    if let runs = summary?.runs, !runs.isEmpty {
                        ForEach(runs) { run in
                            HStack(spacing: 10) {
                                Button {
                                    Task { await inspectEval(run.runId) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(run.suiteName) · \(run.modelId)")
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(Theme.textPrimary)
                                        Text("\(run.framework) · \(run.startedAt) · \(run.totalTokens ?? 0) tok · P50 \(Int(run.p50LatencyMs ?? 0)) ms")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if let pr = run.passRate {
                                    StatusPill(
                                        text: String(format: "%.0f%% (%d/%d)", pr * 100, run.passedSamples ?? 0, run.totalSamples ?? 0),
                                        color: pr >= 0.8 ? Theme.success : (pr >= 0.5 ? Theme.warning : Theme.failure)
                                    )
                                }
                                StatusPill(text: run.status.uppercased(), color: Theme.stateColor(run.status))
                                Button("Inspect") {
                                    Task { await inspectEval(run.runId) }
                                }
                                .buttonStyle(QuietButtonStyle())
                            }
                            .padding(.vertical, 5)
                            if run.id != runs.last?.id { Divider() }
                        }
                    } else {
                        Text("No evaluation runs recorded yet. Select a model and click Run Suite.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if let detail = selectedEvalRun {
                    SectionCard(title: "Evaluation Inspector · \(detail.runId)", subtitle: "\(detail.suiteName) on \(detail.modelId) (\(detail.framework))") {
                        if let path = detail.rawArtifactPath, !path.isEmpty {
                            HStack {
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Button("Reveal Report JSON") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                }
                                .buttonStyle(QuietButtonStyle())
                            }
                        }
                        ForEach(detail.results) { sample in
                            HStack(spacing: 8) {
                                StatusPill(text: sample.passed != 0 ? "PASS" : "FAIL", color: sample.passed != 0 ? Theme.success : Theme.failure)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(sample.sampleId) · scorer: \(sample.scorerName ?? "default")")
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    Text("\(Int(sample.latencyMs ?? 0)) ms · \(sample.inputTokens ?? 0) in / \(sample.outputTokens ?? 0) out · trace \(sample.traceId.map { String($0.prefix(12)) } ?? "—")")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                    if let err = sample.errorMessage, !err.isEmpty {
                                        Text(err).font(.system(size: 10)).foregroundStyle(Theme.failure).lineLimit(2)
                                    }
                                }
                                Spacer()
                                Text(String(format: "%.2f", sample.score))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.clear)
        .task { await reload() }
    }

    private var availableModels: [String] {
        let live = (summary?.backends.liveLmstudioModels ?? []) + (summary?.backends.liveGatewayModels ?? [])
        let reg = summary?.models ?? []
        let merged = Array(NSOrderedSet(array: live + reg)) as? [String] ?? []
        return merged.isEmpty ? ["qwen3.8-9b-distill"] : merged
    }

    private func reload() async {
        do {
            let env = try await NextGenClient.shared.decode(EvalSummaryEnvelope.self, command: "eval-summary")
            summary = env
            if selectedModel.isEmpty, let first = availableModels.first {
                selectedModel = first
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func inspectEval(_ runId: String) async {
        do {
            selectedEvalRun = try await NextGenClient.shared.decode(EvalRunDetail.self, command: "eval-run-detail", payload: ["run_id": runId])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runSelected() async {
        running = true
        notice = nil
        defer { running = false }
        do {
            _ = try await NextGenClient.shared.runRaw(
                command: "eval-run",
                payload: ["suite": selectedSuite, "model_id": selectedModel, "framework": "studio_native"]
            )
            notice = "Completed \(selectedSuite) on \(selectedModel)"
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 2. Observability Lab (OpenTelemetry Local Ledger + Opt-In Langfuse v4)

struct ObservabilityLabView: View {
    @State private var summary: ObsSummaryEnvelope?
    @State private var selectedTrace: OtelTraceDetail?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Observability Lab",
                    subtitle: "OpenTelemetry GenAI local trace ledger with opt-in Langfuse v4 OTLP/HTTP export",
                    symbol: "waveform.path.ecg.rectangle.fill",
                    colors: [Theme.vizCyan, Theme.vizBlue],
                    badge: summary?.status.mode ?? "Local Only"
                ) {
                    Button { Task { await reload() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(QuietButtonStyle())
                }

                if let error { ErrorBanner(message: error) { Task { await reload() } } }

                if let st = summary?.status {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        Metric(label: "Privacy Mode", value: st.mode, detail: st.otlpEnabled ? st.langfuseBaseUrl : "Zero egress by default", tint: st.otlpEnabled ? Theme.vizCyan : Theme.success)
                        Metric(label: "Traces Stored", value: "\(st.traceCount)", detail: "Local SQLite ledger")
                        Metric(label: "OTel Spans", value: "\(st.spanCount)", detail: "request · route · gen_ai")
                        Metric(label: "OTLP Exported", value: "\(st.exportCompleted)", detail: "\(st.exportPending) pending")
                    }
                }

                SectionCard(title: "Recent Traces", subtitle: "Click any trace to inspect its nested span waterfall") {
                    if let traces = summary?.traces, !traces.isEmpty {
                        ForEach(traces) { tr in
                            Button {
                                Task { await loadTrace(tr.traceId) }
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tr.userRequestPreview?.isEmpty == false ? (tr.userRequestPreview ?? "") : tr.traceId)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(tr.source) · \(tr.selectedModelId ?? "—") · \(tr.totalInputTokens ?? 0) in / \(tr.totalOutputTokens ?? 0) out · \(Int(tr.durationMs ?? 0)) ms")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    StatusPill(text: tr.status, color: tr.status == "OK" ? Theme.success : Theme.failure)
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if tr.id != traces.last?.id { Divider() }
                        }
                    } else {
                        Text("No OTel traces recorded yet. Run an evaluation or traced inference to populate the waterfall.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if let detail = selectedTrace {
                    SectionCard(title: "Span Waterfall", subtitle: "Trace \(detail.traceId)") {
                        ForEach(detail.spans) { sp in
                            HStack(spacing: 10) {
                                Text(sp.parentSpanId == nil ? "●" : "↳")
                                    .foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(sp.name)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    Text("\(sp.spanType) · \(sp.modelId ?? "internal") · \(sp.inputTokens ?? 0) in / \(sp.outputTokens ?? 0) out")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Text(String(format: "%.1f ms", sp.durationMs ?? 0))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                StatusPill(text: sp.statusCode, color: sp.statusCode == "OK" ? Theme.success : Theme.failure)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.clear)
        .task { await reload() }
    }

    private func reload() async {
        do {
            summary = try await NextGenClient.shared.decode(ObsSummaryEnvelope.self, command: "obs-summary")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadTrace(_ id: String) async {
        do {
            selectedTrace = try await NextGenClient.shared.decode(OtelTraceDetail.self, command: "obs-trace", payload: ["trace_id": id])
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 3. Dataset Lab (Hugging Face Hub, Kaggle, URL Download + Local Provenance)

struct DatasetDownloadProgressDTO: Codable, Sendable, Equatable {
    let active: Bool
    let source: String
    let file: String
    let fileIndex: Int
    let totalFiles: Int
    let downloadedBytes: Int64
    let totalBytes: Int64
    let remainingBytes: Int64
    let percent: Double
    let speedBps: Double
    let etaSeconds: Double?
    let status: String
    let error: String?

    static func readCurrent() -> DatasetDownloadProgressDTO? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AppData/Ai studio/candidate/logs/dataset_download_progress.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        return try? dec.decode(DatasetDownloadProgressDTO.self, from: data)
    }

    static func formatETA(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s >= 0 else { return "calculating…" }
        if s < 60 { return "\(Int(s.rounded()))s remaining" }
        let m = Int(s) / 60
        let rem = Int(s) % 60
        return "\(m)m \(rem)s remaining"
    }
}

struct DatasetLabView: View {
    @State private var summary: DatasetSummaryEnvelope?
    @State private var hfRepo = ""
    @State private var downloadFolder: String = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads/AIStudio-Datasets").path
    @State private var busy = false
    @State private var busyLabel = ""
    @State private var error: String?
    @State private var verifyStatus: String?
    @State private var dlProgress: DatasetDownloadProgressDTO?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Dataset Lab",
                    subtitle: "Download datasets to your Mac from Hugging Face, Kaggle, GitHub, or direct URLs with SHA-256 provenance",
                    symbol: "cylinder.split.1x2.fill",
                    colors: [Theme.vizGreen, Theme.vizCyan],
                    badge: "\(summary?.datasets.count ?? 0) datasets"
                ) {
                    HStack(spacing: 8) {
                        Button("Import Local…") { pickLocalDataset() }
                            .buttonStyle(GoldButtonStyle())
                        Button { Task { await reload() } } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                }

                if let error { ErrorBanner(message: error) { Task { await reload() } } }
                if let verifyStatus {
                    StatusPill(text: verifyStatus, color: (verifyStatus.contains("OK") || verifyStatus.contains("Downloaded") || verifyStatus.contains("Previewed") || verifyStatus.contains("Imported")) ? Theme.success : Theme.warning)
                }

                if let prog = dlProgress, prog.active {
                    SectionCard(title: "Currently Downloading", subtitle: "\(prog.source) · \(prog.file)") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                StatusPill(text: prog.status.uppercased(), color: Theme.vizCyan, symbol: "arrow.down.circle.fill")
                                if prog.totalFiles > 0 {
                                    Text("File \(prog.fileIndex) of \(prog.totalFiles)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Text(String(format: "%.1f%%", prog.percent))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Theme.vizCyan)
                            }
                            if prog.totalBytes > 0 {
                                ProgressView(value: prog.percent, total: 100.0)
                                    .progressViewStyle(.linear)
                            } else {
                                ProgressView()
                                    .progressViewStyle(.linear)
                            }
                            HStack(spacing: 14) {
                                Text("Downloaded: \(ByteCountFormatter.string(fromByteCount: prog.downloadedBytes, countStyle: .file))")
                                if prog.totalBytes > 0 {
                                    Text("Total: \(ByteCountFormatter.string(fromByteCount: prog.totalBytes, countStyle: .file))")
                                    Text("Remaining: \(ByteCountFormatter.string(fromByteCount: prog.remainingBytes, countStyle: .file))")
                                        .foregroundStyle(Theme.warning)
                                }
                                Spacer()
                                if prog.speedBps > 0 {
                                    Text("\(ByteCountFormatter.string(fromByteCount: Int64(prog.speedBps), countStyle: .file))/s")
                                }
                                Text(DatasetDownloadProgressDTO.formatETA(prog.etaSeconds))
                                    .foregroundStyle(Theme.vizGreen)
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }

                SectionCard(title: "Download Dataset to Mac", subtitle: "Paste a Hugging Face URL (or org/repo), Kaggle dataset URL, GitHub file URL, or direct CSV/JSONL/JSON/Parquet/ZIP link") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            TextField("Paste Hugging Face, Kaggle, GitHub, or direct dataset URL (or org/repo)", text: $hfRepo)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit {
                                    if !busy && !hfRepo.trimmingCharacters(in: .whitespaces).isEmpty {
                                        Task { await downloadFromLink(hfRepo) }
                                    }
                                }
                            Button(busy && busyLabel == "download" ? "Downloading…" : "Download to Mac") {
                                Task { await downloadFromLink(hfRepo) }
                            }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(busy || hfRepo.trimmingCharacters(in: .whitespaces).isEmpty)

                            Button(busy && busyLabel == "preview" ? "Previewing…" : "Preview Only") {
                                Task { await inspectHF() }
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(busy || hfRepo.trimmingCharacters(in: .whitespaces).isEmpty)
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Theme.vizCyan)
                            Text("Save to Mac:")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(downloadFolder)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Choose Folder…") { pickDownloadFolder() }
                                .buttonStyle(QuietButtonStyle())
                            Button("Open Folder") {
                                let url = URL(fileURLWithPath: downloadFolder)
                                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(url)
                            }
                            .buttonStyle(QuietButtonStyle())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                SectionCard(title: "Registered Datasets", subtitle: "Immutable SHA-256 references verified before every local MLX or Kaggle training run") {
                    if let items = summary?.datasets, !items.isEmpty {
                        ForEach(items) { ds in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(ds.name)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        StatusPill(text: ds.modality, color: Theme.vizPurple)
                                        StatusPill(text: ds.format.uppercased(), color: Theme.vizBlue)
                                        if ds.totalBytes > 0 {
                                            StatusPill(text: ByteCountFormatter.string(fromByteCount: Int64(ds.totalBytes), countStyle: .file), color: Theme.vizCyan)
                                        }
                                    }
                                    Text("\(ds.totalRows) rows · sha256: \(String(ds.contentSha256.prefix(16)))… · \(ds.localCachePath ?? ds.sourceUri)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if let localPath = ds.localCachePath, !localPath.isEmpty {
                                    Button("Reveal in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: localPath)])
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                } else {
                                    Button("Download to Mac") {
                                        Task { await downloadFromLink(ds.sourceUri) }
                                    }
                                    .buttonStyle(GoldButtonStyle())
                                    .disabled(busy)
                                }
                                Button("Verify SHA-256") {
                                    Task { await verify(ds.datasetId) }
                                }
                                .buttonStyle(QuietButtonStyle())
                            }
                            .padding(.vertical, 5)
                            if ds.id != items.last?.id { Divider() }
                        }
                    } else {
                        Text("No datasets registered yet. Paste a link above and click Download to Mac, or click Import Local…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .padding(18)
        }
        .background(Color.clear)
        .task { await reload() }
        .task {
            while !Task.isCancelled {
                let nextDl = await Task.detached(priority: .utility) {
                    DatasetDownloadProgressDTO.readCurrent()
                }.value
                if Task.isCancelled { break }
                if dlProgress != nextDl { dlProgress = nextDl }
                let active = (nextDl?.active == true) || busy
                try? await Task.sleep(nanoseconds: active ? 500_000_000 : 6_000_000_000)
            }
        }
    }

    private func reload() async {
        do {
            summary = try await NextGenClient.shared.decode(DatasetSummaryEnvelope.self, command: "dataset-summary")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func pickDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Download Folder"
        if panel.runModal() == .OK, let url = panel.url {
            downloadFolder = url.path
        }
    }

    private func pickLocalDataset() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                busy = true
                busyLabel = "local"
                error = nil
                verifyStatus = nil
                defer { busy = false; busyLabel = "" }
                do {
                    let res = try await NextGenClient.shared.decode(DatasetActionResult.self, command: "dataset-import-local", payload: ["path": url.path])
                    if !res.ok {
                        self.error = res.error ?? "Failed to import local dataset."
                    } else {
                        verifyStatus = "Imported local dataset"
                        await reload()
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func downloadFromLink(_ sourceInput: String) async {
        busy = true
        busyLabel = "download"
        error = nil
        verifyStatus = nil
        defer { busy = false; busyLabel = "" }
        let raw = sourceInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await NextGenClient.shared.decode(
                DatasetActionResult.self,
                command: "dataset-download",
                payload: ["source": raw, "dest_root": downloadFolder],
                timeout: 3600
            )
            if !res.ok {
                self.error = res.error ?? "Dataset download failed."
                return
            }
            let dest = res.localPath ?? downloadFolder
            verifyStatus = "Downloaded to Mac: \(URL(fileURLWithPath: dest).lastPathComponent)"
            if sourceInput == hfRepo { hfRepo = "" }
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func inspectHF() async {
        busy = true
        busyLabel = "preview"
        error = nil
        verifyStatus = nil
        defer { busy = false; busyLabel = "" }
        let raw = hfRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await NextGenClient.shared.decode(DatasetActionResult.self, command: "dataset-inspect-hf", payload: ["repo_id": raw])
            if !res.ok {
                self.error = res.error ?? "Hugging Face inspection failed."
                return
            }
            verifyStatus = "Previewed \(raw)"
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func verify(_ id: String) async {
        do {
            let res = try await NextGenClient.shared.decode(DatasetVerifyResult.self, command: "dataset-verify", payload: ["dataset_id": id])
            verifyStatus = res.ok ? "SHA-256 OK (\(id))" : (res.error ?? "Checksum mismatch")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 4. GPU Experiments (MLflow + Unsloth T4) & ComfyUI Visual AI Hub

struct ExperimentsLabView: View {
    @State private var summary: ExpSummaryEnvelope?
    @State private var selectedRun: TrainingRunDetail?
    @State private var target = "kaggle_t4"
    @State private var paramsB = 8.0
    @State private var load4Bit = true
    @State private var bf16 = false
    @State private var seqLen = 2048
    @State private var validation: UnslothValidationDTO?
    @State private var exportNote: String?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Experiments, Unsloth & ComfyUI",
                    subtitle: "MLflow lifecycle tracking, Kaggle T4 Unsloth VRAM guardrails & optional ComfyUI Visual AI engine",
                    symbol: "flask.fill",
                    colors: [Theme.accent, Theme.vizPurple],
                    badge: "\(summary?.runs.count ?? 0) runs"
                ) {
                    Button { Task { await reload() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(QuietButtonStyle())
                }

                if let error { ErrorBanner(message: error) { Task { await reload() } } }
                if let exportNote {
                    StatusPill(text: exportNote, color: Theme.vizCyan, symbol: "arrow.up.doc")
                }

                SectionCard(title: "Unsloth Kaggle T4 Pre-Launch Validator", subtitle: "Enforces CUDA SM >= 7.0, 14.74 GB usable T4 VRAM ceiling, and FP16-only guardrails (blocks unsupported Apple Silicon local runs)") {
                    HStack(spacing: 12) {
                        Picker("Target", selection: $target) {
                            Text("Kaggle T4 (16 GB)").tag("kaggle_t4")
                            Text("Local Mac (Apple Silicon)").tag("apple_silicon")
                            Text("Kaggle P100 (SM 6.0)").tag("kaggle_p100")
                        }
                        .frame(width: 220)

                        Picker("Model Size", selection: $paramsB) {
                            Text("3B").tag(3.0)
                            Text("8B").tag(8.0)
                            Text("14B").tag(14.0)
                            Text("27B").tag(27.0)
                        }
                        .frame(width: 130)

                        Toggle("4-bit QLoRA", isOn: $load4Bit)
                        Toggle("BF16", isOn: $bf16)

                        Button("Validate") { Task { await runValidate() } }
                            .buttonStyle(GoldButtonStyle())
                    }

                    if let v = validation {
                        HStack(spacing: 10) {
                            StatusPill(text: v.ok ? "VALIDATED" : v.code, color: v.ok ? Theme.success : Theme.failure)
                            Text(v.message)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textPrimary)
                        }
                        if let rem = v.remediation, !rem.isEmpty {
                            Text("Fix: \(rem)")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.warning)
                        }
                    }
                }

                SectionCard(title: "Training Runs & MLflow Export", subtitle: "Click any run to inspect GPU metrics & LoRA adapter checkpoints; opt-in idempotent MLflow sync (UI on :17812)") {
                    if let runs = summary?.runs, !runs.isEmpty {
                        ForEach(runs) { run in
                            HStack(spacing: 10) {
                                Button {
                                    Task { await inspectRun(run.runId) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(run.experimentName ?? "experiment") · \(run.baseModelId)")
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(Theme.textPrimary)
                                        Text("\(run.backend) · \(run.kaggleKernelRef ?? run.runId) · \(run.startedAt)")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                StatusPill(text: run.status.uppercased(), color: Theme.stateColor(run.status))
                                Button("Inspect") {
                                    Task { await inspectRun(run.runId) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                Button(run.mlflowRunId != nil ? "Synced" : "Export MLflow") {
                                    Task { await exportMLflow(run.runId) }
                                }
                                .buttonStyle(QuietButtonStyle())
                                .disabled(run.mlflowRunId != nil)
                            }
                            .padding(.vertical, 4)
                            if run.id != runs.last?.id { Divider() }
                        }
                    } else {
                        Text("No tracked training runs yet. Ingest a Kaggle telemetry bundle or run a local MLX training job.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if let detail = selectedRun {
                    SectionCard(title: "Run Inspector · \(detail.runId)", subtitle: "\(detail.baseModelId) · \(detail.kaggleKernelRef ?? detail.backend)") {
                        if let dsSha = detail.datasetSha256, !dsSha.isEmpty {
                            Text("Dataset provenance: \(detail.datasetId ?? "inline") · sha256 \(String(dsSha.prefix(16)))…")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if !detail.metrics.isEmpty {
                            Text("Recorded Metrics (\(detail.metrics.count))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.top, 4)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], spacing: 8) {
                                ForEach(detail.metrics.prefix(12)) { m in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("step \(m.step) · \(m.key)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary)
                                        Text(String(format: "%.4g", m.value))
                                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        if !detail.artifacts.isEmpty {
                            Text("Artifacts & LoRA Adapter Checkpoints (\(detail.artifacts.count))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.top, 6)
                            ForEach(detail.artifacts) { art in
                                HStack(spacing: 8) {
                                    StatusPill(text: art.kind, color: art.kind == "adapter_checkpoint" ? Theme.vizPurple : Theme.vizCyan)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(URL(fileURLWithPath: art.localPath).lastPathComponent)
                                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                        Text("\(ByteCountFormatter.string(fromByteCount: Int64(art.sizeBytes), countStyle: .file)) · sha256 \(String(art.sha256.prefix(12)))…")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    Button("Reveal in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: art.localPath)])
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }
                }

                SectionCard(title: "ComfyUI External Visual AI Engine", subtitle: "Optional local HTTP/WS engine on port 8188 (image, video, audio & 3D workflow templates)") {
                    if let comfy = summary?.comfyStatus {
                        HStack(spacing: 10) {
                            StatusPill(
                                text: comfy.online ? "ONLINE · \(comfy.deviceName ?? "MPS")" : "OFFLINE (OPTIONAL)",
                                color: comfy.online ? Theme.success : Theme.textSecondary,
                                symbol: comfy.online ? "checkmark.circle.fill" : "bolt.slash"
                            )
                            Text(comfy.baseUrl)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer()
                            if comfy.online {
                                Button("Free MPS Memory") {
                                    Task { _ = try? await NextGenClient.shared.runRaw(command: "comfy-free") }
                                }
                                .buttonStyle(QuietButtonStyle())
                            }
                        }

                        if !comfy.online, let guide = comfy.setupGuide {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(guide, id: \.self) { step in
                                    Text(LocalizedStringKey("• \(step)"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.top, 4)
                        }
                    }

                    if let templates = summary?.comfyTemplates, !templates.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                            ForEach(templates) { tpl in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(tpl.name)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        Spacer()
                                        StatusPill(text: tpl.modality.uppercased(), color: Theme.vizBlue)
                                    }
                                    if let desc = tpl.description {
                                        Text(desc)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(10)
                                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.clear)
        .task { await reload(); await runValidate() }
    }

    private func reload() async {
        do {
            summary = try await NextGenClient.shared.decode(ExpSummaryEnvelope.self, command: "exp-summary")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runValidate() async {
        do {
            validation = try await NextGenClient.shared.decode(
                UnslothValidationDTO.self,
                command: "unsloth-validate",
                payload: ["target": target, "params_b": paramsB, "load_in_4bit": load4Bit, "bf16": bf16, "fp16": !bf16, "max_seq_length": seqLen]
            )
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func inspectRun(_ runId: String) async {
        do {
            selectedRun = try await NextGenClient.shared.decode(TrainingRunDetail.self, command: "exp-run", payload: ["run_id": runId])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func exportMLflow(_ runId: String) async {
        do {
            _ = try await NextGenClient.shared.runRaw(command: "exp-export-mlflow", payload: ["run_id": runId])
            exportNote = "Exported \(runId) to MLflow"
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

import AppKit
import Darwin
import SwiftUI
import UniformTypeIdentifiers

struct LocalTrainingProgressDTO: Codable, Sendable, Equatable {
    let active: Bool
    let success: Bool?
    let pid: Int32?
    let childPid: Int32?
    let status: String
    let stage: String
    let target: String
    let model: String
    let dataset: String
    let adapterPath: String
    let logFile: String?
    let startedAt: String?
    let finishedAt: String?
    let currentLoop: Int?
    let totalLoops: Int?
    let currentStep: Int
    let totalSteps: Int
    let remainingSteps: Int
    let percent: Double
    let initialTrainLoss: Double?
    let initialValLoss: Double?
    let trainLoss: Double?
    let valLoss: Double?
    let bestValLoss: Double?
    let itPerSec: Double?
    let tokensPerSec: Double?
    let peakMemGb: Double?
    let elapsedSeconds: Double
    let etaSeconds: Double?
    let trainRows: Int?
    let validRows: Int?
    let datasetFilesCount: Int?
    let rowsRepaired: Int?
    let rowsSkipped: Int?
    let rowsDeduped: Int?
    let adapterSizeBytes: Int64?
    let exitCode: Int?
    let lastLog: String?
    let logTail: [String]?
    let error: String?

    static func readCurrent() -> LocalTrainingProgressDTO? {
        let url = StudioPaths.logsRoot.appendingPathComponent("training_progress.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        return try? dec.decode(LocalTrainingProgressDTO.self, from: data)
    }

    static func readFullLog(path: String? = nil) -> String {
        let url: URL
        if let p = path, !p.isEmpty {
            url = URL(fileURLWithPath: p)
        } else {
            url = StudioPaths.logsRoot.appendingPathComponent("training_live.log")
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else {
            return "No training log file yet."
        }
        return text
    }

    static func formatDuration(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s >= 0 else { return "calculating…" }
        if s < 60 { return "\(Int(s.rounded()))s" }
        let m = Int(s) / 60
        let rem = Int(s) % 60
        if m < 60 { return "\(m)m \(rem)s" }
        let h = m / 60
        return "\(h)h \(m % 60)m"
    }
}

struct LocalModelEntry: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: String
    let format: String   // "MLX" or "GGUF"
    let source: String   // "ExternalModels", "LM Studio", "Staging"
    var trainableOnMac: Bool { format == "MLX" }
}

/// Native macOS Keychain-backed Hugging Face authentication helper for AI Studio.
/// Stores HF_TOKEN strictly in macOS Keychain (never UserDefaults, SQLite, or logs)
/// and verifies identity live against https://huggingface.co/api/whoami-v2.
enum HuggingFaceAuthStore {
    static let pluginID = "studio-huggingface"
    static let envKey = "HF_TOKEN"
    static let heretic9BRepo = "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"

    struct VerifyResult: Sendable, Equatable {
        let ok: Bool
        let username: String?
        let message: String
    }

    static func hasStoredToken() -> Bool {
        PluginKeychainStore.shared.exists(pluginID: pluginID, envKey: envKey)
    }

    static func retrieveToken() -> String? {
        PluginKeychainStore.shared.retrieve(
            requestingPluginID: pluginID,
            targetPluginID: pluginID,
            envKey: envKey
        )
    }

    static func saveToken(_ rawToken: String) throws {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        try PluginKeychainStore.shared.save(pluginID: pluginID, envKey: envKey, secret: trimmed)
    }

    static func disconnect() throws {
        try PluginKeychainStore.shared.delete(pluginID: pluginID, envKey: envKey)
    }

    static func isMappableHeretic9B(_ modelValue: String) -> Bool {
        let norm = modelValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return norm.contains("qwen3.8-9b-distill-uncensored-heretic")
            || norm == heretic9BRepo.lowercased()
    }

    static func verifyToken(_ token: String) async -> VerifyResult {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return VerifyResult(ok: false, username: nil, message: "Enter a Hugging Face access token (hf_...).")
        }
        guard let url = URL(string: "https://huggingface.co/api/whoami-v2") else {
            return VerifyResult(ok: false, username: nil, message: "Invalid Hugging Face API URL.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        req.setValue("AIStudio/1.7", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let name = (obj["name"] as? String) ?? (obj["fullname"] as? String) ?? "authenticated"
                return VerifyResult(ok: true, username: name, message: "Verified as \(name)")
            }
            if status == 401 || status == 403 {
                return VerifyResult(ok: false, username: nil, message: "Token rejected by Hugging Face (HTTP \(status)). Check your read token.")
            }
            return VerifyResult(ok: false, username: nil, message: "Hugging Face verification failed (HTTP \(status)).")
        } catch {
            return VerifyResult(
                ok: false,
                username: nil,
                message: PluginKeychainStore.redactSecrets(error.localizedDescription)
            )
        }
    }
}

/// Training Studio — dataset selection, live download progress, manifest builder,
/// and live Local MLX / Cloud training execution with step/loss/ETA tracking.
struct TrainingStudioView: View {
    @EnvironmentObject private var state: AppState

    // Base model
    @State private var baseModel: String = ""
    @State private var revision: String = "main"

    // Dataset
    @State private var datasetPath: String = ""
    @State private var datasetHash: String = ""
    @State private var adapterPath: String = ""
    @State private var goal = "Personal assistant"
    @State private var resource: TrainingResource = .thisMac
    @State private var showKaggle = false
    @State private var showColab = false
    @State private var datasetStats: [String: Any]?
    @State private var registeredDatasets: [DatasetRecord] = []
    @State private var downloadingDataset = false
    @State private var dlProgress: DatasetDownloadProgressDTO?
    @State private var prepareError: String?
    @State private var preparing = false
    @State private var autoAdapterPath: String = ""

    // Live Training Runner state
    @State private var trainLoops: Int = 1
    @State private var trainSteps: Int = 100
    @State private var learningRate: String = "1e-5"
    @State private var saveEvery: Int = 50
    @State private var batchSize: Int = 1
    @State private var loraLayers: Int = 8
    @State private var maxRows: Int = 0
    @State private var trainProgress: LocalTrainingProgressDTO?
    @State private var latestKaggleJob: KaggleJob?
    @State private var refreshingKaggleStatus = false
    @State private var trainNotice: String?
    @State private var showMonitor: Bool = true
    @State private var showFullLogs: Bool = false
    @State private var fullLogText: String = ""
    @State private var repairingDataset: Bool = false
    @State private var repairReport: [String: Any]?
    @State private var discoveredLocalModels: [LocalModelEntry] = []

    // Hugging Face Account (macOS Keychain-backed; username cached non-secret so opening Training never triggers a Keychain password prompt)
    private static let hfUsernameCacheKey = "ai.studio.hf.cachedUsername"
    @State private var hfTokenInput: String = ""
    @State private var hfConnected: Bool = false
    @State private var hfUsername: String? = UserDefaults.standard.string(forKey: "ai.studio.hf.cachedUsername")
    @State private var hfVerifying: Bool = false
    @State private var hfStatusMessage: String? = nil
    @State private var hfError: String? = nil

    private var isLocalTrainingRunning: Bool {
        guard let tp = trainProgress, tp.active else { return false }
        if let pid = tp.pid, pid > 0 {
            return Darwin.kill(pid, 0) == 0 || errno == EPERM
        }
        return tp.status.lowercased() == "running" || tp.status.lowercased() == "starting"
    }

    private var isKaggleTrainingRunning: Bool {
        guard let kj = latestKaggleJob else { return false }
        let st = (kj.lastStatus ?? "").uppercased()
        return st.contains("RUNNING") || st.contains("QUEUED")
    }

    private var studioRoot: String {
        StudioPaths.dataRoot.path
    }

    private var resolvedTrainingPythonPath: String? {
        let fm = FileManager.default
        let candidates = [
            StudioPaths.environmentsRoot.appendingPathComponent("training/bin/python").path,
            NSHomeDirectory() + "/AppData/Ai studio/candidate/environments/training/bin/python",
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private var runtimeAvailable: Bool {
        resolvedTrainingPythonPath != nil
    }

    private var kaggleCliAvailable: Bool {
        let fm = FileManager.default
        let candidates = [
            StudioPaths.environmentsRoot.appendingPathComponent("kaggle/bin/kaggle").path,
            NSHomeDirectory() + "/AppData/Ai studio/candidate/environments/kaggle/bin/kaggle",
        ]
        return candidates.contains { fm.isExecutableFile(atPath: $0) }
    }

    private var localMLXModels: [LocalModelEntry] {
        discoveredLocalModels.filter { $0.trainableOnMac }
    }

    private var localGGUFModels: [LocalModelEntry] {
        discoveredLocalModels.filter { !$0.trainableOnMac }
    }

    private var selectedModelIsMappableHeretic9B: Bool {
        HuggingFaceAuthStore.isMappableHeretic9B(baseModel)
    }

    private var selectedModelIsGGUF: Bool {
        let trimmed = baseModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(".gguf") { return true }
        if let entry = discoveredLocalModels.first(where: { $0.path == trimmed }) {
            return !entry.trainableOnMac
        }
        return false
    }

    private var selectedModelBlockedOnMac: Bool {
        selectedModelIsGGUF && !selectedModelIsMappableHeretic9B
    }

    private nonisolated static func scanLocalModels(studioRoot: String) -> [LocalModelEntry] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let roots: [(path: String, source: String, maxDepth: Int)] = [
            (StudioPaths.externalModelsRoot.appendingPathComponent("LLM").path, "ExternalModels", 3),
            (home + "/.lmstudio/models", "LM Studio", 4),
            (home + "/.cache/lm-studio/models", "LM Studio", 4),
            (studioRoot + "/staging", "Staging", 3),
        ]
        var found: [LocalModelEntry] = []
        var seenPaths = Set<String>()

        func visit(_ dir: URL, source: String, depth: Int, maxDepth: Int) {
            guard depth <= maxDepth else { return }
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            var hasConfig = false
            var hasGGUF = false
            var subdirs: [URL] = []

            for child in children {
                let name = child.lastPathComponent
                if name == "config.json" { hasConfig = true }
                if name.lowercased().hasSuffix(".gguf") { hasGGUF = true }
                if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    subdirs.append(child)
                }
            }

            if depth > 0 && (hasConfig || hasGGUF) {
                let canon = dir.standardizedFileURL.path
                if !seenPaths.contains(canon) {
                    seenPaths.insert(canon)
                    let format = hasConfig ? "MLX" : "GGUF"
                    let label = dir.lastPathComponent
                    found.append(LocalModelEntry(
                        id: canon,
                        name: label,
                        path: canon,
                        format: format,
                        source: source
                    ))
                }
                // Do not recurse into a matched model directory.
                return
            }

            for sub in subdirs {
                visit(sub, source: source, depth: depth + 1, maxDepth: maxDepth)
            }
        }

        for r in roots where fm.fileExists(atPath: r.path) {
            visit(URL(fileURLWithPath: r.path), source: r.source, depth: 0, maxDepth: r.maxDepth)
        }

        return found.sorted {
            if $0.trainableOnMac != $1.trainableOnMac { return $0.trainableOnMac }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var datasetLooksLikeURL: Bool {
        let t = datasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://") || t.lowercased().hasPrefix("kaggle:") {
            return true
        }
        return !t.hasPrefix("/") && !t.hasPrefix("~") && t.contains("/") && !t.contains(" ") && t.split(separator: "/").count == 2
    }

    // Preset / split / seed
    @State private var preset: TrainingPreset = .lora
    @State private var split: Int = 90
    @State private var seed: Int = 42

    // Result of the last manifest build
    @State private var builtManifest: String?
    @State private var builtAt: Date?

    // Open panels
    @State private var chooseDataset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                if let prepareError { ErrorBanner(message: prepareError) }
                if let trainNotice {
                    StatusPill(text: trainNotice, color: Theme.success, symbol: "checkmark.circle.fill")
                }

                // Always-available Training Monitor (Done / Doing / Remaining)
                if showMonitor {
                    if let tp = trainProgress {
                        liveTrainingCard(tp)
                    } else {
                        idleTrainingMonitorCard
                    }
                }

                // Live dataset download progress banner if a download is running
                if let prog = dlProgress, prog.active {
                    liveDownloadCard(prog)
                }

                resourceCard
                huggingFaceAccountCard
                baseModelCard
                datasetCard
                preflightCard
                presetCard
                estimatesCard
                goalCard
                manifestCard

                Text(resource.footerNote)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(Color.clear)
        .sheet(isPresented: $showKaggle, onDismiss: {
            Task { latestKaggleJob = await KaggleClient.shared.history().first }
        }) {
            KaggleComputeView(
                initialBaseModel: baseModel,
                initialDatasetPath: datasetPath,
                initialDatasetHash: datasetHash,
                initialSteps: trainSteps,
                initialLoops: trainLoops,
                initialLearningRate: learningRate,
                initialSaveEvery: saveEvery,
                initialBatchSize: batchSize,
                initialMaxRows: maxRows,
                initialAccelerator: resource == .kaggleCPU ? "none" : "NvidiaTeslaT4"
            )
        }
        .sheet(isPresented: $showColab) { ColabComputeView() }
        .fileImporter(isPresented: $chooseDataset, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result {
                datasetPath = url.path
                Task { await prepareDataset(url.path) }
            }
        }
        .task {
            async let datasetsTask: Void = loadRegisteredDatasets()
            let root = studioRoot
            let scanned = await Task.detached(priority: .userInitiated) {
                Self.scanLocalModels(studioRoot: root)
            }.value
            discoveredLocalModels = scanned
            latestKaggleJob = await KaggleClient.shared.history().first
            if state.models.isEmpty {
                await state.refresh(full: false)
            }
            await datasetsTask
            if baseModel.isEmpty, let firstMLX = localMLXModels.first {
                baseModel = firstMLX.path
            }
            let hasHFToken = await Task.detached(priority: .utility) {
                HuggingFaceAuthStore.hasStoredToken()
            }.value
            hfConnected = hasHFToken
            if !hfConnected {
                hfUsername = nil
                UserDefaults.standard.removeObject(forKey: Self.hfUsernameCacheKey)
            }
        }
        .task {
            while !Task.isCancelled {
                let (nextTrain, nextDl) = await Task.detached(priority: .utility) {
                    (LocalTrainingProgressDTO.readCurrent(), DatasetDownloadProgressDTO.readCurrent())
                }.value
                if Task.isCancelled { break }
                if trainProgress != nextTrain { trainProgress = nextTrain }
                if dlProgress != nextDl { dlProgress = nextDl }
                let active = (nextTrain?.active == true) || (nextDl?.active == true)
                try? await Task.sleep(nanoseconds: active ? 500_000_000 : 6_000_000_000)
            }
        }
    }

    // MARK: - Live Progress Cards

    private var idleTrainingMonitorCard: some View {
        let runningNow = isKaggleTrainingRunning
        let activeModelName = baseModel.isEmpty ? "not selected" : (baseModel.hasPrefix("/") ? URL(fileURLWithPath: baseModel).lastPathComponent : baseModel)
        let kaggleStatus = KaggleClient.normalizeStatus(latestKaggleJob?.lastStatus ?? "")
        return SectionCard(
            title: "Current Model Training Status",
            subtitle: runningNow
                ? "Where: Kaggle \(latestKaggleJob?.accelerator ?? "GPU") · Kernel: \(latestKaggleJob?.kernel ?? "—")"
                : "Where: \(resource.title) · Model: \(activeModelName)"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StatusPill(
                        text: runningNow ? "RUNNING · \(kaggleStatus.uppercased())" : "NOT RUNNING · IDLE",
                        color: runningNow ? Theme.vizCyan : Theme.textSecondary,
                        symbol: runningNow ? "bolt.fill" : "pause.circle"
                    )
                    Text(runningNow ? "Kaggle training job \(latestKaggleJob?.jobID ?? "") is active" : "No model is currently training")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let kj = latestKaggleJob {
                        Button(refreshingKaggleStatus ? "Checking…" : "Refresh Status") {
                            Task { await refreshLatestKaggleStatus(kj) }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(refreshingKaggleStatus)
                    }
                    if runningNow, let kj = latestKaggleJob {
                        Button("Stop Training") {
                            Task { await stopKaggleTracking(kj) }
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    if resource.isKaggle || latestKaggleJob != nil {
                        Button("Open Kaggle Monitor…") { showKaggle = true }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
                ProgressView(value: 0.0, total: Double(max(1, trainSteps)))
                    .progressViewStyle(.linear)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    Metric(label: "Status", value: runningNow ? "Running" : "Not Running", detail: runningNow ? kaggleStatus : "Idle")
                    Metric(label: "Done", value: "0 / \(trainSteps)", detail: "0% complete")
                    Metric(label: "Remaining", value: "\(trainSteps) steps", detail: runningNow ? "Open Kaggle Monitor" : "Ready to start")
                    Metric(label: "Current Model", value: activeModelName, detail: resource.shortBadge)
                }
            }
        }
    }

    @MainActor
    private func refreshLatestKaggleStatus(_ kj: KaggleJob) async {
        refreshingKaggleStatus = true
        defer { refreshingKaggleStatus = false }
        if let st = try? await KaggleClient.shared.status(kj.kernel) {
            await KaggleClient.shared.updateStatus(kj.jobID, status: st)
            latestKaggleJob = await KaggleClient.shared.history().first
        }
    }

    @MainActor
    private func stopKaggleTracking(_ kj: KaggleJob) async {
        await KaggleClient.shared.updateStatus(kj.jobID, status: "STOPPED")
        latestKaggleJob = await KaggleClient.shared.history().first
        trainNotice = "Marked Kaggle job \(kj.jobID) as stopped"
    }

    private func liveTrainingCard(_ tp: LocalTrainingProgressDTO) -> some View {
        let alive = isLocalTrainingRunning
        let succeeded = (tp.success == true) || (!alive && tp.status.lowercased() == "completed")
        let stopped = !alive && tp.status.lowercased() == "stopped"
        let badgeText: String = alive
            ? "RUNNING"
            : (succeeded ? "SUCCESS · COMPLETED" : (stopped ? "STOPPED" : "FAILED · \(tp.status.uppercased())"))
        let badgeColor: Color = alive
            ? Theme.vizCyan
            : (succeeded ? Theme.success : (stopped ? Theme.warning : Theme.failure))
        let badgeSymbol: String = alive
            ? "bolt.fill"
            : (succeeded ? "checkmark.circle.fill" : (stopped ? "pause.circle" : "xmark.octagon.fill"))
        let adapterSizeStr: String = {
            if let b = tp.adapterSizeBytes, b > 0 {
                return ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
            }
            return "—"
        }()
        let loopLabel = "\(tp.currentLoop ?? 1) / \(tp.totalLoops ?? 1)"
        let resolvedLogPath = tp.logFile ?? StudioPaths.logsRoot.appendingPathComponent("training_live.log").path

        return SectionCard(
            title: alive ? "Current Model Training Status — RUNNING" : (succeeded ? "Training Complete — SUCCESS" : "Current Model Training Status — \(tp.status.uppercased())"),
            subtitle: "Where: \(tp.target) · Completed Output: \(tp.adapterPath)"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusPill(text: badgeText, color: badgeColor, symbol: badgeSymbol)
                    Text(tp.stage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                    Spacer()
                    Text(String(format: "%.1f%%", tp.percent))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(succeeded ? Theme.success : Theme.vizCyan)
                    if alive {
                        Button("Stop Training") { stopLocalTraining(tp) }
                            .buttonStyle(QuietButtonStyle())
                    }
                }

                if tp.totalSteps > 0 {
                    ProgressView(value: Double(tp.currentStep), total: Double(tp.totalSteps))
                        .progressViewStyle(.linear)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    Metric(
                        label: "Loop & Steps",
                        value: "L\(loopLabel) · \(tp.currentStep)/\(tp.totalSteps)",
                        detail: "\(tp.remainingSteps) steps remaining"
                    )
                    Metric(
                        label: alive ? "Time Remaining" : "Elapsed",
                        value: alive ? LocalTrainingProgressDTO.formatDuration(tp.etaSeconds) : LocalTrainingProgressDTO.formatDuration(tp.elapsedSeconds),
                        detail: alive ? "Elapsed \(LocalTrainingProgressDTO.formatDuration(tp.elapsedSeconds))" : (succeeded ? "Completed OK" : "Exit \(tp.exitCode ?? -1)")
                    )
                    Metric(
                        label: "Loss",
                        value: tp.trainLoss.map { String(format: "%.4f", $0) } ?? "—",
                        detail: tp.bestValLoss.map { String(format: "Best Val %.4f", $0) } ?? (tp.valLoss.map { String(format: "Val %.4f", $0) } ?? "Evaluating…")
                    )
                    Metric(
                        label: "Output / Speed",
                        value: alive ? (tp.tokensPerSec.map { String(format: "%.0f tok/s", $0) } ?? "—") : adapterSizeStr,
                        detail: tp.peakMemGb.map { String(format: "Peak %.2f GB", $0) } ?? "Apple Silicon"
                    )
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Model: \(URL(fileURLWithPath: tp.model).lastPathComponent)   ·   Dataset: \(tp.dataset)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text("Saved Adapter Location: \(tp.adapterPath)   (Size: \(adapterSizeStr))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(succeeded ? Theme.success : Theme.textSecondary)
                        .textSelection(.enabled)
                    if let beforeVal = tp.initialValLoss, let afterVal = tp.valLoss, beforeVal > 0 {
                        let pctDrop = ((beforeVal - afterVal) / beforeVal) * 100.0
                        let bestPart = tp.bestValLoss.map { String(format: " · Best %.4f", $0) } ?? ""
                        Text(String(format: "Before -> After Val Loss: %.4f -> %.4f (%+.1f%%%@)", beforeVal, afterVal, -pctDrop, bestPart))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(afterVal < beforeVal ? Theme.success : Theme.warning)
                    }
                    if tp.trainRows != nil || tp.datasetFilesCount != nil {
                        Text("Dataset Summary: \(tp.datasetFilesCount ?? 1) file(s) · \(tp.trainRows ?? 0) train / \(tp.validRows ?? 0) valid · \(tp.rowsRepaired ?? 0) repaired · \(tp.rowsDeduped ?? 0) deduped · \(tp.rowsSkipped ?? 0) skipped")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let started = tp.startedAt {
                        Text("Started: \(started)" + (tp.finishedAt.map { "   ·   Finished: \($0)" } ?? ""))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let err = tp.error, !err.isEmpty {
                        Text("Error: \(err)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.failure)
                            .textSelection(.enabled)
                    }
                }

                HStack(spacing: 8) {
                    Button("Reveal Adapter") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tp.adapterPath)])
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button("Open Full Log File") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: resolvedLogPath))
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button(showFullLogs ? "Hide Full Logs" : "Show Full Logs") {
                        showFullLogs.toggle()
                        if showFullLogs {
                            fullLogText = LocalTrainingProgressDTO.readFullLog(path: resolvedLogPath)
                        }
                    }
                    .buttonStyle(QuietButtonStyle())

                    if showFullLogs {
                        Button("Refresh Logs") {
                            fullLogText = LocalTrainingProgressDTO.readFullLog(path: resolvedLogPath)
                        }
                        .buttonStyle(QuietButtonStyle())

                        Button("Copy Logs") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(fullLogText, forType: .string)
                            trainNotice = "Copied full training logs to clipboard"
                        }
                        .buttonStyle(QuietButtonStyle())
                    }

                    Button("Copy Summary") {
                        let summary = """
                        Status: \(badgeText)
                        Target: \(tp.target)
                        Model: \(tp.model)
                        Dataset: \(tp.dataset)
                        Adapter Output: \(tp.adapterPath) (\(adapterSizeStr))
                        Loops: \(loopLabel) | Steps: \(tp.currentStep)/\(tp.totalSteps) (\(String(format: "%.1f%%", tp.percent)))
                        Train Loss: \(tp.trainLoss.map { String(format: "%.4f", $0) } ?? "—") | Best Val Loss: \(tp.bestValLoss.map { String(format: "%.4f", $0) } ?? "—")
                        Elapsed: \(LocalTrainingProgressDTO.formatDuration(tp.elapsedSeconds)) | Exit Code: \(tp.exitCode ?? 0)
                        Full Log: \(resolvedLogPath)
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(summary, forType: .string)
                        trainNotice = "Copied training summary to clipboard"
                    }
                    .buttonStyle(QuietButtonStyle())
                }

                if showFullLogs {
                    ScrollView {
                        Text(fullLogText.isEmpty ? LocalTrainingProgressDTO.readFullLog(path: resolvedLogPath) : fullLogText)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(minHeight: 160, maxHeight: 320)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                } else if let tail = tp.logTail, !tail.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(tail.suffix(6).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                }
            }
        }
    }

    private func liveDownloadCard(_ prog: DatasetDownloadProgressDTO) -> some View {
        SectionCard(title: "Currently Downloading Dataset", subtitle: "\(prog.source) · \(prog.file)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    StatusPill(text: prog.status.uppercased(), color: Theme.vizCyan, symbol: "arrow.down.circle.fill")
                    if prog.totalFiles > 0 {
                        Text("File \(prog.fileIndex) of \(prog.totalFiles)")
                            .font(.system(size: 12.5, design: .monospaced))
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
                    ProgressView().progressViewStyle(.linear)
                }
                HStack(spacing: 14) {
                    Text("Downloaded: \(ByteCountFormatter.string(fromByteCount: prog.downloadedBytes, countStyle: .file))")
                    if prog.totalBytes > 0 {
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
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            WorkspaceHeroHeader(
                title: "Training Studio",
                subtitle: "Pick or download a dataset, train locally on Apple Silicon MLX or cloud GPU, and watch live step/loss/ETA progress",
                symbol: "slider.horizontal.3",
                colors: [Theme.vizPurple, Theme.vizRose],
                badge: isLocalTrainingRunning ? "Training Live" : (resource.isCloudRunner ? resource.shortBadge : (resource == .thisMac ? (runtimeAvailable ? "MLX LM Ready" : "Review Only") : resource.shortBadge))
            ) {
                HStack(spacing: 8) {
                    Button(showMonitor ? "Hide Progress Monitor" : "Show Progress Monitor") {
                        showMonitor.toggle()
                    }
                    .buttonStyle(QuietButtonStyle())
                    if let tp = trainProgress, isLocalTrainingRunning {
                        Button("Stop Training") { stopLocalTraining(tp) }
                            .buttonStyle(QuietButtonStyle())
                    } else if resource == .thisMac {
                        Button("Start Training (MLX)") { startLocalMLXTraining() }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(
                                !runtimeAvailable
                                || isLocalTrainingRunning
                                || selectedModelBlockedOnMac
                                || baseModel.trimmingCharacters(in: .whitespaces).isEmpty
                                || datasetPath.trimmingCharacters(in: .whitespaces).isEmpty
                                || datasetLooksLikeURL
                            )
                    } else if resource.isKaggle {
                        Button("Open Kaggle Monitor…") { showKaggle = true }
                            .buttonStyle(GoldButtonStyle())
                    } else if resource.isColab {
                        Button("Open Colab Compute…") { showColab = true }
                            .buttonStyle(GoldButtonStyle())
                    }
                }
            }
            VisualPipelineStrip(
                title: "Fine-Tuning Pipeline (\(resource.shortBadge))",
                nodes: [
                    PipelineNodeItem(title: "Dataset", subtitle: datasetPath.isEmpty ? "Pick / Download" : "Ready", symbol: "doc.text.magnifyingglass", color: Theme.vizBlue, active: !datasetPath.isEmpty),
                    PipelineNodeItem(title: "Split & SHA-256", subtitle: "\(split)% / \(100 - split)%", symbol: "number.circle.fill", color: Theme.vizCyan, active: !datasetHash.isEmpty),
                    PipelineNodeItem(title: "\(preset.title) Config", subtitle: "\(trainSteps) steps", symbol: "doc.badge.gearshape", color: Theme.vizPurple, active: !baseModel.isEmpty),
                    PipelineNodeItem(title: "Execute", subtitle: isLocalTrainingRunning ? "Running" : resource.shortBadge, symbol: resource.symbol, color: Theme.vizRose, active: isLocalTrainingRunning || runtimeAvailable)
                ]
            )
        }
    }

    // MARK: - Goal & Resource

    private var goalCard: some View {
        SectionCard(title: "What do you want to train?", subtitle: "Templates, not guaranteed behavior") {
            Picker("Goal", selection: $goal) {
                ForEach(["Personal assistant", "Coding specialist", "Domain expert",
                         "Structured output", "Multilingual", "Classification / extraction",
                         "Custom"], id: \.self) { Text($0).tag($0) }
            }
            Text("Fine-tuning is best for style, format and task behavior. Use Knowledge for changing factual data.")
                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
        }
    }

    private var resourceCard: some View {
        SectionCard(title: "Training resource", subtitle: "Choose local Apple Silicon MLX, managed Kaggle GPU/CPU, Google Colab GPU/CPU, or ModelScope") {
            HStack(spacing: 10) {
                Picker("Resource", selection: $resource) {
                    ForEach(TrainingResource.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                Spacer(minLength: 8)
                if resource.isKaggle {
                    Button("Open Kaggle Compute…") { showKaggle = true }
                        .buttonStyle(GoldButtonStyle())
                } else if resource.isColab {
                    Button("Open Colab Compute…") { showColab = true }
                        .buttonStyle(GoldButtonStyle())
                }
            }

            HStack(spacing: 8) {
                StatusPill(text: resource.hardwareLabel, color: resource.pillColor, symbol: resource.symbol)
                Text(resourceStatusMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(resourceStatusColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Hugging Face Account

    private var huggingFaceAccountCard: some View {
        SectionCard(
            title: "Hugging Face Account",
            subtitle: "Stored in macOS Keychain · Read-only download auth · push_to_hub disabled · never logged"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StatusPill(
                        text: hfConnected
                            ? (hfUsername.map { "Connected · \($0)" } ?? "Connected · Keychain")
                            : "Not Connected",
                        color: hfConnected ? Theme.success : Theme.textSecondary,
                        symbol: hfConnected ? "checkmark.seal.fill" : "person.crop.circle.badge.questionmark"
                    )
                    if let msg = hfStatusMessage, !msg.isEmpty {
                        Text(PluginKeychainStore.redactSecrets(msg))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.success)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Get Token on HF") {
                        if let url = URL(string: "https://huggingface.co/settings/tokens") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(QuietButtonStyle())
                }

                HStack(spacing: 8) {
                    SecureField("Paste Hugging Face Read Token (hf_...)", text: $hfTokenInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, design: .monospaced))

                    Button(hfVerifying ? "Connecting…" : "Connect Hugging Face") {
                        Task { await connectHuggingFaceAccount() }
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(hfVerifying || hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if hfConnected {
                        Button(hfVerifying ? "Checking…" : "Verify") {
                            Task { await verifyHuggingFaceAccount() }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(hfVerifying)

                        Button("Disconnect") {
                            disconnectHuggingFaceAccount()
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(hfVerifying)
                    }
                }

                if let err = hfError, !err.isEmpty {
                    Text(PluginKeychainStore.redactSecrets(err))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.failure)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @MainActor
    private func connectHuggingFaceAccount() async {
        let token = hfTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        hfVerifying = true
        hfError = nil
        hfStatusMessage = nil
        defer { hfVerifying = false }

        let check = await HuggingFaceAuthStore.verifyToken(token)
        guard check.ok else {
            hfError = check.message
            return
        }
        do {
            try HuggingFaceAuthStore.saveToken(token)
            hfTokenInput = ""
            hfConnected = true
            hfUsername = check.username
            if let name = check.username {
                UserDefaults.standard.set(name, forKey: Self.hfUsernameCacheKey)
            }
            hfStatusMessage = "Saved to macOS Keychain (read-only download auth)"
        } catch {
            hfError = PluginKeychainStore.redactSecrets(error.localizedDescription)
        }
    }

    @MainActor
    private func verifyHuggingFaceAccount() async {
        guard let token = HuggingFaceAuthStore.retrieveToken(), !token.isEmpty else {
            hfConnected = false
            hfUsername = nil
            UserDefaults.standard.removeObject(forKey: Self.hfUsernameCacheKey)
            hfError = "No Hugging Face token stored in Keychain."
            return
        }
        hfVerifying = true
        hfError = nil
        defer { hfVerifying = false }
        let check = await HuggingFaceAuthStore.verifyToken(token)
        if check.ok {
            hfConnected = true
            hfUsername = check.username
            if let name = check.username {
                UserDefaults.standard.set(name, forKey: Self.hfUsernameCacheKey)
            }
            hfStatusMessage = check.message
        } else {
            hfError = check.message
        }
    }

    @MainActor
    private func disconnectHuggingFaceAccount() {
        hfError = nil
        hfStatusMessage = nil
        do {
            try HuggingFaceAuthStore.disconnect()
            hfConnected = false
            hfUsername = nil
            UserDefaults.standard.removeObject(forKey: Self.hfUsernameCacheKey)
            hfTokenInput = ""
            hfStatusMessage = "Removed Hugging Face token from Keychain"
        } catch {
            hfError = PluginKeychainStore.redactSecrets(error.localizedDescription)
        }
    }

    private var resourceStatusMessage: String {
        switch resource {
        case .thisMac:
            if !runtimeAvailable { return "Local engine missing: mlx_lm is not installed." }
            return localMLXModels.isEmpty
                ? "MLX LM runtime installed. Pick a local MLX model folder or mlx-community repo to train."
                : "MLX LM runtime ready · \(localMLXModels.count) local trainable MLX model(s) detected on this Mac."
        case .kaggleGPU:
            return kaggleCliAvailable
                ? "Kaggle managed batch ready (2× T4 16 GB FP16 · Unsloth 4-bit QLoRA) with canonical telemetry import."
                : "Kaggle CLI not detected in candidate/environments/kaggle; open Kaggle Compute to connect."
        case .kaggleCPU:
            return kaggleCliAvailable
                ? "Kaggle 4 vCPU batch runner ready for dataset preprocessing, validation & smoke tests."
                : "Kaggle CLI not detected in candidate/environments/kaggle; open Kaggle Compute to connect."
        case .colabGPU:
            return "Google Colab GPU runtime (T4 / L4 / A100) via Colab CLI & browser MCP notebook pairing."
        case .colabCPU:
            return "Google Colab CPU session via Colab CLI & browser MCP for lightweight prep and evaluation."
        case .modelScopeGPU, .modelScopeCPU:
            return "Remote manual workflow only; GPU instance is stopped and unauthorized."
        }
    }

    private var resourceStatusColor: Color {
        switch resource {
        case .kaggleGPU, .kaggleCPU: return kaggleCliAvailable ? Theme.success : Theme.warning
        case .colabGPU, .colabCPU: return Theme.vizCyan
        case .thisMac: return runtimeAvailable ? Theme.success : Theme.failure
        case .modelScopeGPU, .modelScopeCPU: return Theme.warning
        }
    }

    private var preflightCard: some View {
        SectionCard(
            title: "Execute Training",
            subtitle: resource == .thisMac
                ? "Run MLX LoRA directly on this Mac with live step, loss, and time-remaining tracking"
                : (resource.isCloudRunner
                    ? "Cloud compute runner available via explicit authorization"
                    : "Remote manual workflow — validate dataset and build a manifest below")
        ) {
            if resource.isKaggle {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        Label(kaggleCliAvailable ? "Kaggle CLI: installed" : "Kaggle CLI: not found",
                              systemImage: kaggleCliAvailable ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(kaggleCliAvailable ? Theme.success : Theme.warning)
                        Label(!baseModel.isEmpty ? "Model: \(baseModel.hasPrefix("/") ? URL(fileURLWithPath: baseModel).lastPathComponent : baseModel)" : "Model: not selected",
                              systemImage: !baseModel.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle(!baseModel.isEmpty ? Theme.success : Theme.warning)
                        Label(!datasetPath.isEmpty ? "Dataset: Ready" : "Dataset: pick or download",
                              systemImage: !datasetPath.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle(!datasetPath.isEmpty ? Theme.success : Theme.warning)
                    }
                    .font(.system(size: 13))
                    HStack(spacing: 14) {
                        Stepper("Loops: \(trainLoops)", value: $trainLoops, in: 1...20)
                            .font(.system(size: 13))
                        Stepper("Steps / Loop: \(trainSteps)", value: $trainSteps, in: 5...2000, step: 5)
                            .font(.system(size: 13))
                        Spacer()
                        Text("Total: \(trainLoops * trainSteps) steps")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.vizCyan)
                    }
                    HStack(spacing: 8) {
                        Button(resource == .kaggleGPU ? "Start Training on Kaggle GPU (\(trainLoops) loop\(trainLoops == 1 ? "" : "s") · \(trainLoops * trainSteps) steps)…" : "Start Kaggle CPU Run…") {
                            showKaggle = true
                        }
                        .buttonStyle(GoldButtonStyle())
                        Text("Opens Kaggle Compute with your selected model, folder/dataset, loops & steps.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    }
                }
            } else if resource.isColab {
                Label("Compute target: \(resource.title)", systemImage: "checkmark.circle")
                Label("Colab CLI & MCP bridge: available (requires Google login / browser pairing)", systemImage: "checkmark.circle")
                Label("Dataset validation: automatic on import", systemImage: "checkmark.circle")
                HStack(spacing: 8) {
                    Button(resource == .colabGPU ? "Launch Colab GPU Runner…" : "Launch Colab CPU Runner…") {
                        showColab = true
                    }
                    .buttonStyle(GoldButtonStyle())
                    Text("Opens Google Colab Compute to pair a notebook or submit a managed CLI session.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                }
            } else if resource == .thisMac {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Label(runtimeAvailable ? "Engine: MLX LM Ready" : "Engine: not installed",
                              systemImage: runtimeAvailable ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(runtimeAvailable ? Theme.success : Theme.failure)
                        Label(!baseModel.isEmpty ? "Model: \(URL(fileURLWithPath: baseModel).lastPathComponent)" : "Model: not selected",
                              systemImage: !baseModel.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle(!baseModel.isEmpty ? Theme.success : Theme.warning)
                        Label(!datasetPath.isEmpty && !datasetLooksLikeURL ? "Dataset: Ready" : "Dataset: pick or download",
                              systemImage: (!datasetPath.isEmpty && !datasetLooksLikeURL) ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle((!datasetPath.isEmpty && !datasetLooksLikeURL) ? Theme.success : Theme.warning)
                    }
                    .font(.system(size: 13))

                    HStack(spacing: 14) {
                        Stepper("Loops: \(trainLoops)", value: $trainLoops, in: 1...20)
                            .font(.system(size: 13))
                        Stepper("Steps / Loop: \(trainSteps)", value: $trainSteps, in: 10...5000, step: 10)
                            .font(.system(size: 13))
                        Picker("LR", selection: $learningRate) {
                            ForEach(["5e-6", "1e-5", "2e-5", "5e-5", "1e-4"], id: \.self) { lr in
                                Text(lr).tag(lr)
                            }
                        }
                        .frame(maxWidth: 130)
                        .font(.system(size: 13))
                        Stepper("Save Every: \(saveEvery)", value: $saveEvery, in: 10...1000, step: 10)
                            .font(.system(size: 13))
                    }

                    HStack(spacing: 14) {
                        Stepper("Batch: \(batchSize)", value: $batchSize, in: 1...8)
                            .font(.system(size: 13))
                        Stepper("LoRA Layers: \(loraLayers)", value: $loraLayers, in: 2...32, step: 2)
                            .font(.system(size: 13))
                        Stepper("Max Rows: \(maxRows == 0 ? "All" : "\(maxRows)")", value: $maxRows, in: 0...100000, step: 1000)
                            .font(.system(size: 13))
                        Spacer()
                        Text("Total: \(trainLoops * trainSteps) steps")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.vizCyan)
                    }

                    HStack(spacing: 10) {
                        Button(isLocalTrainingRunning ? "Training Running…" : "Start Training on Mac GPU (\(trainLoops) loop\(trainLoops == 1 ? "" : "s") · \(trainLoops * trainSteps) steps)") {
                            startLocalMLXTraining()
                        }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(
                            !runtimeAvailable
                            || isLocalTrainingRunning
                            || selectedModelBlockedOnMac
                            || baseModel.trimmingCharacters(in: .whitespaces).isEmpty
                            || datasetPath.trimmingCharacters(in: .whitespaces).isEmpty
                            || datasetLooksLikeURL
                        )

                        if let tp = trainProgress, isLocalTrainingRunning {
                            Button("Stop Training") { stopLocalTraining(tp) }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }

                    if datasetLooksLikeURL {
                        Text("Click 'Download' in the Dataset card above first so the dataset is saved locally before starting training.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.warning)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Compute target: \(resource.title)", systemImage: "cloud")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.warning)
                    Text("ModelScope remote execution is manual-only in this release. Validate your dataset above and use Build Manifest below to export a reviewed training manifest.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Local MLX Training Launcher

    private func startLocalMLXTraining() {
        prepareError = nil
        trainNotice = nil
        let model = baseModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let ds = datasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if adapterPath.trimmingCharacters(in: .whitespaces).isEmpty {
            let stamp = Int(Date().timeIntervalSince1970)
            adapterPath = StudioPaths.trainingRoot.appendingPathComponent("adapters/mlx_run_\(stamp)").path
        }
        let runner = StudioPaths.scriptsRoot.appendingPathComponent("local_mlx_train_runner.py").path
        let pyExec = resolvedTrainingPythonPath ?? "/usr/bin/python3"
        let outAdapter = adapterPath
        let loops = trainLoops
        let steps = trainSteps
        let lr = learningRate
        let se = saveEvery
        let bs = batchSize
        let layers = loraLayers
        let sp = Double(split) / 100.0
        let sd = seed
        let mr = maxRows
        let fineTuneType = (preset == .smallSFT) ? "full" : "lora"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pyExec)
        var childEnv = ProcessInfo.processInfo.environment
        childEnv["AI_STUDIO_ROOT"] = StudioPaths.dataRoot.path
        childEnv["AI_STUDIO_TRAIN_PYTHON"] = pyExec
        childEnv["HF_HUB_DISABLE_TELEMETRY"] = "1"
        childEnv["WANDB_DISABLED"] = "true"
        childEnv["DO_NOT_TRACK"] = "1"
        if let hfToken = HuggingFaceAuthStore.retrieveToken(), !hfToken.isEmpty {
            childEnv["HF_TOKEN"] = hfToken
        }
        proc.environment = childEnv
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.arguments = [
            runner,
            "--model", model,
            "--dataset", ds,
            "--adapter-path", outAdapter,
            "--fine-tune-type", fineTuneType,
            "--max-seq-length", "1024",
            "--loops", String(loops),
            "--iters", String(steps),
            "--lr", lr,
            "--save-every", String(se),
            "--batch-size", String(bs),
            "--lora-layers", String(layers),
            "--split", String(sp),
            "--seed", String(sd),
            "--max-rows", String(mr),
        ]
        proc.terminationHandler = { finished in
            let status = finished.terminationStatus
            guard status != 0 else { return }
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Task { @MainActor in
                let latest = LocalTrainingProgressDTO.readCurrent()
                if latest == nil || latest?.active == false {
                    let snippet = errText.isEmpty ? "exit code \(status)" : PluginKeychainStore.redactSecrets(String(errText.suffix(400)))
                    prepareError = "Local MLX trainer exited early: \(snippet)"
                    trainNotice = nil
                }
            }
        }
        do {
            try proc.run()
            trainNotice = "Started MLX \(fineTuneType.uppercased()) training on Apple Silicon Metal GPU (\(loops) loop\(loops == 1 ? "" : "s") × \(steps) steps = \(loops * steps) total)"
        } catch {
            prepareError = "Failed to launch local MLX trainer: \(PluginKeychainStore.redactSecrets(error.localizedDescription))"
        }
    }

    private func stopLocalTraining(_ tp: LocalTrainingProgressDTO) {
        if let cpid = tp.childPid, cpid > 0 {
            _ = Darwin.kill(cpid, SIGTERM)
        }
        if let pid = tp.pid, pid > 0 {
            _ = Darwin.kill(pid, SIGTERM)
        }
        let progressURL = StudioPaths.logsRoot.appendingPathComponent("training_progress.json")
        if let data = try? Data(contentsOf: progressURL),
           var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            obj["active"] = false
            obj["status"] = "stopped"
            obj["stage"] = "Stopped by user"
            if let updated = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]) {
                try? updated.write(to: progressURL, options: .atomic)
            }
        }
        trainProgress = LocalTrainingProgressDTO.readCurrent()
        trainNotice = "Stopped training process"
    }

    // MARK: - Dataset Helpers

    private func setAutoAdapterPath(_ suggested: String) {
        let trimmed = adapterPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == autoAdapterPath {
            adapterPath = suggested
            autoAdapterPath = suggested
        }
    }

    private func loadRegisteredDatasets() async {
        if let env = try? await NextGenClient.shared.decode(DatasetSummaryEnvelope.self, command: "dataset-summary") {
            let candidates = env.datasets.filter { ($0.localCachePath?.isEmpty == false) || $0.sourceType == "local_file" || $0.sourceType == "local_dir" }
            var bestByKey: [String: DatasetRecord] = [:]
            var order: [String] = []
            for ds in candidates {
                let rawKey = (ds.localCachePath?.isEmpty == false ? ds.localCachePath! : ds.sourceUri)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if let existing = bestByKey[rawKey] {
                    if ds.totalRows > existing.totalRows {
                        bestByKey[rawKey] = ds
                    }
                } else {
                    order.append(rawKey)
                    bestByKey[rawKey] = ds
                }
            }
            registeredDatasets = order.compactMap { bestByKey[$0] }
        }
    }

    private func downloadDatasetInline() async {
        let raw = datasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        downloadingDataset = true
        prepareError = nil
        defer { downloadingDataset = false }
        let destRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads/AIStudio-Datasets").path
        do {
            let res = try await NextGenClient.shared.decode(
                DatasetActionResult.self,
                command: "dataset-download",
                payload: ["source": raw, "dest_root": destRoot],
                timeout: 3600
            )
            if !res.ok {
                prepareError = res.error ?? "Dataset download failed."
                return
            }
            if let local = res.localPath {
                datasetPath = local
                await loadRegisteredDatasets()
                if let match = registeredDatasets.first(where: { $0.localCachePath == local }) {
                    datasetHash = match.contentSha256
                }
                setAutoAdapterPath(StudioPaths.trainingRoot.appendingPathComponent("adapters/" + URL(fileURLWithPath: local).lastPathComponent).path)
            }
        } catch {
            prepareError = error.localizedDescription
        }
    }

    private nonisolated static func runPythonOffMain(_ args: [String]) async -> (code: Int32, stdout: Data, stderr: String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                var env = ProcessInfo.processInfo.environment
                env["PYTHONDONTWRITEBYTECODE"] = "1"
                process.environment = env
                process.arguments = ["-B"] + args
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                do {
                    try process.run()
                    final class DataBox: @unchecked Sendable { var data = Data() }
                    let errBox = DataBox()
                    let grp = DispatchGroup()
                    grp.enter()
                    DispatchQueue.global(qos: .utility).async {
                        errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        grp.leave()
                    }
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    grp.wait()
                    process.waitUntilExit()
                    continuation.resume(returning: (process.terminationStatus, outData, String(data: errBox.data, encoding: .utf8) ?? ""))
                } catch {
                    continuation.resume(returning: (-1, Data(), error.localizedDescription))
                }
            }
        }
    }

    @MainActor private func prepareDataset(_ path: String) async {
        preparing = true
        defer { preparing = false }
        prepareError = nil
        let script = StudioPaths.scriptsRoot.appendingPathComponent("training_dataset.py")
        let args = ["-I", script.path, "prepare", "--path", path,
                    "--split", String(Double(100 - split) / 100.0),
                    "--seed", String(seed)]
        let result = await Self.runPythonOffMain(args)
        guard result.code == 0,
              let obj = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any],
              let dataset = obj["dataset"] as? [String: Any] else {
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            prepareError = detail.isEmpty ? "Dataset validation failed." : detail
            return
        }
        datasetStats = dataset
        datasetHash = dataset["sha256"] as? String ?? ""
        datasetPath = dataset["train_path"] as? String ?? datasetPath
        let suggested = StudioPaths.trainingRoot.appendingPathComponent("adapters")
            .appendingPathComponent((dataset["dataset_id"] as? String) ?? "adapter")
            .path
        setAutoAdapterPath(suggested)
    }

    // MARK: - Base Model

    private func refreshLocalModels() {
        let root = studioRoot
        Task {
            let scanned = await Task.detached(priority: .userInitiated) {
                Self.scanLocalModels(studioRoot: root)
            }.value
            discoveredLocalModels = scanned
            await state.refresh(full: false)
        }
    }

    private var baseModelCard: some View {
        SectionCard(
            title: "Base Model",
            subtitle: "Detected \(localMLXModels.count) local MLX (trainable) · \(localGGUFModels.count) local GGUF on disk · \(state.models.filter { ($0.type ?? "").lowercased() != "embeddings" }.count) LM Studio"
        ) {
            HStack(spacing: 8) {
                TextField("e.g. ExternalModels/LLM/Gemma-4-E4B-IT-MLX-4bit or mlx-community/...", text: $baseModel)
                    .font(.system(size: 13))
                Menu {
                    if !localMLXModels.isEmpty {
                        Section("Local Trainable MLX Models (\(localMLXModels.count) · Ready on Mac)") {
                            ForEach(localMLXModels) { entry in
                                Button {
                                    baseModel = entry.path
                                } label: {
                                    let label = "\(entry.name) · MLX (\(entry.source))"
                                    if baseModel == entry.path {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        }
                    }
                    if !localGGUFModels.isEmpty {
                        Section("Local GGUF Models on Disk (\(localGGUFModels.count) · Inference Only)") {
                            ForEach(localGGUFModels) { entry in
                                Button {
                                    baseModel = entry.path
                                } label: {
                                    let label = "\(entry.name) · GGUF (\(entry.source))"
                                    if baseModel == entry.path {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        }
                    }
                    let installed = state.models.filter { ($0.type ?? "").lowercased() != "embeddings" }
                    if !installed.isEmpty {
                        Section("LM Studio Live API Models (\(installed.count))") {
                            ForEach(installed) { m in
                                Button {
                                    baseModel = m.id
                                } label: {
                                    let badge = m.isLoaded ? " · loaded" : ""
                                    let quant = m.quantization.map { " (\($0))" } ?? ""
                                    if baseModel == m.id {
                                        Label("\(m.id)\(quant)\(badge)", systemImage: "checkmark")
                                    } else {
                                        Text("\(m.id)\(quant)\(badge)")
                                    }
                                }
                            }
                        }
                    }
                    Section("Recommended for \(resource.shortBadge)") {
                        ForEach(resource.recommendedBaseModels, id: \.self) { modelID in
                            Button {
                                baseModel = modelID
                            } label: {
                                if baseModel == modelID {
                                    Label(modelID, systemImage: "checkmark")
                                } else {
                                    Text(modelID)
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        refreshLocalModels()
                    } label: {
                        Label("Refresh Local Models", systemImage: "arrow.clockwise")
                    }
                    Button {
                        pickLocalModelCheckpoint()
                    } label: {
                        Label("Browse Local Folder / File…", systemImage: "folder")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Choose…")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                .fixedSize()
            }

            if !discoveredLocalModels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Local:")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        ForEach(discoveredLocalModels) { entry in
                            let selected = baseModel == entry.path
                            Button {
                                baseModel = entry.path
                            } label: {
                                Text("\(entry.name) · \(entry.format)")
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(selected ? Theme.accent.opacity(0.18) : Theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? Theme.accent : (entry.trainableOnMac ? Theme.vizGreen.opacity(0.6) : Theme.separator)))
                                    .foregroundStyle(selected ? Theme.accent : Theme.textPrimary)
                            }
                            .buttonStyle(.plain)
                            .help("\(entry.source) · \(entry.path)")
                        }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("\(resource.shortBadge) Presets:")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(resource.recommendedBaseModels, id: \.self) { modelID in
                        let selected = baseModel == modelID
                        Button {
                            baseModel = modelID
                        } label: {
                            Text(modelID.components(separatedBy: "/").last ?? modelID)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(selected ? Theme.accent.opacity(0.18) : Theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.separator))
                                .foregroundStyle(selected ? Theme.accent : Theme.textPrimary)
                        }
                        .buttonStyle(.plain)
                        .help(modelID)
                    }
                }
            }

            if resource == .thisMac && selectedModelIsMappableHeretic9B {
                Text("Exact Heretic 9B detected — AI Studio will convert nurdich/Qwen3.8-9B-Distill-uncensored-heretic once into a private local 4-bit MLX checkpoint and train on Apple Silicon Metal GPU with gradient checkpointing (your original GGUF is never modified).")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.vizCyan)
                    .fixedSize(horizontal: false, vertical: true)
            } else if resource == .thisMac && selectedModelIsGGUF {
                Text("GGUF files are inference-only and cannot be fine-tuned directly with Apple Silicon MLX LoRA. Pick a local MLX model (green border), select nurdich/Qwen3.8-9B-Distill-uncensored-heretic, or switch to Kaggle GPU.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else if resource.isCloudRunner && (baseModel.hasPrefix("/") || baseModel.hasPrefix("~")) {
                HStack(spacing: 8) {
                    Text("Cloud runners cannot read local Mac paths. Pick a green HF Repo chip above, paste an org/repo ID, or train locally on Mac.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    if !selectedModelIsGGUF {
                        Button("Switch to This Mac (MLX)") { resource = .thisMac }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
            }

            HStack(spacing: 8) {
                Text("Revision").font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                TextField("main", text: $revision)
                    .font(.system(size: 13))
                    .frame(maxWidth: 220, alignment: .leading)
                Spacer()
                Text("A tag, branch or commit hash.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @MainActor
    private func pickLocalModelCheckpoint() {
        let panel = NSOpenPanel()
        panel.title = "Choose Base Model Folder or Checkpoint"
        panel.prompt = "Select Model"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        let extLLM = StudioPaths.externalModelsRoot.appendingPathComponent("LLM")
        if FileManager.default.fileExists(atPath: extLLM.path) {
            panel.directoryURL = extLLM
        }
        if panel.runModal() == .OK, let url = panel.url {
            baseModel = url.path
        }
    }

    // MARK: - Dataset

    @MainActor
    private func pickDatasetFileOrFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Dataset File or Full Folder of Datasets"
        panel.prompt = "Select"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        let defaultDir = URL(fileURLWithPath: NSHomeDirectory() + "/AppData/Datasets")
        if FileManager.default.fileExists(atPath: defaultDir.path) {
            panel.directoryURL = defaultDir
        }
        if panel.runModal() == .OK, let url = panel.url {
            datasetPath = url.path
            repairReport = nil
            setAutoAdapterPath(StudioPaths.trainingRoot.appendingPathComponent("adapters/" + url.lastPathComponent).path)
        }
    }

    @MainActor
    private func repairAndAuditDataset() async {
        let ds = datasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ds.isEmpty, !datasetLooksLikeURL else { return }
        repairingDataset = true
        prepareError = nil
        trainNotice = nil
        defer { repairingDataset = false }

        let runner = StudioPaths.scriptsRoot.appendingPathComponent("local_mlx_train_runner.py").path
        let pyExec = resolvedTrainingPythonPath ?? "/usr/bin/python3"
        let dataRootPath = StudioPaths.dataRoot.path
        let args = [
            runner,
            "--dataset", ds,
            "--batch-size", String(batchSize),
            "--split", String(Double(split) / 100.0),
            "--seed", String(seed),
            "--max-rows", String(maxRows),
            "--repair-only",
        ]
        let result: (code: Int32, stdout: Data, stderr: String) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: pyExec)
                var env = ProcessInfo.processInfo.environment
                env["AI_STUDIO_ROOT"] = dataRootPath
                env["PYTHONDONTWRITEBYTECODE"] = "1"
                process.environment = env
                process.arguments = args
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                do {
                    try process.run()
                    final class DataBox: @unchecked Sendable { var data = Data() }
                    let errBox = DataBox()
                    let grp = DispatchGroup()
                    grp.enter()
                    DispatchQueue.global(qos: .utility).async {
                        errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        grp.leave()
                    }
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    grp.wait()
                    process.waitUntilExit()
                    continuation.resume(returning: (process.terminationStatus, outData, String(data: errBox.data, encoding: .utf8) ?? ""))
                } catch {
                    continuation.resume(returning: (-1, Data(), error.localizedDescription))
                }
            }
        }

        guard result.code == 0,
              let obj = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any],
              (obj["ok"] as? Bool) == true else {
            let errText = (try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any])?["error"] as? String
            let detail = errText ?? result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            prepareError = detail.isEmpty ? "Dataset repair & audit failed." : detail
            return
        }

        repairReport = obj
        if let h = obj["sha256"] as? String, !h.isEmpty {
            datasetHash = h
        }
        let used = obj["files_used"] as? Int ?? 0
        let rows = obj["rows_loaded"] as? Int ?? 0
        let fixed = obj["rows_repaired"] as? Int ?? 0
        trainNotice = "Repaired & audited \(used) dataset file(s): \(rows) rows ready (\(fixed) normalized/repaired)"
    }

    private var datasetCard: some View {
        SectionCard(title: "Dataset", subtitle: "Pick a single file, an entire folder of datasets (recursive), or a Hugging Face / Kaggle link — then repair & audit") {
            HStack(spacing: 8) {
                TextField("Local dataset file, full folder of datasets, or HF/Kaggle URL", text: $datasetPath)
                    .font(.system(size: 13))

                if datasetLooksLikeURL {
                    Button(downloadingDataset ? "Downloading…" : "Download") {
                        Task { await downloadDatasetInline() }
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(downloadingDataset)
                }

                Menu {
                    if registeredDatasets.isEmpty {
                        Text("No downloaded datasets in Dataset Lab yet")
                    } else {
                        Section("Downloaded in Dataset Lab (\(registeredDatasets.count))") {
                            ForEach(registeredDatasets) { ds in
                                Button {
                                    let p = ds.localCachePath ?? ds.sourceUri
                                    datasetPath = p
                                    datasetHash = ds.contentSha256
                                    repairReport = nil
                                    setAutoAdapterPath(StudioPaths.trainingRoot.appendingPathComponent("adapters/" + ds.datasetId).path)
                                } label: {
                                    let sizeStr = ds.totalBytes > 0 ? " · \(ByteCountFormatter.string(fromByteCount: Int64(ds.totalBytes), countStyle: .file))" : ""
                                    Text("\(ds.name) (\(ds.totalRows) rows\(sizeStr))")
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        Task { await loadRegisteredDatasets() }
                    } label: {
                        Label("Refresh Dataset Lab List", systemImage: "arrow.clockwise")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Dataset Lab")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                .fixedSize()

                Button("Choose Folder / File…") { pickDatasetFileOrFolder() }
                    .buttonStyle(QuietButtonStyle())

                Button(repairingDataset ? "Repairing…" : "Repair & Audit") {
                    Task { await repairAndAuditDataset() }
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(repairingDataset || datasetPath.trimmingCharacters(in: .whitespaces).isEmpty || datasetLooksLikeURL)
            }
            if !registeredDatasets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Downloaded:")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        ForEach(registeredDatasets) { ds in
                            let p = ds.localCachePath ?? ds.sourceUri
                            let selected = datasetPath == p
                            Button {
                                datasetPath = p
                                datasetHash = ds.contentSha256
                                repairReport = nil
                                setAutoAdapterPath(StudioPaths.trainingRoot.appendingPathComponent("adapters/" + ds.datasetId).path)
                            } label: {
                                let shortName = ds.name.components(separatedBy: "/").last ?? ds.name
                                Text("\(shortName) (\(ds.totalRows) rows)")
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(selected ? Theme.accent.opacity(0.18) : Theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.separator))
                                    .foregroundStyle(selected ? Theme.accent : Theme.textPrimary)
                            }
                            .buttonStyle(.plain)
                            .help(p)
                        }
                    }
                }
            }
            if preparing || repairingDataset {
                Text(repairingDataset ? "Scanning folder, repairing broken lines & deduplicating…" : "Validating dataset…")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.vizCyan)
            }
            if let rep = repairReport {
                VStack(alignment: .leading, spacing: 6) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        Metric(label: "Files Used", value: "\(rep["files_used"] as? Int ?? 0) / \(rep["files_scanned"] as? Int ?? 0)",
                               detail: "recursive folder scan")
                        Metric(label: "Rows Ready", value: "\(rep["rows_loaded"] as? Int ?? 0)",
                               detail: "\(rep["train_rows"] as? Int ?? 0) train / \(rep["valid_rows"] as? Int ?? 0) valid")
                        Metric(label: "Repaired", value: "\(rep["rows_repaired"] as? Int ?? 0)",
                               detail: "schema & syntax fixed")
                        Metric(label: "Cleaned", value: "\(rep["rows_deduped"] as? Int ?? 0) dedup",
                               detail: "\(rep["rows_skipped"] as? Int ?? 0) corrupt skipped")
                    }
                    if let rDir = rep["repaired_dir"] as? String, !rDir.isEmpty {
                        HStack(spacing: 8) {
                            Text("Repaired copy: \(rDir)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Theme.success)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Reveal Repaired") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: rDir)])
                            }
                            .buttonStyle(QuietButtonStyle())
                        }
                    }
                }
            } else if let stats = datasetStats {
                HStack(spacing: 12) {
                    Metric(label: "Rows", value: "\(stats["rows"] as? Int ?? 0)",
                           detail: "\(stats["valid_rows"] as? Int ?? 0) valid")
                    Metric(label: "Train", value: "\(stats["train_rows"] as? Int ?? 0)",
                           detail: "\(stats["eval_rows"] as? Int ?? 0) held out")
                    Metric(label: "Duplicates", value: "\(stats["duplicate_rows"] as? Int ?? 0)",
                           detail: "removed from split")
                    Metric(label: "Schema", value: "\(stats["schema"] as? String ?? "—")",
                           detail: "auto-detected")
                }
            }
            HStack(spacing: 8) {
                Text("SHA-256").font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Hash recorded in the manifest", text: $datasetHash)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(maxWidth: 320, alignment: .leading)
                Spacer()
                if datasetHash.isEmpty {
                    Button("Paste from clipboard") {
                        datasetHash = (NSPasteboard.general.string(forType: .string) ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    .buttonStyle(QuietButtonStyle())
                } else {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(datasetHash, forType: .string)
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    // MARK: - Preset

    private var presetCard: some View {
        SectionCard(title: "Preset", subtitle: "Training strategy and sampling") {
            Picker("Preset", selection: $preset) {
                ForEach(TrainingPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(preset.detail)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Text("Split").font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                Slider(value: $split.toDouble, in: 50...100, step: 1)
                    .frame(width: 180)
                Text("\(split)% train / \(100 - split)% eval")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Stepper("Seed \(seed)", value: $seed, in: 0...999_999)
                    .font(.system(size: 12.5))
            }
        }
    }

    // MARK: - Estimates

    private var estimatesCard: some View {
        SectionCard(title: "Estimates", subtitle: "Rough planning figures, not measurements") {
            HStack(spacing: 12) {
                Metric(label: "Peak memory", value: "\(estimatedMemoryGb) GB",
                       detail: "\(preset.shortName) · \(baseModel.isEmpty ? "no base model" : URL(fileURLWithPath: baseModel).lastPathComponent)")
                Metric(label: "Adapter storage", value: "\(estimatedStorageMb) MB",
                       detail: "Checkpoint size on disk")
                Metric(label: "Train rows", value: "\(estimatedRows)",
                       detail: "\(split)% of the dataset")
            }
        }
    }

    // MARK: - Manifest

    private var manifestCard: some View {
        SectionCard(title: "Manifest", subtitle: "Validated by the reviewed training workflow builder") {
            TextField("Adapter output path", text: $adapterPath)
                .font(.system(size: 13))
            HStack(spacing: 8) {
                Button("Build Manifest") { Task { await buildManifest() } }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(!validationErrors.isEmpty)
                Button("Copy JSON") {
                    guard let builtManifest else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(builtManifest, forType: .string)
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(builtManifest == nil)
                Spacer()
                if let builtAt {
                    Text("Built \(builtAt.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if !validationErrors.isEmpty {
                Text("To enable Build Manifest: \(validationErrors.joined(separator: " · "))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let builtManifest {
                Text(builtManifest)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
            } else if validationErrors.isEmpty {
                Text("All required manifest fields are valid. Click Build Manifest to generate.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Derived state

    private var validationErrors: [String] {
        var errors: [String] = []
        if baseModel.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Base model is required")
        }
        if revision.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Revision is required")
        }
        if datasetPath.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Dataset path is required")
        }
        if datasetHash.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Dataset hash is required (pick from Dataset Lab or click Repair & Audit)")
        } else if datasetHash.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) == nil {
            errors.append("Dataset hash must be 64 hex characters")
        }
        if adapterPath.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Adapter output path is required")
        }
        return errors
    }

    private var estimatedMemoryGb: Int {
        let lower = baseModel.lowercased()
        let is4Bit = lower.contains("4bit") || lower.contains("4-bit") || lower.contains("q4") || preset == .qlora
        let billions: Double = {
            if let regex = try? NSRegularExpression(pattern: "(?:^|[^0-9])([0-9]+(?:\\.[0-9]+)?)b(?:[^a-z0-9]|$)"),
               let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
               let range = Range(match.range(at: 1), in: lower),
               let val = Double(lower[range]) {
                return val
            }
            if lower.contains("e4b") { return 4.0 }
            if lower.contains("e2b") { return 2.0 }
            return 7.0
        }()
        switch preset {
        case .smallSFT:
            return max(8, Int((billions * 4.0 + 4.0).rounded()))
        case .qlora:
            return max(4, Int((billions * 0.75 + 2.5).rounded()))
        case .lora:
            let factor = is4Bit ? 0.85 : 2.1
            return max(4, Int((billions * factor + 2.5).rounded()))
        }
    }

    private var estimatedStorageMb: Int { preset.estimatedStorageMb }

    private var estimatedRows: Int {
        if let real = repairReport?["train_rows"] as? Int, real > 0 { return real }
        if let real = datasetStats?["train_rows"] as? Int, real > 0 { return real }
        guard !datasetPath.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        let cap = maxRows > 0 ? min(maxRows, 1_000) : 1_000
        return cap * split / 100
    }

    private static func manifestSafeModelID(_ raw: String) -> (modelID: String, localPathNote: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocal = trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.contains(" ")
        guard isLocal else { return (trimmed, nil) }
        let leaf = URL(fileURLWithPath: trimmed).lastPathComponent
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        let cleaned = String(leaf.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
            .trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
        let safeLeaf = cleaned.isEmpty ? "model" : cleaned
        return ("local/\(safeLeaf)", trimmed)
    }

    @MainActor
    private func buildManifest() async {
        prepareError = nil
        let tool = StudioPaths.scriptsRoot.appendingPathComponent("training_workflow.py")
        let validationSplit = Double(100 - split) / 100.0
        let normalized = Self.manifestSafeModelID(baseModel)
        var args = [
            "-I", tool.path, "build",
            "--base-model", normalized.modelID,
            "--revision", revision,
            "--dataset", datasetPath,
            "--dataset-hash", datasetHash,
            "--validation-split", String(validationSplit),
            "--preset", preset.rawValue,
            "--seed", String(seed),
            "--memory-estimate-mb", String(estimatedMemoryGb * 1024),
            "--expected-storage-mb", String(estimatedStorageMb),
            "--adapter-path", adapterPath,
            "--base-licence", "apache-2.0",
            "--dataset-licence", "cc-by-4.0",
            "--note", "target_resource=\(resource.rawValue)",
        ]
        if let localPath = normalized.localPathNote {
            args.append(contentsOf: ["--note", "local_model_path=\(localPath)"])
        }
        let result = await Self.runPythonOffMain(args)
        guard result.code == 0,
              let text = String(data: result.stdout, encoding: .utf8), !text.isEmpty else {
            builtManifest = nil
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            prepareError = detail.isEmpty ? "Manifest build failed." : detail
            return
        }
        builtManifest = text
        builtAt = Date()
    }
}

// MARK: - Resource

private enum TrainingResource: String, CaseIterable, Identifiable, Hashable {
    case thisMac = "this_mac"
    case kaggleGPU = "kaggle_gpu"
    case kaggleCPU = "kaggle_cpu"
    case colabGPU = "colab_gpu"
    case colabCPU = "colab_cpu"
    case modelScopeGPU = "modelscope_gpu"
    case modelScopeCPU = "modelscope_cpu"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisMac: return "This Mac (MLX LM)"
        case .kaggleGPU: return "Kaggle GPU (2× T4 · Unsloth)"
        case .kaggleCPU: return "Kaggle CPU (4 vCPU)"
        case .colabGPU: return "Google Colab GPU (T4 / L4 / A100)"
        case .colabCPU: return "Google Colab CPU (preparation)"
        case .modelScopeGPU: return "ModelScope GPU"
        case .modelScopeCPU: return "ModelScope CPU (preparation)"
        }
    }

    var shortBadge: String {
        switch self {
        case .thisMac: return "This Mac"
        case .kaggleGPU: return "Kaggle GPU"
        case .kaggleCPU: return "Kaggle CPU"
        case .colabGPU: return "Colab GPU"
        case .colabCPU: return "Colab CPU"
        case .modelScopeGPU: return "ModelScope GPU"
        case .modelScopeCPU: return "ModelScope CPU"
        }
    }

    var hardwareLabel: String {
        switch self {
        case .thisMac: return "Apple Silicon · MLX"
        case .kaggleGPU: return "2× T4 16 GB · FP16"
        case .kaggleCPU: return "4 vCPU · Batch"
        case .colabGPU: return "Colab GPU · CLI / MCP"
        case .colabCPU: return "Colab CPU · CLI / MCP"
        case .modelScopeGPU: return "Manual · Stopped"
        case .modelScopeCPU: return "Manual · Prep"
        }
    }

    var symbol: String {
        switch self {
        case .thisMac: return "laptopcomputer"
        case .kaggleGPU, .kaggleCPU: return "server.rack"
        case .colabGPU, .colabCPU: return "bolt.horizontal.circle"
        case .modelScopeGPU, .modelScopeCPU: return "cloud"
        }
    }

    var pillColor: Color {
        switch self {
        case .thisMac: return Theme.vizPurple
        case .kaggleGPU, .kaggleCPU: return Theme.vizGreen
        case .colabGPU, .colabCPU: return Theme.vizCyan
        case .modelScopeGPU, .modelScopeCPU: return Theme.warning
        }
    }

    var isKaggle: Bool { self == .kaggleGPU || self == .kaggleCPU }
    var isColab: Bool { self == .colabGPU || self == .colabCPU }
    var isCloudRunner: Bool { isKaggle || isColab }

    var recommendedBaseModels: [String] {
        switch self {
        case .kaggleGPU, .colabGPU:
            return [
                "nurdich/Qwen3.8-9B-Distill-uncensored-heretic",
                "unsloth/gemma-4-E4B-it-unsloth-bnb-4bit",
                "unsloth/Qwen3.5-9B-unsloth-bnb-4bit",
                "unsloth/Qwen3-8B-unsloth-bnb-4bit",
                "unsloth/Qwen2.5-Coder-7B-Instruct-bnb-4bit",
            ]
        case .kaggleCPU, .colabCPU:
            return [
                "LiquidAI/LFM2.5-1.2B-Instruct",
                "Qwen/Qwen3-1.7B",
                "Qwen/Qwen2.5-0.5B-Instruct",
            ]
        case .thisMac:
            return [
                "nurdich/Qwen3.8-9B-Distill-uncensored-heretic",
                "mlx-community/gemma-4-e4b-it-4bit",
                "mlx-community/Qwen3.5-9B-4bit",
                "mlx-community/Qwen3-8B-4bit",
                "mlx-community/LFM2.5-1.2B-Instruct-4bit",
            ]
        case .modelScopeGPU, .modelScopeCPU:
            return [
                "Qwen/Qwen3.5-9B",
                "Qwen/Qwen3-8B",
                "Qwen/Qwen2.5-Coder-7B-Instruct",
            ]
        }
    }

    var footerNote: String {
        switch self {
        case .kaggleGPU, .kaggleCPU:
            return "Kaggle runs execute via explicit authorization in Kaggle Compute with SHA-256 dataset verification and telemetry import into registry/studio.db."
        case .colabGPU, .colabCPU:
            return "Google Colab sessions run via Google Colab Compute (official Colab CLI or browser MCP notebook pairing)."
        case .thisMac:
            return "Local MLX LoRA runs directly on Apple Silicon and streams live step, loss, speed, memory, and ETA progress."
        case .modelScopeGPU, .modelScopeCPU:
            return "This form validates datasets and builds declarative manifests for remote manual execution."
        }
    }
}

// MARK: - Preset

private enum TrainingPreset: String, CaseIterable, Identifiable, Hashable {
    case lora
    case qlora
    case smallSFT = "small_sft"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lora: return "LoRA"
        case .qlora: return "QLoRA"
        case .smallSFT: return "Small SFT"
        }
    }

    var shortName: String { title }

    var detail: String {
        switch self {
        case .lora:
            return "Low-rank adaptation on a quantised or full-precision base. The usual starting point."
        case .qlora:
            return "LoRA on a 4-bit quantised base. Lowest memory, slightly slower per step."
        case .smallSFT:
            return "Full-parameter supervised fine-tuning on a small model. Highest memory and storage."
        }
    }

    var estimatedMemoryGb: Int {
        switch self {
        case .lora: return 24
        case .qlora: return 12
        case .smallSFT: return 64
        }
    }

    var estimatedStorageMb: Int {
        switch self {
        case .lora: return 220
        case .qlora: return 160
        case .smallSFT: return 4_096
        }
    }
}

private extension Binding where Value == Int {
    /// A `Binding<Double>` view over an integer state, for `Slider`.
    var toDouble: Binding<Double> {
        Binding<Double>(
            get: { Double(self.wrappedValue) },
            set: { self.wrappedValue = Int($0) }
        )
    }
}

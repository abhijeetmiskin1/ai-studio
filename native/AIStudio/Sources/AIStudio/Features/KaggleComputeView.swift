import AppKit
import SwiftUI

// MARK: - Explicit 4-Mode Model Selection & Feasibility Gating

enum KaggleModelSelectionMode: String, CaseIterable, Identifiable {
    case recommendedHeretic = "Recommended Heretic Checkpoints"
    case customHF = "Custom Hugging Face Model ID"
    case unslothPresets = "Unsloth Presets"
    case localMapping = "Local GGUF / MLX Model Mapping"

    var id: String { rawValue }
}

struct KaggleResolvedCheckpoint: Equatable {
    let repo: String
    let architecture: String
    let precision: String
    let lineage: String
    let shardingMode: String
    let requiresFeasibilityProbe: Bool
}

struct KaggleModelSelectionState: Equatable {
    static let heretic9BRepo = "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"
    static let heretic9BLineage = "Qwen/Qwen3.5-9B -> nurdich/Qwen3.8-9B-Distill-uncensored-heretic"

    static let ggufOnlyPublishers: Set<String> = [
        "mradermacher", "bartowski", "thebloke", "lmstudio-community",
        "quantfactory", "ggml-org", "mlx-community",
    ]

    static let recommendedHereticModels: [(label: String, id: String)] = [
        ("Qwen3.8-9B Heretic (nurdich Safetensors)", heretic9BRepo),
    ]

    static let unslothPresetModels: [(label: String, id: String)] = [
        ("Gemma 4 E4B IT (4-bit Unsloth)", "unsloth/gemma-4-E4B-it-unsloth-bnb-4bit"),
        ("Qwen 3.5 9B (4-bit Unsloth)", "unsloth/Qwen3.5-9B-unsloth-bnb-4bit"),
        ("Qwen3-8B (4-bit Unsloth)", "unsloth/Qwen3-8B-unsloth-bnb-4bit"),
        ("Qwen2.5-7B-Instruct (4-bit)", "unsloth/Qwen2.5-7B-Instruct-bnb-4bit"),
        ("Qwen2.5-Coder-7B-Instruct (4-bit)", "unsloth/Qwen2.5-Coder-7B-Instruct-bnb-4bit"),
        ("Gemma-2-9B-IT (4-bit)", "unsloth/gemma-2-9b-it-bnb-4bit"),
        ("Llama-3.1-8B-Instruct (4-bit)", "unsloth/Llama-3.1-8B-Instruct-bnb-4bit"),
        ("Qwen2.5-3B-Instruct (4-bit)", "unsloth/Qwen2.5-3B-Instruct-bnb-4bit"),
        ("Llama-3.2-1B-Instruct (4-bit)", "unsloth/Llama-3.2-1B-Instruct-bnb-4bit"),
        ("Qwen2.5-0.5B-Instruct (4-bit)", "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit"),
    ]

    var mode: KaggleModelSelectionMode
    var selectedHereticCheckpoint: String
    var selectedUnslothPreset: String
    var customHFModelID: String
    var localModelPath: String

    /// Exact upstream Safetensors mapping for known local GGUF/MLX checkpoints.
    /// Never silently falls back to an Unsloth preset or ordinary Qwen/Qwen3.5-9B.
    static func exactUpstreamSafetensors(forLocalPath raw: String) -> String? {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !low.isEmpty else { return nil }
        if low.contains("qwen3.8-9b-distill-uncensored-heretic")
            || (low.contains("heretic") && low.contains("9b")) {
            return heretic9BRepo
        }
        return nil
    }

    static func isValidHFRepoFormat(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~") else { return false }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        for part in parts {
            guard !part.isEmpty, part.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        }
        return true
    }

    static func validationError(for id: String, mode: KaggleModelSelectionMode, localPath: String = "") -> String? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .localMapping && trimmed.isEmpty {
            let lp = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if lp.isEmpty {
                return "Select a local GGUF/MLX model path to map to its exact upstream Safetensors repo."
            }
            return "No verified upstream Safetensors mapping found for '\(lp)'. Switch to 'Custom Hugging Face Model ID' and enter the exact Safetensors org/repo (never silently replaced)."
        }
        if trimmed.isEmpty {
            return "Enter a Hugging Face org/repo ID (e.g. \(heretic9BRepo))."
        }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            return "'\(trimmed)' is a local Mac path, not a Hugging Face org/repo ID."
        }
        if !isValidHFRepoFormat(trimmed) {
            return "'\(trimmed)' is not a valid Hugging Face 'org/repo' identifier."
        }
        let low = trimmed.lowercased()
        let org = trimmed.split(separator: "/").first.map { String($0).lowercased() } ?? ""
        if ggufOnlyPublishers.contains(org) || low.hasSuffix(".gguf") || low.hasSuffix("-gguf") || low.contains("-mlx-") {
            return "'\(trimmed)' is a GGUF/MLX-only repository that lacks Safetensors weights for Kaggle training. Use the exact upstream Safetensors checkpoint (e.g. \(heretic9BRepo))."
        }
        return nil
    }

    var activeHFModelID: String {
        switch mode {
        case .recommendedHeretic:
            return selectedHereticCheckpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        case .customHF:
            return customHFModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        case .unslothPresets:
            return selectedUnslothPreset.trimmingCharacters(in: .whitespacesAndNewlines)
        case .localMapping:
            return Self.exactUpstreamSafetensors(forLocalPath: localModelPath) ?? ""
        }
    }

    var validationError: String? {
        Self.validationError(for: activeHFModelID, mode: mode, localPath: localModelPath)
    }

    var resolvedCheckpoint: KaggleResolvedCheckpoint {
        let id = activeHFModelID
        let low = id.lowercased()
        let isHeretic = (id == Self.heretic9BRepo) || (low.contains("heretic") && low.contains("qwen"))
        let isUnsloth = Self.unslothPresetModels.contains(where: { $0.id == id }) || (low.hasPrefix("unsloth/") && low.contains("4bit"))

        if isHeretic {
            return KaggleResolvedCheckpoint(
                repo: id,
                architecture: "qwen35 (Gated DeltaNet + Attention, 9B, transformers >= 5)",
                precision: "BF16 Safetensors -> FP16 cast on T4 (SM 7.5, no native BF16)",
                lineage: Self.heretic9BLineage,
                shardingMode: "2× T4 parameter-sharded (device_map=balanced, NOT DDP)",
                requiresFeasibilityProbe: true
            )
        } else if isUnsloth {
            return KaggleResolvedCheckpoint(
                repo: id,
                architecture: "Unsloth 4-bit QLoRA (bnb-4bit)",
                precision: "4-bit NF4 weights + FP16 compute (T4 SM 7.5)",
                lineage: id,
                shardingMode: "Single T4 GPU (CUDA_VISIBLE_DEVICES=0)",
                requiresFeasibilityProbe: false
            )
        } else {
            return KaggleResolvedCheckpoint(
                repo: id.isEmpty ? "Unresolved" : id,
                architecture: "Custom HF Safetensors (verified by 2× T4 probe)",
                precision: "Safetensors -> FP16 on T4 (SM 7.5)",
                lineage: id.isEmpty ? "None" : "Custom HF checkpoint: \(id)",
                shardingMode: "2× T4 parameter-sharded probe required before full training",
                requiresFeasibilityProbe: true
            )
        }
    }

    func canStartFullTraining(passedFeasibilityRepos: Set<String>) -> Bool {
        guard validationError == nil else { return false }
        let meta = resolvedCheckpoint
        if meta.requiresFeasibilityProbe {
            return passedFeasibilityRepos.contains(activeHFModelID)
        }
        return true
    }

    mutating func selectHereticCheckpoint(_ id: String = heretic9BRepo) {
        selectedHereticCheckpoint = id
        mode = .recommendedHeretic
    }

    mutating func setCustomHFModelID(_ id: String) {
        customHFModelID = id
        mode = .customHF
    }

    mutating func selectUnslothPreset(_ id: String) {
        selectedUnslothPreset = id
        mode = .unslothPresets
    }

    func save(to defaults: UserDefaults = .standard, keyPrefix: String = "kaggle.modelSelection.") {
        defaults.set(mode.rawValue, forKey: keyPrefix + "mode")
        defaults.set(selectedHereticCheckpoint, forKey: keyPrefix + "heretic")
        defaults.set(selectedUnslothPreset, forKey: keyPrefix + "unsloth")
        defaults.set(customHFModelID, forKey: keyPrefix + "customHF")
        defaults.set(localModelPath, forKey: keyPrefix + "localPath")
    }

    static func load(
        from defaults: UserDefaults = .standard,
        keyPrefix: String = "kaggle.modelSelection.",
        initialBaseModel: String = ""
    ) -> KaggleModelSelectionState {
        let savedModeRaw = defaults.string(forKey: keyPrefix + "mode")
        let savedHeretic = defaults.string(forKey: keyPrefix + "heretic") ?? heretic9BRepo
        let savedUnsloth = defaults.string(forKey: keyPrefix + "unsloth") ?? "unsloth/Qwen3-8B-unsloth-bnb-4bit"
        let savedCustom = defaults.string(forKey: keyPrefix + "customHF") ?? ""
        let savedLocal = defaults.string(forKey: keyPrefix + "localPath") ?? ""

        let trimmedInit = initialBaseModel.trimmingCharacters(in: .whitespacesAndNewlines)

        // If the user explicitly saved a custom HF model ID in customHF mode, preserve it.
        if let savedModeRaw, let savedMode = KaggleModelSelectionMode(rawValue: savedModeRaw) {
            if savedMode == .customHF && !savedCustom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return KaggleModelSelectionState(
                    mode: .customHF,
                    selectedHereticCheckpoint: savedHeretic,
                    selectedUnslothPreset: savedUnsloth,
                    customHFModelID: savedCustom,
                    localModelPath: trimmedInit.isEmpty ? savedLocal : trimmedInit
                )
            }
            if savedMode == .recommendedHeretic {
                return KaggleModelSelectionState(
                    mode: .recommendedHeretic,
                    selectedHereticCheckpoint: savedHeretic,
                    selectedUnslothPreset: savedUnsloth,
                    customHFModelID: savedCustom,
                    localModelPath: trimmedInit.isEmpty ? savedLocal : trimmedInit
                )
            }
        }

        // Route initialBaseModel without ever silently substituting Qwen3-8B or Qwen/Qwen3.5-9B.
        if !trimmedInit.isEmpty {
            if trimmedInit == heretic9BRepo {
                return KaggleModelSelectionState(
                    mode: .recommendedHeretic,
                    selectedHereticCheckpoint: heretic9BRepo,
                    selectedUnslothPreset: savedUnsloth,
                    customHFModelID: savedCustom,
                    localModelPath: savedLocal
                )
            }
            if let mapped = exactUpstreamSafetensors(forLocalPath: trimmedInit) {
                return KaggleModelSelectionState(
                    mode: .localMapping,
                    selectedHereticCheckpoint: mapped,
                    selectedUnslothPreset: savedUnsloth,
                    customHFModelID: savedCustom,
                    localModelPath: trimmedInit
                )
            }
            if unslothPresetModels.contains(where: { $0.id == trimmedInit }) {
                return KaggleModelSelectionState(
                    mode: .unslothPresets,
                    selectedHereticCheckpoint: savedHeretic,
                    selectedUnslothPreset: trimmedInit,
                    customHFModelID: savedCustom,
                    localModelPath: savedLocal
                )
            }
            if isValidHFRepoFormat(trimmedInit) && validationError(for: trimmedInit, mode: .customHF) == nil {
                return KaggleModelSelectionState(
                    mode: .customHF,
                    selectedHereticCheckpoint: savedHeretic,
                    selectedUnslothPreset: savedUnsloth,
                    customHFModelID: trimmedInit,
                    localModelPath: savedLocal
                )
            }
            // Local/GGUF path with no exact upstream mapping: keep in localMapping so exact error is shown (zero silent fallback).
            return KaggleModelSelectionState(
                mode: .localMapping,
                selectedHereticCheckpoint: savedHeretic,
                selectedUnslothPreset: savedUnsloth,
                customHFModelID: savedCustom,
                localModelPath: trimmedInit
            )
        }

        // Default to Recommended Heretic 9B (never silently fall back to Qwen3-8B).
        return KaggleModelSelectionState(
            mode: .recommendedHeretic,
            selectedHereticCheckpoint: savedHeretic,
            selectedUnslothPreset: savedUnsloth,
            customHFModelID: savedCustom,
            localModelPath: savedLocal
        )
    }

    static func loadPassedFeasibilityRepos(studioRoot: String) -> Set<String> {
        let candidates = [
            studioRoot + "/kaggle/feasibility_passed.json",
            studioRoot + "/candidate/kaggle/feasibility_passed.json",
        ]
        guard let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }),
              let data = FileManager.default.contents(atPath: path),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var passed = Set<String>()
        for (repo, val) in dict {
            if let entry = val as? [String: Any], (entry["passed"] as? Bool) == true {
                passed.insert(repo)
            }
        }
        return passed
    }
}

struct KagglePrivacyCheckItem: Equatable, Identifiable {
    let key: String
    let label: String
    let status: String
    let detail: String
    var id: String { key }
    var isVerifiedPrivate: Bool { status == "private_verified" }
}

struct KagglePrivacyAuditState: Equatable {
    var gatePassed: Bool
    var auditedAt: String
    var checks: [KagglePrivacyCheckItem]
    var blockers: [String]

    static let orderedKeys: [(key: String, label: String)] = [
        ("notebook_visibility", "Notebook Visibility"),
        ("dataset_visibility", "Dataset Visibility"),
        ("training_output_visibility", "Training Output Visibility"),
        ("checkpoint_visibility", "Checkpoint Visibility"),
        ("adapter_visibility", "Adapter Visibility"),
        ("exported_model_visibility", "Exported Model Visibility"),
        ("credential_scan_status", "Credential Scan Status"),
        ("external_upload_status", "External Upload Status"),
    ]

    static var unverified: KagglePrivacyAuditState {
        KagglePrivacyAuditState(
            gatePassed: false,
            auditedAt: "",
            checks: orderedKeys.map {
                KagglePrivacyCheckItem(key: $0.key, label: $0.label, status: "unverified", detail: "Not yet verified")
            },
            blockers: ["Privacy audit has not completed yet. Click 'Verify Privacy' before launching training."]
        )
    }

    static func parse(from obj: [String: Any]) -> KagglePrivacyAuditState {
        let checksDict = (obj["checks"] as? [String: Any]) ?? [:]
        let items: [KagglePrivacyCheckItem] = orderedKeys.map { pair in
            let entry = (checksDict[pair.key] as? [String: Any]) ?? [:]
            let st = (entry["status"] as? String) ?? "unverified"
            let det = (entry["detail"] as? String) ?? "Not verified"
            return KagglePrivacyCheckItem(key: pair.key, label: pair.label, status: st, detail: det)
        }
        let blockers = (obj["blockers"] as? [String]) ?? []
        let rawGate = (obj["gate_passed"] as? Bool) ?? false
        let allPrivate = items.allSatisfy { $0.isVerifiedPrivate }
        return KagglePrivacyAuditState(
            gatePassed: rawGate && allPrivate && blockers.isEmpty,
            auditedAt: (obj["audited_at"] as? String) ?? "",
            checks: items,
            blockers: blockers
        )
    }
}

/// Native Kaggle managed-batch compute (GPU T4 x2 + Unsloth training + full-folder datasets + loops + logs).
struct KaggleComputeView: View {
    let initialBaseModel: String
    let initialDatasetPath: String
    let initialDatasetHash: String
    let initialSteps: Int
    let initialLoops: Int
    let initialLearningRate: String
    let initialSaveEvery: Int
    let initialBatchSize: Int
    let initialMaxRows: Int
    let initialAccelerator: String

    @Environment(\.dismiss) private var dismiss
    @State private var authenticated = false
    @State private var username: String?
    @State private var quotaText: String?
    @State private var accelerator: String
    @State private var timeout = 1200
    @State private var modelState: KaggleModelSelectionState
    @State private var passedFeasibilityRepos: Set<String> = []
    @State private var privacyAudit: KagglePrivacyAuditState = .unverified
    @State private var auditingPrivacy = false
    @State private var loops: Int
    @State private var maxSteps: Int
    @State private var learningRate: String
    @State private var saveEvery: Int
    @State private var batchSize: Int
    @State private var gradAccum: Int = 16
    @State private var loraR: Int = 16
    @State private var loraAlpha: Int = 32
    @State private var loraDropout: Double = 0.05
    @State private var maxSeqLength: Int = 1024
    @State private var seed: Int = 42
    @State private var maxRows: Int
    @State private var selectedDatasetID = ""
    @State private var localDatasetPath: String
    @State private var datasets: [(id: String, label: String, localPath: String, sha256: String)] = []
    @State private var repairingDataset = false
    @State private var repairReport: [String: Any]?
    @State private var confirmGPU = false
    @State private var confirmFeasibility = false
    @State private var confirmUnsloth = false
    @State private var history: [KaggleJob] = []
    @State private var job: KaggleJob?
    @State private var result: [String: JSONValue]?
    @State private var status = ""
    @State private var logs = ""
    @State private var showFullLogs = false
    @State private var telemetryNote = ""
    @State private var downloadedOutputDir: String?
    @State private var pollingTask: Task<Void, Never>?
    @State private var busy = false
    @State private var checkingAuth = false
    @State private var isHistoricalJob = false
    @State private var error: String?
    @State private var jobStartedAt: Date?
    @State private var currentLoop: Int = 1
    @State private var currentStep: Int = 0
    @State private var currentStage: String = "Queued on Kaggle"
    @State private var lastLoss: Double?

    private var studioRoot: String {
        NSHomeDirectory() + "/AppData/Ai studio"
    }

    private var baseModel: String {
        modelState.activeHFModelID
    }

    private var totalSteps: Int {
        max(1, loops * maxSteps)
    }

    private var modelBlockReason: String? {
        modelState.validationError
    }

    private var resolvedCheckpoint: KaggleResolvedCheckpoint {
        modelState.resolvedCheckpoint
    }

    private var isFeasibilitySatisfied: Bool {
        modelState.canStartFullTraining(passedFeasibilityRepos: passedFeasibilityRepos)
    }

    init(
        initialBaseModel: String = "",
        initialDatasetPath: String = "",
        initialDatasetHash: String = "",
        initialSteps: Int = 50,
        initialLoops: Int = 1,
        initialLearningRate: String = "2e-4",
        initialSaveEvery: Int = 50,
        initialBatchSize: Int = 2,
        initialMaxRows: Int = 2000,
        initialAccelerator: String = "NvidiaTeslaT4"
    ) {
        self.initialBaseModel = initialBaseModel
        self.initialDatasetPath = initialDatasetPath
        self.initialDatasetHash = initialDatasetHash
        self.initialSteps = initialSteps
        self.initialLoops = initialLoops
        self.initialLearningRate = initialLearningRate
        self.initialSaveEvery = initialSaveEvery
        self.initialBatchSize = initialBatchSize
        self.initialMaxRows = initialMaxRows
        self.initialAccelerator = initialAccelerator
        _modelState = State(initialValue: KaggleModelSelectionState.load(initialBaseModel: initialBaseModel))
        _maxSteps = State(initialValue: max(5, min(2000, initialSteps)))
        _loops = State(initialValue: max(1, min(20, initialLoops)))
        let validLRs = ["5e-5", "1e-4", "2e-4", "5e-4"]
        _learningRate = State(initialValue: validLRs.contains(initialLearningRate) ? initialLearningRate : "2e-4")
        _saveEvery = State(initialValue: max(10, min(500, initialSaveEvery)))
        _batchSize = State(initialValue: max(1, min(4, initialBatchSize)))
        _maxRows = State(initialValue: max(0, min(5000, initialMaxRows)))
        _localDatasetPath = State(initialValue: initialDatasetPath)
        _accelerator = State(initialValue: initialAccelerator)
    }

    private var selectedDatasetLabel: String {
        if !selectedDatasetID.isEmpty, let ds = datasets.first(where: { $0.id == selectedDatasetID }) {
            return ds.label
        }
        let lp = localDatasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lp.isEmpty {
            return "Local path: \(URL(fileURLWithPath: lp).lastPathComponent) (auto-repaired & deduped)"
        }
        return "Built-in 8-row SFT smoke dataset"
    }

    private var normalizedStatus: String {
        KaggleClient.normalizeStatus(status)
    }

    private var extractedErrorSnippet: String? {
        guard !logs.isEmpty else { return nil }
        let lines = logs.components(separatedBy: .newlines)
        let hits = lines.filter { line in
            let l = line.lowercased()
            return l.contains("stage: error") || l.contains("error:") || l.contains("exception") || l.contains("traceback") || l.contains("repositorynotfound") || l.contains("404 client error") || l.contains("outofmemoryerror") || l.contains("assertionerror") || l.contains("safetensors_missing") || l.contains("fp16_overflow")
        }
        if !hits.isEmpty {
            return hits.suffix(8).joined(separator: "\n")
        }
        if normalizedStatus == "ERROR" {
            return lines.suffix(8).joined(separator: "\n")
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kaggle GPU Compute").font(.system(size: 19, weight: .bold, design: .rounded))
                        Text("Managed batch GPU T4 x2 & Unsloth training with exact HF checkpoints, 2× T4 feasibility gating, loops & logs.")
                            .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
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
                        Text(quotaText).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    }
                }


                SectionCard(title: "Accelerator, Model, Dataset & Loops", subtitle: "GPU T4 x2 provides two separate 14.74 GB usable GPUs (FP16 only, no BF16). Custom HF models are never silently replaced.") {
                    Picker("Accelerator", selection: $accelerator) {
                        Text("CPU (4 vCPU)").tag("none")
                        Text("GPU T4 x2 (2× 16 GB, FP16)").tag("NvidiaTeslaT4")
                        Text("TPU v5e-8").tag("TpuV5E8")
                    }

                    // 4 Explicit Model Selection Modes
                    Picker("Model Source", selection: $modelState.mode) {
                        ForEach(KaggleModelSelectionMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .onChange(of: modelState) { _, updated in
                        updated.save()
                    }

                    // Mode-specific controls (kept strictly separate from HF Model ID)
                    if modelState.mode == .recommendedHeretic {
                        Picker("Recommended Heretic Checkpoints", selection: $modelState.selectedHereticCheckpoint) {
                            ForEach(KaggleModelSelectionState.recommendedHereticModels, id: \.id) { m in
                                Text(m.label).tag(m.id)
                            }
                        }
                    } else if modelState.mode == .unslothPresets {
                        Picker("Unsloth Presets (4-bit QLoRA)", selection: $modelState.selectedUnslothPreset) {
                            ForEach(KaggleModelSelectionState.unslothPresetModels, id: \.id) { m in
                                Text(m.label).tag(m.id)
                            }
                        }
                    } else if modelState.mode == .localMapping {
                        HStack(spacing: 8) {
                            Text("Local GGUF / MLX").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                            TextField("Local model path or GGUF repo", text: $modelState.localModelPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5, design: .monospaced))
                        }
                    }

                    // Exact HF Model ID field (editable in Custom HF mode; displays exact resolved ID in other modes)
                    HStack(spacing: 8) {
                        Text("HF Model ID").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textSecondary)
                        if modelState.mode == .customHF {
                            TextField("org/repo (e.g. nurdich/Qwen3.8-9B-Distill-uncensored-heretic)", text: $modelState.customHFModelID)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13, design: .monospaced))
                        } else {
                            TextField(
                                "Exact Hugging Face org/repo",
                                text: Binding(
                                    get: { modelState.activeHFModelID },
                                    set: { newValue in
                                        modelState.setCustomHFModelID(newValue)
                                    }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                        }
                    }

                    // Resolved Repository, Architecture, Precision & Lineage Card
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: modelBlockReason == nil ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(modelBlockReason == nil ? Theme.vizCyan : Theme.failure)
                            Text("Resolved Checkpoint & Lineage")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if resolvedCheckpoint.requiresFeasibilityProbe {
                                let passed = passedFeasibilityRepos.contains(baseModel)
                                StatusPill(
                                    text: passed ? "2× T4 Probe Passed" : "2× T4 Probe Required",
                                    color: passed ? Theme.success : Theme.warning,
                                    symbol: passed ? "checkmark.seal.fill" : "exclamationmark.shield.fill"
                                )
                            } else {
                                StatusPill(text: "4-bit T4 Verified", color: Theme.success, symbol: "checkmark.circle.fill")
                            }
                        }
                        Text("Repository: \(resolvedCheckpoint.repo)")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textPrimary).textSelection(.enabled)
                        Text("Architecture: \(resolvedCheckpoint.architecture)")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        Text("Precision: \(resolvedCheckpoint.precision)")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        Text("Lineage: \(resolvedCheckpoint.lineage)")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        Text("Parallelism: \(resolvedCheckpoint.shardingMode)")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(8)
                    .background(Theme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))

                    if let blockReason = modelBlockReason {
                        HStack(spacing: 8) {
                            Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.failure)
                            Text(blockReason).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.failure)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                    } else if resolvedCheckpoint.requiresFeasibilityProbe && !passedFeasibilityRepos.contains(baseModel) {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.shield.fill").foregroundStyle(Theme.warning)
                            Text("Full training is gated until '\(baseModel)' passes the 2× T4 Feasibility Probe (verifies Safetensors, transformers >= 5, FP16 cast, and finite LoRA gradients).")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    // Dataset Lab OR Local File / Full Folder of Datasets
                    Picker("Dataset Lab (SHA-256 Verified)", selection: $selectedDatasetID) {
                        Text(localDatasetPath.trimmingCharacters(in: .whitespaces).isEmpty ? "Built-in 8-row SFT smoke dataset" : "Use Local Folder / File below").tag("")
                        ForEach(datasets, id: \.id) { ds in
                            Text(ds.label).tag(ds.id)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Local Folder / File").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                        TextField("Pick a single dataset file or full folder of datasets (recursive)", text: $localDatasetPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))
                            .onChange(of: localDatasetPath) { _, newVal in
                                if !newVal.trimmingCharacters(in: .whitespaces).isEmpty {
                                    selectedDatasetID = ""
                                }
                            }
                        Button("Choose Folder / File…") { pickDatasetFileOrFolder() }
                            .buttonStyle(QuietButtonStyle())
                        Button(repairingDataset ? "Repairing…" : "Repair & Audit") {
                            Task { await repairAndAuditLocalDataset() }
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(repairingDataset || localDatasetPath.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if let rep = repairReport {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            Metric(label: "Files Used", value: "\(rep["files_used"] as? Int ?? 0) / \(rep["files_scanned"] as? Int ?? 0)", detail: "recursive scan")
                            Metric(label: "Rows Ready", value: "\(rep["rows_loaded"] as? Int ?? 0)", detail: "\(rep["train_rows"] as? Int ?? 0) train / \(rep["valid_rows"] as? Int ?? 0) val")
                            Metric(label: "Repaired", value: "\(rep["rows_repaired"] as? Int ?? 0)", detail: "schema & syntax fixed")
                            Metric(label: "Cleaned", value: "\(rep["rows_deduped"] as? Int ?? 0) dedup", detail: "\(rep["rows_skipped"] as? Int ?? 0) skipped")
                        }
                    }

                    HStack(spacing: 14) {
                        Stepper("Loops: \(loops)", value: $loops, in: 1...20)
                            .font(.system(size: 13))
                        Stepper("Steps / Loop: \(maxSteps)", value: $maxSteps, in: 5...2000, step: 5)
                            .font(.system(size: 13))
                        Picker("LR", selection: $learningRate) {
                            ForEach(["5e-5", "1e-4", "2e-4", "5e-4"], id: \.self) { lr in
                                Text(lr).tag(lr)
                            }
                        }
                        .frame(maxWidth: 120)
                        .font(.system(size: 13))
                        Stepper("Timeout \(timeout) s", value: $timeout, in: 60...3600, step: 60)
                            .font(.system(size: 13))
                    }

                    HStack(spacing: 14) {
                        Stepper("Batch: \(batchSize)", value: $batchSize, in: 1...4)
                            .font(.system(size: 13))
                        Stepper("Grad Accum: \(gradAccum)", value: $gradAccum, in: 1...32)
                            .font(.system(size: 13))
                        Stepper("LoRA r: \(loraR)", value: $loraR, in: 4...32, step: 4)
                            .font(.system(size: 13))
                        Stepper("Alpha: \(loraAlpha)", value: $loraAlpha, in: 8...64, step: 8)
                            .font(.system(size: 13))
                    }

                    HStack(spacing: 14) {
                        Picker("Seq Len", selection: $maxSeqLength) {
                            Text("512").tag(512)
                            Text("1024").tag(1024)
                            Text("2048").tag(2048)
                        }
                        .frame(maxWidth: 135)
                        .font(.system(size: 13))
                        Stepper("Save Every: \(saveEvery)", value: $saveEvery, in: 10...500, step: 10)
                            .font(.system(size: 13))
                        Stepper("Seed: \(seed)", value: $seed, in: 1...9999)
                            .font(.system(size: 13))
                        Stepper("Max Rows: \(maxRows == 0 ? "Auto (5k)" : "\(maxRows)")", value: $maxRows, in: 0...5000, step: 500)
                            .font(.system(size: 13))
                        Spacer()
                        Text("Total: \(totalSteps) steps")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.vizCyan)
                    }

                    HStack(spacing: 8) {
                        Button(busy ? "Working…" : "Test CPU") { Task { await run("cpu_smoke", "none") } }
                            .buttonStyle(QuietButtonStyle()).disabled(busy)
                        Button("GPU T4 x2 Smoke") { confirmGPU = true }
                            .buttonStyle(QuietButtonStyle()).disabled(busy || accelerator == "none")
                        Button("2× T4 Feasibility Probe") { confirmFeasibility = true }
                            .buttonStyle(GoldButtonStyle()).disabled(busy || accelerator != "NvidiaTeslaT4" || modelBlockReason != nil)
                        Button("Start Training (\(loops) loop\(loops == 1 ? "" : "s") · \(totalSteps) steps)") { confirmUnsloth = true }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(busy || accelerator != "NvidiaTeslaT4" || !isFeasibilitySatisfied)
                    }
                }

                if let job {
                    let norm = normalizedStatus
                    let isProbeJob = job.jobID.contains("qwen35feasibility")
                    let isLogBlocked = logs.contains("QWEN35_FEASIBILITY_BLOCKED") || logs.contains("STAGE: error")
                    let isComplete = (norm == "COMPLETE") && !isLogBlocked
                    let isFailed = (norm == "ERROR" || norm == "TIMED_OUT") || isLogBlocked
                    let isStopped = !isFailed && (norm == "STOPPED" || norm == "CANCELLED")
                    let isRunningNow = !isComplete && !isFailed && !isStopped && (norm == "RUNNING" || norm == "QUEUED" || norm == "IDLE")
                    let effectiveTotalSteps = isProbeJob ? 1 : totalSteps
                    let doneSteps = isFailed ? 0 : (isComplete ? effectiveTotalSteps : min(currentStep, effectiveTotalSteps))
                    let remSteps = max(0, effectiveTotalSteps - doneSteps)
                    let pct = effectiveTotalSteps > 0 ? (Double(doneSteps) / Double(effectiveTotalSteps)) * 100.0 : 0.0
                    let elapsed = jobStartedAt.map { Date().timeIntervalSince($0) } ?? 0
                    let etaSec: Double? = (doneSteps > 0 && remSteps > 0 && elapsed > 0) ? (elapsed / Double(doneSteps)) * Double(remSteps) : nil
                    let expectedOutDir = downloadedOutputDir ?? (studioRoot + "/kaggle/outputs/\(job.jobID)")

                    let badgeText: String = isRunningNow
                        ? "RUNNING · \(norm)"
                        : (isComplete ? (isProbeJob ? "PROBE PASSED · COMPLETE" : "SUCCESS · COMPLETE") : (isFailed ? (isLogBlocked ? "BLOCKED · FAILED" : "FAILED · \(norm)") : "NOT RUNNING · \(norm)"))
                    let badgeColor: Color = isRunningNow
                        ? Theme.vizCyan
                        : (isComplete ? Theme.success : (isFailed ? Theme.failure : Theme.warning))
                    let badgeSymbol: String = isRunningNow
                        ? "bolt.fill"
                        : (isComplete ? "checkmark.circle.fill" : (isFailed ? "xmark.octagon.fill" : "pause.circle"))

                    let cardTitle: String = isProbeJob
                        ? (isRunningNow ? "2× T4 Feasibility Probe — RUNNING" : (isComplete ? "2× T4 Feasibility Probe — PASSED" : (isFailed ? "2× T4 Feasibility Probe — BLOCKED" : "2× T4 Feasibility Probe — \(norm)")))
                        : (isRunningNow ? "Current Training Status — RUNNING (Kaggle GPU)" : (isComplete ? "Training Complete — SUCCESS" : (isFailed ? "Training Failed — \(isLogBlocked ? "BLOCKED" : norm)" : "Current Training Status — \(norm)")))

                    SectionCard(
                        title: cardTitle,
                        subtitle: "Where: Kaggle \(job.accelerator) · Kernel: \(job.kernel)"
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                StatusPill(text: badgeText, color: badgeColor, symbol: badgeSymbol)
                                Text(currentStage)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(2)
                                Spacer()
                                Text(String(format: "%.1f%%", pct))
                                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isComplete ? Theme.success : (isFailed ? Theme.failure : Theme.vizCyan))
                            }
                            ProgressView(value: Double(doneSteps), total: Double(max(1, effectiveTotalSteps)))
                                .progressViewStyle(.linear)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                                Metric(label: "Status", value: isRunningNow ? "Running" : (isComplete ? (isProbeJob ? "Passed" : "Success") : (isFailed ? (isLogBlocked ? "Blocked" : "Failed") : "Stopped")), detail: isLogBlocked ? "PROBE_BLOCKED" : norm)
                                Metric(label: isProbeJob ? "Probe Step" : "Loop & Done", value: isProbeJob ? "\(doneSteps)/1 probe" : "L\(currentLoop)/\(loops) · \(doneSteps)/\(effectiveTotalSteps)", detail: String(format: "%.0f%% complete", pct))
                                Metric(label: "Remaining", value: isProbeJob ? (isComplete ? "Ready to train" : "Blocked") : "\(remSteps) steps", detail: isComplete ? "Finished" : (isFailed ? "Failed" : LocalTrainingProgressDTO.formatDuration(etaSec)))
                                Metric(label: "Loss / Elapsed", value: lastLoss.map { String(format: "%.4f", $0) } ?? "—", detail: "Elapsed \(LocalTrainingProgressDTO.formatDuration(elapsed))")
                            }

                            if isHistoricalJob {
                                HStack(spacing: 8) {
                                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.vizCyan)
                                    Text("Showing previous run (\(job.jobID)) from history — run a 2× T4 Feasibility Probe or Start Training above with \(baseModel).")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Theme.vizCyan)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Button("Dismiss") {
                                        pollingTask?.cancel(); pollingTask = nil
                                        self.job = nil; logs = ""; result = nil; isHistoricalJob = false
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                if !isHistoricalJob {
                                    Text("Model: \(baseModel)   ·   Dataset: \(selectedDatasetLabel)")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(2)
                                        .textSelection(.enabled)
                                }
                                Text("Completed Output Location: \(expectedOutDir)   (Adapter: studio_telemetry/adapter)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(isComplete ? Theme.success : Theme.textSecondary)
                                    .textSelection(.enabled)
                            }

                            if isFailed, let errBox = extractedErrorSnippet, !errBox.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Failure / Traceback from Kaggle Logs")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(Theme.failure)
                                    Text(errBox)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Theme.failure)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(8)
                                .background(Theme.failure.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.failure.opacity(0.4)))
                            }

                            HStack(spacing: 8) {
                                if isRunningNow {
                                    Button("Stop Training") {
                                        pollingTask?.cancel()
                                        pollingTask = nil
                                        status = "STOPPED"
                                        currentStage = "Stopped by user"
                                        Task {
                                            await KaggleClient.shared.updateStatus(job.jobID, status: "STOPPED")
                                            history = await KaggleClient.shared.history()
                                        }
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                }
                                Button("Refresh Status & Logs") { Task { await pollOnce() } }.buttonStyle(QuietButtonStyle())
                                Button(pollingTask == nil ? "Auto-Poll" : "Stop Polling") {
                                    if pollingTask != nil {
                                        pollingTask?.cancel(); pollingTask = nil
                                    } else {
                                        startPolling()
                                    }
                                }.buttonStyle(QuietButtonStyle())
                                Button("Download & Import Telemetry") { Task { await fetchAndImport() } }.buttonStyle(GoldButtonStyle())
                            }

                            HStack(spacing: 8) {
                                Button("Reveal Output") {
                                    let target = FileManager.default.fileExists(atPath: expectedOutDir)
                                        ? expectedOutDir
                                        : (studioRoot + "/kaggle/outputs")
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: target)])
                                }
                                .buttonStyle(QuietButtonStyle())

                                Button(showFullLogs ? "Hide Full Logs" : "Show Full Logs") {
                                    showFullLogs.toggle()
                                    if showFullLogs && logs.isEmpty {
                                        Task { await readLogs() }
                                    }
                                }
                                .buttonStyle(QuietButtonStyle())

                                Button("Fetch Logs") { Task { await readLogs() } }
                                    .buttonStyle(QuietButtonStyle())

                                if !logs.isEmpty {
                                    Button("Copy Logs") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(logs, forType: .string)
                                        telemetryNote = "Copied Kaggle logs to clipboard"
                                    }
                                    .buttonStyle(QuietButtonStyle())
                                }

                                Button("Copy Summary") {
                                    let summary = """
                                    Status: \(badgeText)
                                    Kernel: \(job.kernel) (\(job.accelerator))
                                    Model: \(baseModel)
                                    Dataset: \(selectedDatasetLabel)
                                    Loops: \(currentLoop)/\(loops) | Steps: \(doneSteps)/\(totalSteps) (\(String(format: "%.1f%%", pct)))
                                    Last Loss: \(lastLoss.map { String(format: "%.4f", $0) } ?? "—")
                                    Output Location: \(expectedOutDir)
                                    """
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(summary, forType: .string)
                                    telemetryNote = "Copied Kaggle training summary to clipboard"
                                }
                                .buttonStyle(QuietButtonStyle())
                            }

                            if !telemetryNote.isEmpty {
                                Text(telemetryNote).font(.system(size: 12.5)).foregroundStyle(Theme.success)
                            }

                            if showFullLogs {
                                ScrollView {
                                    Text(logs.isEmpty ? "No Kaggle logs fetched yet. Click 'Fetch Logs' or 'Refresh Status & Logs'." : logs)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Theme.textPrimary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                        .padding(8)
                                }
                                .frame(minHeight: 160, maxHeight: 320)
                                .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                            } else if !logs.isEmpty {
                                let tail = logs.components(separatedBy: .newlines).suffix(8).joined(separator: "\n")
                                Text(tail)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator))
                            }
                        }
                    }
                }

                if let result {
                    SectionCard(title: "Verified Output & GPU Hardware", subtitle: "Downloaded and matched to submitted job_id & challenge") {
                        Text(Self.pretty(result)).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                    }
                }

                if !history.isEmpty {
                    SectionCard(title: "Job History", subtitle: "Persisted across application restarts (click any row to inspect)") {
                        ForEach(history) { item in
                            let cleanState = KaggleClient.normalizeStatus(item.lastStatus ?? "QUEUED")
                            Button {
                                job = item
                                isHistoricalJob = true
                                status = cleanState
                                logs = ""
                                currentStage = "Loaded job \(item.jobID) (\(cleanState))"
                                Task { await readLogs() }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(item.jobID).font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    StatusPill(text: cleanState, color: Theme.stateColor(cleanState))
                                    Text(item.accelerator).font(.system(size: 11.5))
                                    Text(item.kernel).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 780, minHeight: 700)
        .background(Color.clear)
        .task {
            passedFeasibilityRepos = KaggleModelSelectionState.loadPassedFeasibilityRepos(studioRoot: studioRoot)
            history = await KaggleClient.shared.history()
            if job == nil, let latest = history.first {
                job = latest
                isHistoricalJob = true
                let clean = KaggleClient.normalizeStatus(latest.lastStatus ?? "QUEUED")
                status = clean
                currentStage = (clean == "RUNNING" || clean == "QUEUED") ? "Checking live Kaggle status…" : "Last status: \(clean)"
                if clean == "ERROR" || clean == "COMPLETE" {
                    await readLogs()
                }
            }
            await loadDatasets()
            await check()
        }
        .onDisappear { pollingTask?.cancel() }
        .confirmationDialog("Authorize GPU T4 x2 Smoke Test?", isPresented: $confirmGPU) {
            Button("Authorize and Submit") { Task { await submitManaged("gpu_smoke") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Submits a minimal CUDA FP16 verification script to Kaggle GPU T4 x2. Consumes a small amount of Kaggle GPU quota.") }
        .confirmationDialog("Authorize 2× T4 Feasibility Probe?", isPresented: $confirmFeasibility) {
            Button("Authorize and Run Probe") { Task { await submitManaged("qwen35_feasibility") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Runs a 2× T4 FP16 parameter-sharded load (NOT DDP), Safetensors check, transformers >= 5 & Qwen3.5 kernel check, LoRA (r=\(loraR), α=\(loraAlpha)), finite-gradient check & 1 optimizer step at seq_len=\(maxSeqLength) on \(baseModel).") }
        .confirmationDialog("Authorize Kaggle T4 Training (\(loops) loop\(loops == 1 ? "" : "s") · \(totalSteps) steps)?", isPresented: $confirmUnsloth) {
            Button("Authorize and Submit") { Task { await submitManaged("unsloth_smoke") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Submits a \(loops)-loop × \(maxSteps)-step (\(totalSteps) total) training run on Kaggle T4.\nModel: \(baseModel)\nDataset: \(selectedDatasetLabel)") }
    }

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
            localDatasetPath = url.path
            selectedDatasetID = ""
            repairReport = nil
        }
    }

    @MainActor
    private func repairAndAuditLocalDataset() async {
        let ds = localDatasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ds.isEmpty else { return }
        repairingDataset = true
        error = nil
        defer { repairingDataset = false }

        let runner = StudioPaths.scriptsRoot.appendingPathComponent("local_mlx_train_runner.py").path
        let pyCandidates = [
            StudioPaths.environmentsRoot.appendingPathComponent("training/bin/python").path,
            NSHomeDirectory() + "/AppData/Ai studio/candidate/environments/training/bin/python",
        ]
        let pyExec = pyCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? "/usr/bin/python3"
        let dataRootPath = StudioPaths.dataRoot.path
        let args = [runner, "--dataset", ds, "--max-rows", String(maxRows), "--repair-only"]
        let res: (code: Int32, stdout: Data, stderr: String) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: pyExec)
                var env = ProcessInfo.processInfo.environment
                env["AI_STUDIO_ROOT"] = dataRootPath
                env["PYTHONDONTWRITEBYTECODE"] = "1"
                p.environment = env
                p.arguments = args
                let out = Pipe(); let err = Pipe()
                p.standardOutput = out; p.standardError = err
                do {
                    try p.run()
                    final class DataBox: @unchecked Sendable { var data = Data() }
                    let errBox = DataBox()
                    let grp = DispatchGroup()
                    grp.enter()
                    DispatchQueue.global(qos: .utility).async {
                        errBox.data = err.fileHandleForReading.readDataToEndOfFile()
                        grp.leave()
                    }
                    let od = out.fileHandleForReading.readDataToEndOfFile()
                    grp.wait()
                    p.waitUntilExit()
                    continuation.resume(returning: (p.terminationStatus, od, String(data: errBox.data, encoding: .utf8) ?? ""))
                } catch {
                    continuation.resume(returning: (-1, Data(), error.localizedDescription))
                }
            }
        }

        guard res.code == 0,
              let obj = try? JSONSerialization.jsonObject(with: res.stdout) as? [String: Any],
              (obj["ok"] as? Bool) == true else {
            let errText = (try? JSONSerialization.jsonObject(with: res.stdout) as? [String: Any])?["error"] as? String
            error = errText ?? (res.stderr.isEmpty ? "Dataset repair & audit failed." : res.stderr)
            return
        }
        repairReport = obj
        let used = obj["files_used"] as? Int ?? 0
        let rows = obj["rows_loaded"] as? Int ?? 0
        telemetryNote = "Dataset repaired & ready: \(used) file(s), \(rows) rows normalized"
    }

    @MainActor private func runPrivacyAudit(liveHTTP: Bool) async {
        auditingPrivacy = true
        defer { auditingPrivacy = false }
        do {
            var payload: [String: Any] = ["check_live_anonymous_http": liveHTTP]
            let lp = localDatasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lp.isEmpty { payload["dataset_path"] = lp }
            let data = try await NextGenClient.shared.runRaw(command: "kaggle-privacy-audit", payload: payload)
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                privacyAudit = KagglePrivacyAuditState.parse(from: obj)
            }
        } catch {
            privacyAudit = .unverified
        }
    }

    @MainActor private func hardenPrivacy() async {
        auditingPrivacy = true
        defer { auditingPrivacy = false }
        do {
            var payload: [String: Any] = ["check_live_anonymous_http": true]
            let lp = localDatasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lp.isEmpty { payload["dataset_path"] = lp }
            let data = try await NextGenClient.shared.runRaw(command: "kaggle-privacy-harden", payload: payload)
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let auditObj = obj["audit"] as? [String: Any] {
                privacyAudit = KagglePrivacyAuditState.parse(from: auditObj)
                telemetryNote = "Local training artifacts hardened to 0700/0600 and original GGUF backup manifest verified."
            }
        } catch {
            self.error = error.localizedDescription
        }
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
        checkingAuth = true; defer { checkingAuth = false }
        var primaryError: String?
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
        } catch {
            primaryError = error.localizedDescription
        }
        let auth = await KaggleClient.shared.whoami()
        authenticated = auth.authenticated ?? false
        error = authenticated ? nil : (auth.error ?? primaryError)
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
                    let localPath = (d["local_cache_path"] as? String) ?? ""
                    let sha = (d["content_sha256"] as? String) ?? ""
                    return (id: id, label: "\(name) (\(rows) rows · \(mod))", localPath: localPath, sha256: sha)
                }
                if selectedDatasetID.isEmpty {
                    if !initialDatasetHash.isEmpty,
                       let match = datasets.first(where: { $0.sha256.lowercased() == initialDatasetHash.lowercased() }) {
                        selectedDatasetID = match.id
                    } else if !initialDatasetPath.isEmpty,
                              let match = datasets.first(where: { !$0.localPath.isEmpty && ($0.localPath == initialDatasetPath || initialDatasetPath.contains($0.localPath)) }) {
                        selectedDatasetID = match.id
                    }
                }
            }
        } catch {
            if self.error == nil {
                self.error = "Dataset Lab list unavailable: \(error.localizedDescription)"
            }
        }
    }

    private func inferParamsB(_ model: String) -> Double {
        let up = model.uppercased()
        if up.contains("14B") { return 14.0 }
        if up.contains("9B") { return 9.0 }
        if up.contains("8B") { return 8.0 }
        if up.contains("7B") { return 7.0 }
        if up.contains("3B") { return 3.0 }
        if up.contains("1.5B") { return 1.5 }
        if up.contains("1B") { return 1.0 }
        if up.contains("0.5B") { return 0.5 }
        return 7.0
    }

    @MainActor private func submitManaged(_ workload: String) async {
        busy = true; defer { busy = false }
        do {
            let paramsB = inferParamsB(baseModel)
            let lrDouble = Double(learningRate) ?? 2e-4
            var req: [String: Any] = [
                "workload": workload,
                "accelerator": accelerator,
                "timeout": timeout,
                "authorized_gpu": true,
                "base_model": baseModel,
                "params_b": paramsB,
                "max_steps": maxSteps,
                "loops": loops,
                "learning_rate": lrDouble,
                "save_every": saveEvery,
                "batch_size": batchSize,
                "grad_accum": gradAccum,
                "lora_r": loraR,
                "lora_alpha": loraAlpha,
                "lora_dropout": loraDropout,
                "max_seq_length": maxSeqLength,
                "lr_scheduler_type": "cosine",
                "warmup_ratio": 0.05,
                "seed": seed,
                "max_rows": maxRows == 0 ? 5000 : maxRows,
            ]
            if !selectedDatasetID.isEmpty {
                req["dataset_id"] = selectedDatasetID
            } else {
                let lp = localDatasetPath.trimmingCharacters(in: .whitespacesAndNewlines)
                if !lp.isEmpty {
                    req["dataset_path"] = lp
                }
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
            isHistoricalJob = false
            history = await KaggleClient.shared.history()
            result = nil; telemetryNote = ""; status = "QUEUED"; error = nil; logs = ""
            downloadedOutputDir = obj["output_dir"] as? String
            jobStartedAt = Date(); currentLoop = 1; currentStep = 0; currentStage = "Queued on Kaggle GPU T4"; lastLoss = nil
            startPolling()
        } catch { self.error = error.localizedDescription }
    }

    private func parseKaggleLogs(_ raw: String) {
        if raw.contains("STAGE: error") {
            currentStage = "Training crashed — inspect traceback below"
        } else if raw.contains("STAGE: training_done") || raw.contains("UNSLOTH_SMOKE_OK") || raw.contains("QWEN35_FEASIBILITY_OK") {
            currentStage = "Completed — saving outputs"
            currentStep = totalSteps
            currentLoop = loops
        } else if raw.contains("STAGE: model_loaded") {
            currentStage = "Running LoRA forward/backward on Tesla T4"
        } else if raw.contains("STAGE: unsloth_ready") {
            currentStage = "Loading base model weights"
        } else if raw.contains("STAGE: installing_unsloth") {
            currentStage = "Installing runtime dependencies"
        } else if raw.contains("STAGE: gpu_verified") {
            currentStage = "Tesla T4 GPU verified"
        }
        if let reLoop = try? NSRegularExpression(pattern: "loop=(\\d+)/(\\d+)") {
            let ns = raw as NSString
            if let last = reLoop.matches(in: raw, range: NSRange(location: 0, length: ns.length)).last, last.numberOfRanges >= 2 {
                currentLoop = Int(ns.substring(with: last.range(at: 1))) ?? currentLoop
            }
        }
        if let reStep = try? NSRegularExpression(pattern: "step=(\\d+)/(\\d+)") {
            let ns = raw as NSString
            if let last = reStep.matches(in: raw, range: NSRange(location: 0, length: ns.length)).last, last.numberOfRanges >= 2 {
                let s = Int(ns.substring(with: last.range(at: 1))) ?? currentStep
                if s >= currentStep && s <= totalSteps {
                    currentStep = s
                    currentStage = "Loop \(currentLoop)/\(loops) · Step \(s) of \(totalSteps)"
                }
            }
        } else if let reStep = try? NSRegularExpression(pattern: "(\\d+)/" + String(maxSteps)) {
            let ns = raw as NSString
            if let last = reStep.matches(in: raw, range: NSRange(location: 0, length: ns.length)).last, last.numberOfRanges >= 2 {
                let s = Int(ns.substring(with: last.range(at: 1))) ?? currentStep
                if s >= currentStep && s <= totalSteps {
                    currentStep = s
                    currentStage = "Training step \(s) of \(totalSteps)"
                }
            }
        }
        if let reLoss = try? NSRegularExpression(pattern: "'loss':\\s*([0-9.]+)") {
            let ns = raw as NSString
            if let last = reLoss.matches(in: raw, range: NSRange(location: 0, length: ns.length)).last, last.numberOfRanges >= 2 {
                lastLoss = Double(ns.substring(with: last.range(at: 1)))
            }
        }
    }

    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task {
            var delay: UInt64 = 5
            for _ in 0..<120 {
                if Task.isCancelled { break }
                await pollOnce()
                let norm = KaggleClient.normalizeStatus(status)
                if norm == "COMPLETE" || norm == "ERROR" || norm == "CANCELLED" || norm == "STOPPED" || norm == "TIMED_OUT" {
                    break
                }
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                delay = min(20, delay + 3)
            }
            await MainActor.run { pollingTask = nil }
        }
    }

    @MainActor private func pollOnce() async {
        guard let job else { return }
        do {
            let norm = try await KaggleClient.shared.status(job.kernel)
            status = norm
            await KaggleClient.shared.updateStatus(job.jobID, status: norm)
            history = await KaggleClient.shared.history()
            if norm == "QUEUED" {
                currentStage = "Waiting in Kaggle GPU queue…"
            } else if norm == "RUNNING" || norm == "COMPLETE" || norm == "ERROR" || norm == "CANCELLED" {
                if let liveLogs = try? await KaggleClient.shared.logs(job.kernel), !liveLogs.isEmpty {
                    logs = liveLogs
                    parseKaggleLogs(liveLogs)
                }
                let logBlocked = logs.contains("QWEN35_FEASIBILITY_BLOCKED") || logs.contains("STAGE: error")
                let isProbe = job.jobID.contains("qwen35feasibility")
                if norm == "COMPLETE" && logBlocked {
                    currentStep = 0
                    currentStage = isProbe ? "2× T4 Feasibility Probe BLOCKED — inspect error below" : "Training blocked — inspect error below"
                    showFullLogs = true
                } else if norm == "COMPLETE" {
                    if isProbe {
                        currentStep = 1
                        currentStage = "2× T4 Feasibility Probe PASSED — unlocking full training…"
                        await fetchAndImport()
                    } else {
                        currentStep = totalSteps
                        currentLoop = loops
                        currentStage = "Completed \(totalSteps) / \(totalSteps) steps"
                    }
                } else if norm == "ERROR" {
                    currentStage = "Kernel failed with ERROR — inspect logs below"
                    showFullLogs = true
                }
            }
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
                    if let outDir = obj["output_dir"] as? String {
                        downloadedOutputDir = outDir
                    }
                    passedFeasibilityRepos = KaggleModelSelectionState.loadPassedFeasibilityRepos(studioRoot: studioRoot)
                    let rid = (obj["telemetry_run_id"] as? String) ?? "recorded"
                    let dbOk = (obj["db_integrity"] as? String) ?? "ok"
                    telemetryNote = "Telemetry & outputs downloaded to \(downloadedOutputDir ?? "candidate/kaggle/outputs") (run \(rid), DB: \(dbOk))"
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
        do {
            let fetched = try await KaggleClient.shared.logs(job.kernel)
            logs = fetched
            parseKaggleLogs(fetched)
        } catch { self.error = error.localizedDescription }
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

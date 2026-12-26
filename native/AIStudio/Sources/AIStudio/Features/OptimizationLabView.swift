import AppKit
import Foundation
import SwiftUI

// MARK: - Decodable Models (scripts/advanced_inference.py)

struct AdvancedSnapshot: Decodable, Sendable {
    let hardware: DiscoveryHardware
    let nativeEngine: NativeEngineDetection
    let backends: [BackendCapability]
    let optimizers: [OptimizationMethod]
    let moeModels: [MoEArchitecture]
    let trending: [TrendingRepoItem]
    let lab: LabCandidatesPayload
    let recommendation: BackendRecommendation

    enum CodingKeys: String, CodingKey {
        case hardware, backends, optimizers, trending, lab, recommendation
        case nativeEngine = "studio_engine"
        case moeModels = "moe_models"
    }
}

struct NativeEngineDetection: Decodable, Sendable {
    let id: String
    let name: String
    let repo: String
    let license: String
    let installed: Bool
    let cliPath: String?
    let desktopAppInstalled: Bool?
    let apiRunning: Bool
    let loadedModels: [String]
    let osSupported: Bool
    let hardwareSupported: Bool
    let supportedArchitectures: [String]
    let caveats: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, repo, license, installed, caveats
        case cliPath = "cli_path"
        case desktopAppInstalled = "desktop_app_installed"
        case apiRunning = "api_running"
        case loadedModels = "loaded_models"
        case osSupported = "os_supported"
        case hardwareSupported = "hardware_supported"
        case supportedArchitectures = "supported_architectures"
    }
}

struct BackendCapability: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let repo: String
    let license: String
    let installed: Bool
    let running: Bool
    let endpoint: String?
    let supportedArchitectures: [String]
    let supportedQuantizations: [String]
    let requiredMlxVersion: String
    let requiredMacosVersion: String
    let supportedHardware: String
    let contextLimitations: String
    let kvCacheQuantSupport: Bool
    let promptCaching: Bool
    let speculativeDecoding: Bool
    let moeDiskStreaming: Bool
    let visionSupport: Bool
    let performanceProfile: String
    let knownLimitations: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, repo, license, installed, running, endpoint
        case supportedArchitectures = "supported_architectures"
        case supportedQuantizations = "supported_quantizations"
        case requiredMlxVersion = "required_mlx_version"
        case requiredMacosVersion = "required_macos_version"
        case supportedHardware = "supported_hardware"
        case contextLimitations = "context_limitations"
        case kvCacheQuantSupport = "kv_cache_quant_support"
        case promptCaching = "prompt_caching"
        case speculativeDecoding = "speculative_decoding"
        case moeDiskStreaming = "moe_disk_streaming"
        case visionSupport = "vision_support"
        case performanceProfile = "performance_profile"
        case knownLimitations = "known_limitations"
    }
}

struct OptimizationMethod: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let operationType: String
    let framework: String
    let license: String
    let methods: [String]
    let supportedOnThisDevice: Bool
    let hardwareRequirement: String
    let storageOverhead: String
    let tempMemoryRequirement: String
    let runtimeCompatibility: [String]
    let expectedQualityImpact: String

    enum CodingKeys: String, CodingKey {
        case id, name, framework, license, methods
        case operationType = "operation_type"
        case supportedOnThisDevice = "supported_on_this_device"
        case hardwareRequirement = "hardware_requirement"
        case storageOverhead = "storage_overhead"
        case tempMemoryRequirement = "temp_memory_requirement"
        case runtimeCompatibility = "runtime_compatibility"
        case expectedQualityImpact = "expected_quality_impact"
    }
}

struct MoEArchitecture: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let repo: String
    let totalParamsB: Double
    let activeParamsB: Double
    let activeRatioPct: Double
    let numExperts: Int
    let activeExpertsPerToken: Int
    let sharedExperts: Int
    let routingArchitecture: String
    let quantization: String
    let estimatedDownloadGB: Double
    let estimatedVramMinGB: Double
    let estimatedRamFullGB: Double
    let memoryPlacement24GB: String
    let compatibleRuntimes: [String]
    let provenance: String

    enum CodingKeys: String, CodingKey {
        case id, name, repo, quantization, provenance
        case totalParamsB = "total_params_b"
        case activeParamsB = "active_params_b"
        case activeRatioPct = "active_ratio_pct"
        case numExperts = "num_experts"
        case activeExpertsPerToken = "active_experts_per_token"
        case sharedExperts = "shared_experts"
        case routingArchitecture = "routing_architecture"
        case estimatedDownloadGB = "estimated_download_gb"
        case estimatedVramMinGB = "estimated_vram_min_gb"
        case estimatedRamFullGB = "estimated_ram_full_gb"
        case memoryPlacement24GB = "memory_placement_24gb_mac"
        case compatibleRuntimes = "compatible_runtimes"
    }
}

struct TrendingRepoItem: Decodable, Identifiable, Sendable {
    var id: String { repo }
    let repo: String
    let category: String
    let license: String
    let approxStars: String
    let platforms: String
    let reviewStatus: String
    let securityStatus: String
    let autoInstall: Bool
    let notes: String

    enum CodingKeys: String, CodingKey {
        case repo, category, license, platforms, notes
        case approxStars = "approx_stars"
        case reviewStatus = "review_status"
        case securityStatus = "security_status"
        case autoInstall = "auto_install"
    }
}

struct LabCandidateItem: Decodable, Identifiable, Sendable {
    let id: String
    let label: String
    let backend: String
    let quantization: String
    let contextLength: Int
    let kvCache: String
    let speculativeDecoding: String
    let runnableNow: Bool
    let note: String?
    let estimatedRamMB: Int?
    let estimatedSavingsMB: Int?
    let lowRam: Bool?
    let powerProfile: String?
    let flashAttention: Bool?
    let evalBatchSize: Int?

    enum CodingKeys: String, CodingKey {
        case id, label, backend, quantization, note
        case contextLength = "context_length"
        case kvCache = "kv_cache"
        case speculativeDecoding = "speculative_decoding"
        case runnableNow = "runnable_now"
        case estimatedRamMB = "estimated_ram_mb"
        case estimatedSavingsMB = "estimated_savings_mb"
        case lowRam = "low_ram"
        case powerProfile = "power_profile"
        case flashAttention = "flash_attention"
        case evalBatchSize = "eval_batch_size"
    }
}

struct SavedOptimizationProfile: Decodable, Identifiable, Sendable {
    let name: String
    let modelID: String?
    let backend: String?
    let quantization: String?
    let contextLength: Int?
    let kvCache: String?
    let speculativeDecoding: String?
    let savedAt: String?
    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, backend, quantization
        case modelID = "model_id"
        case contextLength = "context_length"
        case kvCache = "kv_cache"
        case speculativeDecoding = "speculative_decoding"
        case savedAt = "saved_at"
    }
}

struct LabCandidatesPayload: Decodable, Sendable {
    let modelID: String
    let hardwareTier: String
    let candidates: [LabCandidateItem]
    let savedProfiles: [SavedOptimizationProfile]?

    enum CodingKeys: String, CodingKey {
        case candidates
        case modelID = "model_id"
        case hardwareTier = "hardware_tier"
        case savedProfiles = "saved_profiles"
    }
}

struct BackendRecommendation: Decodable, Sendable {
    let modelID: String
    let modelSizeGB: Double
    let isMoE: Bool
    let exceedsComfortableRAM: Bool
    let recommendedBackend: String
    let recommendedName: String
    let selectedBackend: String
    let selectionMode: String

    enum CodingKeys: String, CodingKey {
        case modelID = "model_id"
        case modelSizeGB = "model_size_gb"
        case isMoE = "is_moe"
        case exceedsComfortableRAM = "exceeds_comfortable_ram"
        case recommendedBackend = "recommended_backend"
        case recommendedName = "recommended_name"
        case selectedBackend = "selected_backend"
        case selectionMode = "selection_mode"
    }
}

struct BenchmarkRunResult: Decodable, Sendable {
    let status: String
    let modelID: String?
    let endpoint: String?
    let trialsSucceeded: Int?
    let trialsRequested: Int?
    let medianDecodeTokS: Double?
    let medianTtftMs: Double?
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case status, endpoint, reason
        case modelID = "model_id"
        case trialsSucceeded = "trials_succeeded"
        case trialsRequested = "trials_requested"
        case medianDecodeTokS = "median_decode_tok_s"
        case medianTtftMs = "median_ttft_ms"
    }
}

// MARK: - ViewModel

@MainActor
final class OptimizationLabViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case lab = "Presets & Lab"
        case backends = "Backends"
        case compression = "Compression"
        case moe = "MoE Inspector"
        case radar = "Repo Radar"
        var id: String { rawValue }
    }

    @Published var tab: Tab = .lab
    @Published var snapshot: AdvancedSnapshot?
    @Published var selectedModelID: String = "gemma-4-12b-q4"
    @Published var manualBackendOverride: String = ""
    @Published var isLoading = false
    @Published var isBenchmarking = false
    @Published var benchmarkResult: BenchmarkRunResult?
    @Published var statusBanner: String?
    @Published var errorMessage: String?

    let sampleModels = [
        "gemma-4-12b-q4",
        "qwen3.5-9b-q4",
        "qwen4-35b-a3b-moe",
        "qwen3-coder-next-80b-a3b",
        "deepseek-r1-distill-14b-q4"
    ]

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("advanced_inference.py")
        guard FileManager.default.fileExists(atPath: scriptURL.path) else {
            errorMessage = "advanced_inference.py not found in \(StudioPaths.scriptsRoot.path)"
            return
        }
        var args = ["snapshot", selectedModelID]
        if !manualBackendOverride.isEmpty { args.append(manualBackendOverride) }
        let res = await runPython(script: scriptURL.path, args: args)
        guard let data = res.data else {
            errorMessage = res.error ?? "Failed to load advanced inference snapshot"
            return
        }
        do {
            snapshot = try JSONDecoder().decode(AdvancedSnapshot.self, from: data)
        } catch let decodingError as DecodingError {
            switch decodingError {
            case .keyNotFound(let key, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                errorMessage = "Decode error: missing key '\(key.stringValue)' at '\(path)'"
            case .typeMismatch(let type, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                errorMessage = "Decode error: type mismatch for \(type) at '\(path)'"
            case .valueNotFound(let type, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                errorMessage = "Decode error: null value for \(type) at '\(path)'"
            default:
                errorMessage = "Decode error: \(decodingError.localizedDescription)"
            }
        } catch {
            errorMessage = "Decode error: \(error.localizedDescription)"
        }
    }

    func runLiveBenchmark(targetModelID: String? = nil, port: Int = 1234) async {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        statusBanner = nil
        errorMessage = nil
        defer { isBenchmarking = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("advanced_inference.py")
        let modelArg = targetModelID ?? ""
        let res = await runPython(script: scriptURL.path, args: ["benchmark", modelArg, "3", "\(port)"])
        guard let data = res.data else {
            errorMessage = res.error ?? "Benchmark failed"
            return
        }
        if let decoded = try? JSONDecoder().decode(BenchmarkRunResult.self, from: data) {
            benchmarkResult = decoded
            statusBanner = decoded.status == "PASS"
                ? "Measured \(decoded.medianDecodeTokS ?? 0) tok/s (median TTFT \(decoded.medianTtftMs ?? 0) ms) on \(decoded.modelID ?? modelArg)"
                : "Benchmark status: \(decoded.status) — \(decoded.reason ?? "No live local server")"
        }
    }

    func saveProfile(candidate: LabCandidateItem) async {
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("advanced_inference.py")
        let payload: [String: Any] = [
            "name": "\(selectedModelID)-\(candidate.id)",
            "model_id": selectedModelID,
            "backend": candidate.backend,
            "quantization": candidate.quantization,
            "context_length": candidate.contextLength,
            "kv_cache": candidate.kvCache,
            "speculative_decoding": candidate.speculativeDecoding,
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: jsonData, encoding: .utf8) else { return }
        let res = await runPython(script: scriptURL.path, args: ["save_profile", jsonStr])
        if res.data != nil {
            statusBanner = "Saved profile '\(candidate.label)' without modifying original weights."
            await load()
        } else {
            errorMessage = res.error ?? "Could not save profile"
        }
    }

    func deleteProfile(name: String) async {
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("advanced_inference.py")
        let res = await runPython(script: scriptURL.path, args: ["delete_profile", name])
        if res.data != nil {
            statusBanner = "Removed saved profile '\(name)'."
            await load()
        } else {
            errorMessage = res.error ?? "Could not delete profile"
        }
    }

    private nonisolated func runPython(script: String, args: [String]) async -> (data: Data?, error: String?) {
        let dataRootPath = StudioPaths.dataRoot.path
        let scriptsRootPath = StudioPaths.scriptsRoot.path
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                proc.arguments = ["python3", script] + args
                let home = NSHomeDirectory()
                var env = ProcessInfo.processInfo.environment
                let extraPaths = [
                    "/opt/homebrew/bin",
                    "\(home)/.lmstudio/bin",
                    "\(home)/.local/bin",
                    "/usr/local/bin",
                    "/usr/bin",
                    "/bin",
                ]
                let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
                var merged: [String] = []
                var seen = Set<String>()
                for entry in extraPaths + existing where !entry.isEmpty {
                    if seen.insert(entry).inserted { merged.append(entry) }
                }
                env["PATH"] = merged.joined(separator: ":")
                env["HOME"] = home
                env["AI_STUDIO_ROOT"] = dataRootPath
                env["AI_STUDIO_SCRIPTS_DIR"] = scriptsRootPath
                proc.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                do {
                    try proc.run()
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
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        continuation.resume(returning: (outData, nil))
                    } else {
                        let msg = String(data: errBox.data, encoding: .utf8) ?? "Exit \(proc.terminationStatus)"
                        continuation.resume(returning: (nil, msg))
                    }
                } catch {
                    continuation.resume(returning: (nil, error.localizedDescription))
                }
            }
        }
    }
}

// MARK: - Main View

struct OptimizationLabView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var vm = OptimizationLabViewModel()
    @State private var applyingCandidateID: String? = nil

    private var availableModelOptions: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for m in state.loadedModels.map(\.id) + state.models.map(\.id) {
            if seen.insert(m).inserted { result.append(m) }
        }
        for fallback in vm.sampleModels {
            if seen.insert(fallback).inserted { result.append(fallback) }
        }
        return result
    }

    private var activeLoadedModelID: String? {
        state.loadedModels.first?.id
    }

    private var activeBenchmarkPort: Int {
        1234
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().background(Theme.separator)

            if let err = vm.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                    Text(err).font(.system(size: 13)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.warning.opacity(0.12))
            }

            if let banner = vm.statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                    Text(banner).font(.system(size: 13)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.success.opacity(0.12))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let snap = vm.snapshot {
                        switch vm.tab {
                        case .backends:
                            backendsTab(snap)
                        case .lab:
                            labTab(snap)
                        case .compression:
                            compressionTab(snap)
                        case .moe:
                            moeTab(snap)
                        case .radar:
                            radarTab(snap)
                        }
                    } else if vm.isLoading {
                        ProgressView("Inspecting local hardware, backends, and compression capabilities…")
                            .padding(.top, 48)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Click Refresh to inspect local inference backends and optimization capabilities.")
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 32)
                    }
                }
                .padding(16)
            }
        }
        .task {
            if let firstLocal = state.loadedModels.first?.id ?? state.models.first?.id {
                vm.selectedModelID = firstLocal
            }
            await vm.load()
        }
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Optimization Lab & Advanced Inference")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    if let hw = vm.snapshot?.hardware {
                        Text("\(hw.cpuModel) · \(hw.physicalCores) cores · \(String(format: "%.0f", hw.ramTotalGB)) GB unified RAM · \(hw.tierLabel)")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                Picker("Model", selection: $vm.selectedModelID) {
                    ForEach(availableModelOptions, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .frame(width: 230)
                .onChange(of: vm.selectedModelID) { _, _ in Task { await vm.load() } }

                Button {
                    state.workspace = .optimizationEngine
                } label: {
                    Label("Optimization Engine", systemImage: "square.stack.3d.up.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    Task { await vm.load() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 12) {
                Toggle(isOn: $state.lowRamMode) {
                    Label("Low-RAM Memory Saver", systemImage: "memorychip")
                        .font(.system(size: 13, weight: .semibold))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Enables Flash Attention, smaller eval batch size, shorter idle TTL, adaptive context, and auto-eviction of other models")
                .onChange(of: state.lowRamMode) { _, _ in
                    state.syncOptimizationConfig()
                }

                Divider().frame(height: 16)

                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(state.powerProfile == "eco" ? Theme.success : (state.powerProfile == "performance" ? Theme.vizAmber : Theme.accent))
                    Text("Power:")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Picker("Power Profile", selection: $state.powerProfile) {
                        Text("Eco").tag("eco")
                        Text("Balanced").tag("balanced")
                        Text("Performance").tag("performance")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    .controlSize(.small)
                    .onChange(of: state.powerProfile) { _, newValue in
                        state.applyOptimizationPreset(newValue)
                    }
                }

                if ProcessInfo.processInfo.isLowPowerModeEnabled || state.thermalState == .serious || state.thermalState == .critical {
                    pill("Auto-Eco Active (Battery/Thermal)", color: Theme.warning)
                }
                Spacer()
            }

            Picker("Section", selection: $vm.tab) {
                ForEach(OptimizationLabViewModel.Tab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func backendsTab(_ snap: AdvancedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Intelligent Backend Recommendation", systemImage: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("Manual Override", selection: $vm.manualBackendOverride) {
                        Text("Auto (Recommended)").tag("")
                        ForEach(snap.backends) { b in
                            Text(b.name).tag(b.id)
                        }
                    }
                    .frame(width: 200)
                    .onChange(of: vm.manualBackendOverride) { _, _ in Task { await vm.load() } }
                }
                HStack(spacing: 12) {
                    pill("Selected: \(snap.recommendation.selectedBackend)", color: Theme.accent)
                    pill("Mode: \(snap.recommendation.selectionMode)", color: Theme.vizCyan)
                    pill("Size: \(String(format: "%.1f", snap.recommendation.modelSizeGB)) GB", color: Theme.vizAmber)
                    if snap.recommendation.isMoE {
                        pill("Sparse MoE", color: Theme.vizPurple)
                    }
                }
            }
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("AI Studio Native Engine (\(snap.nativeEngine.license))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    pill(snap.nativeEngine.installed ? "Installed" : "Not Installed (Optional)", color: snap.nativeEngine.installed ? Theme.success : Theme.textSecondary)
                    pill(snap.nativeEngine.apiRunning ? "API Running" : "API Stopped", color: snap.nativeEngine.apiRunning ? Theme.success : Theme.warning)
                }
                Text("Repo: \(snap.nativeEngine.repo) · Hardware: \(snap.nativeEngine.hardwareSupported ? "Supported" : "Unsupported")")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                ForEach(snap.nativeEngine.caveats, id: \.self) { c in
                    Text("• \(c)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))

            Text("Apple Silicon Backend Capability Matrix")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            ForEach(snap.backends) { b in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(b.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        pill(b.license, color: Theme.vizBlue)
                        Spacer()
                        pill(b.running ? "Running" : (b.installed ? "Installed" : "Not Installed"),
                             color: b.running ? Theme.success : (b.installed ? Theme.accent : Theme.textTertiary))
                    }
                    Text("\(b.performanceProfile) · macOS \(b.requiredMacosVersion) · KV Quant: \(b.kvCacheQuantSupport ? "Yes" : "No") · Speculative: \(b.speculativeDecoding ? "Yes" : "No")")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 8) {
                        if b.promptCaching { pill("Prompt Cache", color: Theme.vizGreen) }
                        if b.moeDiskStreaming { pill("MoE SSD Streaming", color: Theme.vizAmber) }
                        if b.visionSupport { pill("Vision", color: Theme.vizPurple) }
                    }
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))
            }
        }
    }

    private func quickPresetCard(
        id: String,
        title: String,
        badge: String,
        summary: String,
        detail: String,
        symbol: String,
        tint: Color,
        isSelected: Bool
    ) -> some View {
        Button {
            state.applyOptimizationPreset(id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(tint)
                    } else {
                        pill(badge, color: tint)
                    }
                }
                Text(summary)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? tint.opacity(0.10) : Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? tint.opacity(0.75) : Theme.separator, lineWidth: isSelected ? 1.4 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private func labTab(_ snap: AdvancedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("1-Click RAM, 2x Context & Power Mode")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Choose your default mode for all model loads — no technical setup needed.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    pill(state.optimizationModeTitle, color: Theme.accent)
                }
                HStack(spacing: 10) {
                    quickPresetCard(
                        id: "eco",
                        title: "Eco · Min RAM",
                        badge: "Battery",
                        summary: "Lowest RAM & cooler battery life",
                        detail: "8K–16K context · Flash Attention · 3m idle auto-unload",
                        symbol: "leaf.fill",
                        tint: Theme.success,
                        isSelected: state.powerProfile == "eco"
                    )
                    quickPresetCard(
                        id: "balanced",
                        title: "Balanced · 2x Context",
                        badge: "Recommended",
                        summary: "2x longer context while saving ~2.4 GB RAM",
                        detail: "16K–24K context · Flash Attention · auto-evicts idle models",
                        symbol: "memorychip",
                        tint: Theme.accent,
                        isSelected: state.powerProfile == "balanced" && state.lowRamMode
                    )
                    quickPresetCard(
                        id: "performance",
                        title: "Performance · Max 2x",
                        badge: "Max Speed",
                        summary: "Full 32K–64K context & fastest prompt eval",
                        detail: "512 eval batch · Flash Attention · keeps model warm 10m",
                        symbol: "bolt.fill",
                        tint: Theme.vizAmber,
                        isSelected: state.powerProfile == "performance" && !state.lowRamMode
                    )
                }
            }

            Divider().background(Theme.separator)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ready-to-Run Profiles for \(snap.lab.modelID)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Click Apply & Load on any card to load this model immediately with its RAM and 2x context settings.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button {
                    Task {
                        await vm.runLiveBenchmark(
                            targetModelID: activeLoadedModelID ?? vm.selectedModelID,
                            port: activeBenchmarkPort
                        )
                    }
                } label: {
                    Label(
                        vm.isBenchmarking
                            ? "Benchmarking…"
                            : (activeLoadedModelID != nil ? "Run Speed Test" : "Load Model to Test"),
                        systemImage: "speedometer"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isBenchmarking)
                .help(activeLoadedModelID != nil
                      ? "Benchmarks active model \(activeLoadedModelID!) on port \(activeBenchmarkPort)"
                      : "Runs 3-trial probe against port \(activeBenchmarkPort); load a local model first for real throughput")
            }

            if let br = vm.benchmarkResult {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Latest Speed Test (\(br.status))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(br.status == "PASS" ? Theme.success : Theme.warning)
                    if let tps = br.medianDecodeTokS, let ttft = br.medianTtftMs {
                        Text("Model: \(br.modelID ?? "—") · Decode: \(String(format: "%.2f", tps)) tok/s · First Token: \(String(format: "%.1f", ttft)) ms")
                            .font(.system(size: 12.5, design: .monospaced))
                    } else if let reason = br.reason {
                        Text(reason).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(10)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
            }

            ForEach(snap.lab.candidates) { cand in
                let isLocalModel = state.models.contains(where: { $0.id == vm.selectedModelID })
                let canApplyNow = cand.runnableNow && isLocalModel
                let isRecommended = cand.id.contains("low_ram_balanced")
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(cand.label)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        if isRecommended {
                            pill("Recommended", color: Theme.accent)
                        }
                        Spacer()
                        pill(cand.runnableNow ? "Ready" : "Needs \(cand.backend)", color: cand.runnableNow ? Theme.success : Theme.warning)
                    }

                    HStack(spacing: 8) {
                        pill("\(cand.contextLength / 1024)K Context\(cand.contextLength >= 16384 ? " (2x)" : "")", color: Theme.vizPurple)
                        if let estMB = cand.estimatedRamMB, estMB > 0 {
                            pill(String(format: "~%.1f GB RAM", Double(estMB) / 1024.0), color: Theme.vizBlue)
                        }
                        if let saveMB = cand.estimatedSavingsMB, saveMB >= 128 {
                            pill(String(format: "Saves %.1f GB RAM", Double(saveMB) / 1024.0), color: Theme.success)
                        }
                        pill("Power: \((cand.powerProfile ?? "balanced").capitalized)", color: (cand.powerProfile == "eco") ? Theme.success : Theme.textSecondary)
                        Spacer()
                    }

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            if let note = cand.note, !note.isEmpty {
                                Text(note)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(cand.runnableNow ? Theme.textSecondary : Theme.warning)
                            }
                            Text("Engine: \(cand.backend) · Quant: \(cand.quantization) · KV: \(cand.kvCache) · Batch: \(cand.evalBatchSize ?? 256)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        Spacer()
                        Button("Save") {
                            Task { await vm.saveProfile(candidate: cand) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button(applyingCandidateID == cand.id ? "Loading…" : "Apply & Load") {
                            applyingCandidateID = cand.id
                            vm.errorMessage = nil
                            Task {
                                defer { applyingCandidateID = nil }
                                if cand.backend.lowercased().contains("studio_native") {
                                    let detail = await state.launchOptimizedModel(vm.selectedModelID)
                                    if detail.lowercased().contains("failed") || detail.lowercased().contains("error") {
                                        vm.errorMessage = detail
                                    } else {
                                        vm.statusBanner = detail.isEmpty ? "Loaded \(vm.selectedModelID) via AI Studio Native Engine." : detail
                                    }
                                } else {
                                    state.lastError = nil
                                    await state.loadModel(
                                        vm.selectedModelID,
                                        context: cand.contextLength,
                                        lowRam: cand.lowRam,
                                        powerProfile: cand.powerProfile,
                                        flashAttention: cand.flashAttention ?? true,
                                        evalBatchSize: cand.evalBatchSize
                                    )
                                    if let err = state.lastError, !err.isEmpty {
                                        vm.errorMessage = err
                                    } else {
                                        vm.statusBanner = "Loaded \(vm.selectedModelID) with \(cand.contextLength / 1024)K context (\((cand.powerProfile ?? "balanced").capitalized) mode)."
                                    }
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!canApplyNow || applyingCandidateID != nil)
                        .help(canApplyNow
                              ? "Applies \(cand.label) and loads \(vm.selectedModelID)"
                              : (!cand.runnableNow ? "Install \(cand.backend) runtime first" : "Download \(vm.selectedModelID) locally first to apply"))
                    }
                }
                .padding(13)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isRecommended ? Theme.accent.opacity(0.45) : Theme.separator, lineWidth: isRecommended ? 1.1 : 0.8)
                )
            }

            if let saved = snap.lab.savedProfiles, !saved.isEmpty {
                VStack(alignment: .leading, spacing: 8) { 
                    Text("Saved Optimization Profiles (\(saved.count))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(saved) { prof in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prof.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("Backend: \(prof.backend ?? "auto") · Quant: \(prof.quantization ?? "default") · Context: \(prof.contextLength ?? 16384) · KV: \(prof.kvCache ?? "default")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            if let mid = prof.modelID, !mid.isEmpty {
                                Button("Apply") {
                                    Task {
                                        let ctx = prof.contextLength ?? 16384
                                        if (prof.backend ?? "").lowercased().contains("studio_native") {
                                            let detail = await state.launchOptimizedModel(mid)
                                            vm.statusBanner = detail.isEmpty ? "Applied saved profile \(prof.name)." : detail
                                        } else {
                                            await state.loadModel(mid, context: ctx)
                                            vm.statusBanner = "Applied saved profile \(prof.name) (context \(ctx))."
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button("Delete") {
                                Task { await vm.deleteProfile(name: prof.name) }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.failure)
                        }
                        .padding(10)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func compressionTab(_ snap: AdvancedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hardware-Gated Model Compression & Optimization Registry")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Distinguishes Download vs. Convert vs. Quantize vs. Fine-tune vs. Distill vs. Prune, and gates CUDA/XPU-only workflows on Apple Silicon.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)

            ForEach(snap.optimizers) { opt in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(opt.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        pill(opt.operationType.uppercased(), color: Theme.vizPurple)
                        pill(opt.license, color: Theme.vizBlue)
                        Spacer()
                        pill(opt.supportedOnThisDevice ? "Supported on This Mac" : "Requires External GPU",
                             color: opt.supportedOnThisDevice ? Theme.success : Theme.warning)
                    }
                    Text("Framework: \(opt.framework) · Requirement: \(opt.hardwareRequirement)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                    Text("Methods: \(opt.methods.joined(separator: ", "))")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Quality Impact: \(opt.expectedQualityImpact) · Temp RAM: \(opt.tempMemoryRequirement) · Disk: \(opt.storageOverhead)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))
            }
        }
    }

    private func moeTab(_ snap: AdvancedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sparse Mixture-of-Experts (MoE) Architecture Inspector")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Grounds total vs. active parameters, expert routing, and 24 GB Apple Silicon VRAM/RAM/SSD tier placement from model configs.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)

            ForEach(snap.moeModels) { moe in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(moe.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        pill("\(String(format: "%.1f", moe.totalParamsB))B Total / \(String(format: "%.1f", moe.activeParamsB))B Active (\(String(format: "%.1f", moe.activeRatioPct))%)", color: Theme.vizAmber)
                        Spacer()
                        pill(moe.quantization, color: Theme.vizCyan)
                    }
                    Text("Experts: \(moe.numExperts) total · \(moe.activeExpertsPerToken) active/token · \(moe.sharedExperts) shared · Routing: \(moe.routingArchitecture)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textPrimary)
                    Text("24 GB Mac Placement: \(moe.memoryPlacement24GB)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.accent)
                    Text("Download: ~\(String(format: "%.1f", moe.estimatedDownloadGB)) GB · Min VRAM/Tier: \(String(format: "%.1f", moe.estimatedVramMinGB)) GB · Full RAM: \(String(format: "%.1f", moe.estimatedRamFullGB)) GB · Runtimes: \(moe.compatibleRuntimes.joined(separator: ", "))")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))
            }
        }
    }

    private func radarTab(_ snap: AdvancedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trending Open-Source AI Repository Radar")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Maintainable discovery feed with license & security review gates. Auto-install is strictly disabled.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)

            ForEach(snap.trending) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.repo).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.textPrimary)
                        pill(item.license, color: Theme.vizBlue)
                        pill("★ \(item.approxStars)", color: Theme.vizAmber)
                        Spacer()
                        pill(item.securityStatus, color: Theme.success)
                        pill("Auto-Install: OFF", color: Theme.textSecondary)
                    }
                    Text("\(item.category) · Platforms: \(item.platforms) · Status: \(item.reviewStatus)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                    Text(item.notes)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator))
            }
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.14), in: Capsule())
    }
}

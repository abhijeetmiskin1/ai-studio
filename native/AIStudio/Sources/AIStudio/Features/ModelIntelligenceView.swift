import AppKit
import Charts
import Foundation
import SwiftUI

// MARK: - Discovery Payload Models (decoded from scripts/model_discovery.py)

struct DiscoveryCatalogPayload: Decodable {
    let hardware: DiscoveryHardware
    let sizeBuckets: [DiscoverySizeBucket]
    let count: Int
    let pareto: [String: [String]]
    let models: [DiscoveryModel]

    enum CodingKeys: String, CodingKey {
        case hardware
        case sizeBuckets = "size_buckets"
        case count
        case pareto
        case models
    }
}

struct DiscoveryHardware: Decodable {
    let os: String
    let arch: String
    let cpuModel: String
    let physicalCores: Int
    let ramTotalGB: Double
    let ramAvailableGB: Double
    let diskFreeGB: Double
    let tierLabel: String
    let accelerators: [String]
    let runtimes: [String: DiscoveryRuntime]

    enum CodingKeys: String, CodingKey {
        case os, arch
        case cpuModel = "cpu_model"
        case physicalCores = "physical_cores"
        case ramTotalGB = "ram_total_gb"
        case ramAvailableGB = "ram_available_gb"
        case diskFreeGB = "disk_free_gb"
        case tierLabel = "tier_label"
        case accelerators, runtimes
    }
}

struct DiscoveryRuntime: Decodable {
    let available: Bool
    let label: String
    let installHint: String?

    enum CodingKeys: String, CodingKey {
        case available, label
        case installHint = "install_hint"
    }
}

struct DiscoverySizeBucket: Decodable, Identifiable, Hashable {
    let id: String
    let label: String
    let minGB: Double
    let maxGB: Double

    enum CodingKeys: String, CodingKey {
        case id, label
        case minGB = "min_gb"
        case maxGB = "max_gb"
    }
}

struct DiscoveryBenchmark: Decodable, Hashable {
    let score: Double
    let sourceType: String
    let sourceName: String
    let date: String
    let note: String?

    enum CodingKeys: String, CodingKey {
        case score
        case sourceType = "source_type"
        case sourceName = "source_name"
        case date, note
    }
}

struct DiscoveryCompatibility: Decodable, Hashable {
    let state: String
    let canLoad: Bool
    let multitaskFriendly: Bool
    let estimatedLoadRamGB: Double
    let estimatedRuntimeRamGB: Double
    let estimatedHeadroomGB: Double
    let requiredStorageGB: Double
    let estimatedDownloadTime: String
    let acceleration: String
    let explanation: String

    enum CodingKeys: String, CodingKey {
        case state
        case canLoad = "can_load"
        case multitaskFriendly = "multitask_friendly"
        case estimatedLoadRamGB = "estimated_load_ram_gb"
        case estimatedRuntimeRamGB = "estimated_runtime_ram_gb"
        case estimatedHeadroomGB = "estimated_headroom_gb"
        case requiredStorageGB = "required_storage_gb"
        case estimatedDownloadTime = "estimated_download_time"
        case acceleration, explanation
    }

    var badgeColor: Color {
        switch state {
        case "Excellent fit": return Theme.success
        case "Good fit": return Theme.vizCyan
        case "Possible with reduced context": return Theme.warning
        case "Memory constrained": return Color.orange
        default: return Theme.failure
        }
    }
}

struct DiscoveryModel: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let publisher: String
    let family: String
    let repoID: String
    let category: String
    let paramsTotalB: Double
    let paramsActiveB: Double
    let architecture: String
    let isMoE: Bool
    let quantFormat: String
    let quantLevel: String
    let sizeGB: Double
    let minRamGB: Int
    let recommendedRamGB: Int
    let contextWindow: Int
    let modalities: [String]
    let tasks: [String]
    let engines: [String]
    let license: String
    let performanceHint: String
    let limitations: [String]
    let benchmarks: [String: DiscoveryBenchmark]
    let sizeBucket: String
    let compatibility: DiscoveryCompatibility

    enum CodingKeys: String, CodingKey {
        case id, name, publisher, family
        case repoID = "repo_id"
        case category
        case paramsTotalB = "params_total_b"
        case paramsActiveB = "params_active_b"
        case architecture
        case isMoE = "is_moe"
        case quantFormat = "quant_format"
        case quantLevel = "quant_level"
        case sizeGB = "size_gb"
        case minRamGB = "min_ram_gb"
        case recommendedRamGB = "recommended_ram_gb"
        case contextWindow = "context_window"
        case modalities, tasks, engines, license
        case performanceHint = "performance_hint"
        case limitations, benchmarks
        case sizeBucket = "size_bucket"
        case compatibility
    }

    func sectionCategory() -> SectionModelCategory {
        switch category {
        case "coding": return .coding
        case "image": return .image
        case "video": return .video
        case "voice": return .voice
        case "transcription": return .transcription
        case "music": return .music
        case "threeD": return .threeD
        default: return .llm
        }
    }
}

struct HFSearchResponse: Decodable {
    let source: String
    let items: [HFSearchItem]
    let error: String?
    let warning: String?
}

struct HFSearchItem: Decodable, Identifiable, Hashable {
    var id: String { repoID }
    let repoID: String
    let name: String
    let publisher: String
    let downloads: Int
    let likes: Int
    let pipelineTag: String
    let format: String
    let license: String

    enum CodingKeys: String, CodingKey {
        case repoID = "repo_id"
        case name, publisher, downloads, likes
        case pipelineTag = "pipeline_tag"
        case format, license
    }
}

struct HFVariantsResponse: Decodable {
    let source: String
    let repoID: String?
    let license: String?
    let downloads: Int?
    let likes: Int?
    let variants: [HFVariantFile]
    let error: String?

    enum CodingKeys: String, CodingKey {
        case source
        case repoID = "repo_id"
        case license, downloads, likes, variants, error
    }
}

struct HFVariantFile: Decodable, Identifiable, Hashable {
    var id: String { filename }
    let filename: String
    let format: String
    let quantLevel: String
    let sizeBytes: Int64
    let sizeGB: Double

    enum CodingKeys: String, CodingKey {
        case filename, format
        case quantLevel = "quant_level"
        case sizeBytes = "size_bytes"
        case sizeGB = "size_gb"
    }
}

// MARK: - Store

@MainActor
final class ModelIntelligenceStore: ObservableObject {
    @Published var catalog: DiscoveryCatalogPayload?
    @Published var isLoading = false
    @Published var errorMessage: String?

    @Published var hfQuery = "Qwen"
    @Published var hfSearching = false
    @Published var hfSource = ""
    @Published var hfResults: [HFSearchItem] = []
    @Published var hfError: String?

    @Published var inspectingRepoID: String?
    @Published var variantsLoading = false
    @Published var variantsResponse: HFVariantsResponse?

    func loadCatalog() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("model_discovery.py")
        guard FileManager.default.fileExists(atPath: scriptURL.path) else {
            errorMessage = "model_discovery.py not found in \(StudioPaths.scriptsRoot.path)"
            return
        }
        let result = await runPython(script: scriptURL.path, args: ["catalog"])
        guard let data = result.data else {
            errorMessage = result.error ?? "Failed to run model_discovery.py"
            return
        }
        do {
            catalog = try JSONDecoder().decode(DiscoveryCatalogPayload.self, from: data)
        } catch {
            errorMessage = "Catalog decode error: \(error.localizedDescription)"
        }
    }

    func searchHF() async {
        let q = hfQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !hfSearching else { return }
        hfSearching = true
        hfError = nil
        defer { hfSearching = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("model_discovery.py")
        let result = await runPython(script: scriptURL.path, args: ["search", q])
        guard let data = result.data else {
            hfError = result.error ?? "Search failed"
            return
        }
        do {
            let decoded = try JSONDecoder().decode(HFSearchResponse.self, from: data)
            hfResults = decoded.items
            hfSource = decoded.source
            hfError = decoded.error ?? decoded.warning
        } catch {
            hfError = "Search decode error: \(error.localizedDescription)"
        }
    }

    func inspectVariants(repoID: String) async {
        inspectingRepoID = repoID
        variantsLoading = true
        variantsResponse = nil
        defer { variantsLoading = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("model_discovery.py")
        let result = await runPython(script: scriptURL.path, args: ["variants", repoID])
        guard let data = result.data else { return }
        variantsResponse = try? JSONDecoder().decode(HFVariantsResponse.self, from: data)
    }

    private nonisolated func runPython(script: String, args: [String]) async -> (data: Data?, error: String?) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                proc.arguments = ["python3", "-B", script] + args
                var env = ProcessInfo.processInfo.environment
                env["PYTHONDONTWRITEBYTECODE"] = "1"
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

struct ModelIntelligenceView: View {
    private enum ExplorerTab: String, CaseIterable, Identifiable {
        case explorer = "Intelligence vs Size"
        case compare = "Compare Models"
        case liveHF = "Live HF Discovery"
        var id: String { rawValue }
    }

    private enum XMetric: String, CaseIterable, Identifiable {
        case sizeGB = "Download Size (GB)"
        case paramsB = "Total Params (B)"
        case runtimeRamGB = "Est. Runtime RAM (GB)"
        var id: String { rawValue }
    }

    private enum BenchmarkMetric: String, CaseIterable, Identifiable {
        case mmluPro = "mmlu_pro"
        case gpqa = "gpqa"
        case liveCodeBench = "livecodebench"
        case aime = "aime"
        case sweBench = "swe_bench"
        case localLLMIndex = "local_llm_index"
        case humanEval = "humaneval"
        case mteb = "mteb"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .mmluPro: return "MMLU-Pro (General)"
            case .gpqa: return "GPQA Diamond (Science)"
            case .liveCodeBench: return "LiveCodeBench (Coding)"
            case .aime: return "AIME (Math Reasoning)"
            case .sweBench: return "SWE-bench Verified"
            case .localLLMIndex: return "OpenEvals Local LLM Index (Preview)"
            case .humanEval: return "HumanEval (Coding)"
            case .mteb: return "MTEB (Embeddings)"
            }
        }

        var paretoKey: String? {
            switch self {
            case .mmluPro: return "mmlu_pro_vs_size"
            case .gpqa: return "gpqa_vs_size"
            case .liveCodeBench: return "livecodebench_vs_size"
            case .aime: return "aime_vs_size"
            case .localLLMIndex: return "local_llm_index_vs_size"
            default: return nil
            }
        }
    }

    @EnvironmentObject var app: AppState
    @StateObject private var store = ModelIntelligenceStore()
    @ObservedObject private var downloader = SectionModelDownloader.shared

    @State private var tab: ExplorerTab = .explorer
    @State private var xMetric: XMetric = .sizeGB
    @State private var yBenchmark: BenchmarkMetric = .mmluPro
    @State private var showPareto = true
    @State private var selectedFamily = "All"
    @State private var selectedBucket = "all"
    @State private var onlyCompatible = false
    @State private var selectedModelID: String?
    @State private var compareIDs: [String] = [
        "gemma-4-12b-unified-q4",
        "qwen3.6-27b-q4",
        "muse-glimmer-1.5-30b-mlx-4bit",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerBar

                if store.isLoading && store.catalog == nil {
                    ProgressView("Loading verified model intelligence catalog & hardware profile…")
                        .padding(24)
                } else if let err = store.errorMessage {
                    SectionCard(title: "Catalog Load Error", subtitle: err) {
                        Button("Retry") { Task { await store.loadCatalog() } }
                            .buttonStyle(GoldButtonStyle())
                    }
                } else if let catalog = store.catalog {
                    hardwareBanner(catalog.hardware)

                    Picker("", selection: $tab) {
                        ForEach(ExplorerTab.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 460)

                    switch tab {
                    case .explorer:
                        explorerSection(catalog)
                    case .compare:
                        compareSection(catalog)
                    case .liveHF:
                        liveHFSection()
                    }
                }
            }
            .padding(18)
        }
        .background(Theme.background)
        .task {
            if store.catalog == nil {
                await store.loadCatalog()
            }
        }
    }

    // MARK: Header & Hardware Banner

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Model Intelligence & Discovery")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Honest benchmark vs. size analytics, Pareto frontier, 6-state hardware fit, 2–5 model compare, and live Hugging Face variant inspection.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                Task { await store.loadCatalog() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(QuietButtonStyle())
        }
    }

    private func hardwareBanner(_ hw: DiscoveryHardware) -> some View {
        SectionCard(
            title: "Detected Hardware & Local Runtimes",
            subtitle: "\(hw.cpuModel) · \(String(format: "%.0f", hw.ramTotalGB)) GB Unified RAM (\(String(format: "%.1f", hw.ramAvailableGB)) GB free) · \(String(format: "%.0f", hw.diskFreeGB)) GB disk free · \(hw.tierLabel)"
        ) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(hw.runtimes.keys.sorted(), id: \.self) { key in
                        if let rt = hw.runtimes[key] {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(rt.available ? Theme.success : Theme.textTertiary.opacity(0.45))
                                    .frame(width: 7, height: 7)
                                Text(rt.label)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(rt.available ? Theme.textPrimary : Theme.textSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.surfaceSunken, in: Capsule())
                            .help(rt.available ? "Detected locally" : "Install: \(rt.installHint ?? "")")
                        }
                    }
                }
            }
        }
    }

    // MARK: Tab 1 — Intelligence vs Size Explorer

    private func explorerSection(_ catalog: DiscoveryCatalogPayload) -> some View {
        let families = ["All"] + Array(Set(catalog.models.map(\.family))).sorted()
        let plotted = catalog.models.filter { m in
            guard m.benchmarks[yBenchmark.rawValue] != nil else { return false }
            if selectedFamily != "All" && m.family != selectedFamily { return false }
            if selectedBucket != "all" && m.sizeBucket != selectedBucket { return false }
            if onlyCompatible && !m.compatibility.canLoad { return false }
            return true
        }
        let paretoSet: Set<String> = {
            guard showPareto, xMetric == .sizeGB, let pk = yBenchmark.paretoKey else { return [] }
            return Set(catalog.pareto[pk] ?? [])
        }()
        let paretoPoints = plotted
            .filter { paretoSet.contains($0.id) }
            .sorted { xValue(for: $0) < xValue(for: $1) }
        let selectedModel = plotted.first(where: { $0.id == selectedModelID }) ?? plotted.first

        return VStack(alignment: .leading, spacing: 14) {
            SectionCard(
                title: "Intelligence vs. Resource Explorer",
                subtitle: "Each benchmark is plotted separately with verified provenance — unverified models are never assigned invented scores."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Picker("Benchmark (Y)", selection: $yBenchmark) {
                            ForEach(BenchmarkMetric.allCases) { b in
                                Text(b.title).tag(b)
                            }
                        }
                        .frame(maxWidth: 260)

                        Picker("Resource (X)", selection: $xMetric) {
                            ForEach(XMetric.allCases) { x in
                                Text(x.rawValue).tag(x)
                            }
                        }
                        .frame(maxWidth: 210)

                        Picker("Family", selection: $selectedFamily) {
                            ForEach(families, id: \.self) { f in
                                Text(f).tag(f)
                            }
                        }
                        .frame(maxWidth: 150)

                        Toggle("Pareto Frontier", isOn: $showPareto)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))

                        Toggle("Fits This Mac", isOn: $onlyCompatible)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))
                    }

                    // 11 Size Bucket Filter Strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            bucketPill(id: "all", label: "All 11 Sizes")
                            ForEach(catalog.sizeBuckets) { b in
                                bucketPill(id: b.id, label: b.label)
                            }
                        }
                    }

                    if plotted.isEmpty {
                        Text("No models with verified \(yBenchmark.title) scores match the current filters.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.vertical, 16)
                    } else {
                        Chart {
                            if showPareto && paretoPoints.count >= 2 {
                                ForEach(paretoPoints) { m in
                                    LineMark(
                                        x: .value(xMetric.rawValue, xValue(for: m)),
                                        y: .value(yBenchmark.title, m.benchmarks[yBenchmark.rawValue]?.score ?? 0)
                                    )
                                    .foregroundStyle(Theme.gold.opacity(0.75))
                                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                                }
                            }
                            ForEach(plotted) { m in
                                let score = m.benchmarks[yBenchmark.rawValue]?.score ?? 0
                                let isPareto = paretoSet.contains(m.id)
                                let isSelected = (m.id == selectedModel?.id)
                                PointMark(
                                    x: .value(xMetric.rawValue, xValue(for: m)),
                                    y: .value(yBenchmark.title, score)
                                )
                                .foregroundStyle(by: .value("Family", m.family))
                                .symbolSize(isSelected ? 150 : (isPareto ? 105 : 70))
                                .annotation(position: .top, spacing: 3) {
                                    if isPareto || isSelected {
                                        Text(m.name)
                                            .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? Theme.gold : Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .chartXAxisLabel(xMetric.rawValue)
                        .chartYAxisLabel(yBenchmark.title)
                        .frame(height: 290)
                        .padding(.top, 6)

                        // Interactive model selector chips
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(plotted) { m in
                                    let active = (m.id == selectedModel?.id)
                                    Button {
                                        selectedModelID = m.id
                                    } label: {
                                        HStack(spacing: 4) {
                                            if paretoSet.contains(m.id) {
                                                Image(systemName: "star.fill")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(Theme.gold)
                                            }
                                            Text(m.name)
                                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(active ? Theme.accent.opacity(0.22) : Theme.surfaceSunken, in: Capsule())
                                        .overlay(Capsule().strokeBorder(active ? Theme.accent : Theme.separator.opacity(0.6)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if let m = selectedModel, let bench = m.benchmarks[yBenchmark.rawValue] {
                            selectedModelInspector(m, benchmark: bench, isPareto: paretoSet.contains(m.id))
                        }
                    }
                }
            }
        }
    }

    private func selectedModelInspector(_ m: DiscoveryModel, benchmark: DiscoveryBenchmark, isPareto: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(m.name)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        StatusPill(text: m.compatibility.state.uppercased(), color: m.compatibility.badgeColor)
                        StatusPill(text: benchmark.sourceType.uppercased(), color: Theme.vizCyan)
                        if isPareto {
                            StatusPill(text: "PARETO OPTIMAL", color: Theme.gold)
                        }
                    }
                    Text("\(m.publisher) · \(m.architecture) · \(m.quantFormat) \(m.quantLevel) · License: \(m.license)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Button(compareIDs.contains(m.id) ? "In Compare" : "+ Compare") {
                        toggleCompare(m.id)
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button {
                        downloader.downloadCustom(repoID: m.repoID, category: m.sectionCategory())
                        app.toast = "Queued download for \(m.name)"
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                }
            }

            HStack(spacing: 14) {
                metricChip("Score (\(yBenchmark.title))", String(format: "%.1f", benchmark.score))
                metricChip("Download Size", String(format: "%.1f GB", m.sizeGB))
                metricChip("Params (Active/Total)", m.isMoE ? "\(m.paramsActiveB)B / \(m.paramsTotalB)B MoE" : "\(m.paramsTotalB)B Dense")
                metricChip("Est. Runtime RAM", String(format: "%.1f GB", m.compatibility.estimatedRuntimeRamGB))
                metricChip("Context", "\(m.contextWindow / 1024)K")
            }

            Text("Source: \(benchmark.sourceName) (\(benchmark.date)) — \(benchmark.note ?? "")")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Text("Hardware Fit: \(m.compatibility.explanation)")
                .font(.system(size: 12))
                .foregroundStyle(m.compatibility.badgeColor)
        }
        .padding(12)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator.opacity(0.8)))
    }

    // MARK: Tab 2 — 2 to 5 Model Comparison

    private func compareSection(_ catalog: DiscoveryCatalogPayload) -> some View {
        let compared = compareIDs.compactMap { cid in catalog.models.first(where: { $0.id == cid }) }

        return SectionCard(
            title: "Side-by-Side Model Comparison (\(compared.count)/5)",
            subtitle: "Compare 2 to 5 models across file size, active vs. total parameters, estimated RAM, hardware fit, license, and verified benchmarks."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(catalog.models) { m in
                            let selected = compareIDs.contains(m.id)
                            Button {
                                toggleCompare(m.id)
                            } label: {
                                Text(selected ? "✓ \(m.name)" : "+ \(m.name)")
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.black : Theme.textPrimary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(selected ? Theme.gold : Theme.surfaceSunken, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if compared.count < 2 {
                    Text("Select at least 2 models above to compare side by side.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(compared) { m in
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Text(m.name)
                                            .font(.system(size: 13, weight: .bold))
                                            .lineLimit(2)
                                        Spacer()
                                        Button {
                                            toggleCompare(m.id)
                                        } label: {
                                            Image(systemName: "xmark.circle")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    StatusPill(text: m.compatibility.state.uppercased(), color: m.compatibility.badgeColor)
                                    Divider().opacity(0.4)
                                    compareRow("Size", String(format: "%.1f GB (%@)", m.sizeGB, m.sizeBucket))
                                    compareRow("Params", m.isMoE ? "\(m.paramsActiveB)B / \(m.paramsTotalB)B" : "\(m.paramsTotalB)B Dense")
                                    compareRow("Quant", "\(m.quantFormat) \(m.quantLevel)")
                                    compareRow("Est. RAM", String(format: "%.1f GB", m.compatibility.estimatedRuntimeRamGB))
                                    compareRow("Context", "\(m.contextWindow / 1024)K")
                                    compareRow("License", m.license)
                                    Divider().opacity(0.4)
                                    compareRow("MMLU-Pro", scoreLabel(m.benchmarks["mmlu_pro"]))
                                    compareRow("GPQA", scoreLabel(m.benchmarks["gpqa"]))
                                    compareRow("LiveCodeBench", scoreLabel(m.benchmarks["livecodebench"]))
                                    compareRow("AIME", scoreLabel(m.benchmarks["aime"]))
                                    compareRow("SWE-bench", scoreLabel(m.benchmarks["swe_bench"]))
                                    compareRow("OpenEvals", scoreLabel(m.benchmarks["local_llm_index"]))
                                    Spacer(minLength: 4)
                                    Button {
                                        downloader.downloadCustom(repoID: m.repoID, category: m.sectionCategory())
                                        app.toast = "Queued download for \(m.name)"
                                    } label: {
                                        Label("Download", systemImage: "arrow.down.circle.fill")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(GoldButtonStyle())
                                }
                                .padding(11)
                                .frame(width: 230)
                                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.separator.opacity(0.75)))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Tab 3 — Live Hugging Face Discovery & Variant Inspector

    private func liveHFSection() -> some View {
        SectionCard(
            title: "Live Hugging Face Hub Discovery & Quantization Inspector",
            subtitle: "Search live Hugging Face repositories, inspect actual GGUF/MLX files and exact byte sizes, and download directly."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Search Hugging Face (e.g. Gemma 4, Muse Glimmer, Qwen3.6, DeepSeek GGUF)…", text: $store.hfQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await store.searchHF() } }
                    Button {
                        Task { await store.searchHF() }
                    } label: {
                        Label(store.hfSearching ? "Searching…" : "Search Live HF", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(store.hfSearching)
                }

                if !store.hfSource.isEmpty {
                    Text("Source: \(store.hfSource) · \(store.hfResults.count) repositories")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                if let err = store.hfError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.warning)
                }

                ForEach(store.hfResults) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.repoID)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("\(item.format) · \(item.pipelineTag) · License: \(item.license) · \(item.downloads) downloads · \(item.likes) likes")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Button("Inspect Variants") {
                                Task { await store.inspectVariants(repoID: item.repoID) }
                            }
                            .buttonStyle(QuietButtonStyle())
                            Button {
                                downloader.downloadCustom(repoID: item.repoID, category: .llm)
                                app.toast = "Queued download for \(item.repoID)"
                            } label: {
                                Label("Download", systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(GoldButtonStyle())
                        }

                        if store.inspectingRepoID == item.repoID {
                            if store.variantsLoading {
                                ProgressView("Fetching actual GGUF/MLX file sizes…")
                                    .controlSize(.small)
                            } else if let resp = store.variantsResponse {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Resolved \(resp.variants.count) downloadable variant(s) (\(resp.source)):")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Theme.vizCyan)
                                    ForEach(resp.variants.prefix(12)) { v in
                                        HStack {
                                            Text(v.quantLevel)
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Theme.accent.opacity(0.16), in: Capsule())
                                            Text(v.filename)
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(String(format: "%.2f GB", v.sizeGB))
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(Theme.textPrimary)
                                        }
                                    }
                                }
                                .padding(8)
                                .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .padding(10)
                    .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: Helpers

    private func xValue(for m: DiscoveryModel) -> Double {
        switch xMetric {
        case .sizeGB: return m.sizeGB
        case .paramsB: return m.paramsTotalB
        case .runtimeRamGB: return m.compatibility.estimatedRuntimeRamGB
        }
    }

    private func bucketPill(id: String, label: String) -> some View {
        let active = (selectedBucket == id)
        return Button {
            selectedBucket = id
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Color.black : Theme.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? Theme.gold : Theme.surfaceSunken, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func metricChip(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Theme.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
    }

    private func compareRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
    }

    private func scoreLabel(_ b: DiscoveryBenchmark?) -> String {
        guard let b else { return "Not evaluated" }
        return String(format: "%.1f (%@)", b.score, b.sourceType)
    }

    private func toggleCompare(_ id: String) {
        if let idx = compareIDs.firstIndex(of: id) {
            compareIDs.remove(at: idx)
        } else if compareIDs.count < 5 {
            compareIDs.append(id)
        }
    }
}

import AppKit
import Foundation
import SwiftUI

// MARK: - Top Hugging Face Model Recommendations (Integrated into Downloads Hub)

struct HFRecommendedModel: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let family: String
    let repo: String
    let sizeGB: Double
    let runtimeRamGB: Double?
    let sizeBucket: String
    let category: String
    let license: String
    let architecture: String?
    let paramsTotalB: Double?
    let paramsActiveB: Double?
    let optionalComponents: String?
    let tierRank: Int?
    let recommendationLabel: String?
    let provenanceType: String?
    let performanceHint: String?
    let compatibility: HFCompatibility?

    enum CodingKeys: String, CodingKey {
        case id, name, family, category, license, architecture, compatibility
        case repo = "repo_id"
        case sizeGB = "size_gb"
        case runtimeRamGB = "runtime_ram_gb"
        case sizeBucket = "size_bucket"
        case paramsTotalB = "params_total_b"
        case paramsActiveB = "params_active_b"
        case optionalComponents = "optional_components"
        case tierRank = "tier_rank"
        case recommendationLabel = "recommendation_label"
        case provenanceType = "provenance_type"
        case performanceHint = "performance_hint"
    }

    var sectionCategory: SectionModelCategory {
        switch category.lowercased() {
        case "coding": return .coding
        case "reasoning": return .reasoning
        case "tool_calling": return .toolCalling
        case "math": return .math
        case "multimodal": return .multimodal
        case "uncensored": return .uncensored
        case "image": return .image
        case "video": return .video
        case "voice": return .voice
        case "transcription": return .transcription
        case "music": return .music
        case "3d", "threed": return .threeD
        default: return .llm
        }
    }

    func toDownloadableModel() -> DownloadableSectionModel {
        let ramGB = runtimeRamGB ?? (sizeGB * 1.35)
        let minRam = max(8, Int(ramGB.rounded(.up)))
        let recRam = max(minRam, Int((ramGB * 1.25).rounded(.up)))
        let quant = repo.lowercased().contains("mlx") ? "MLX" : (repo.lowercased().contains("nvfp4") ? "NVFP4" : "GGUF")
        return DownloadableSectionModel(
            name: name,
            repoID: repo,
            category: sectionCategory,
            parameters: family,
            sizeHint: String(format: "%.1f GB", sizeGB),
            sizeGB: sizeGB,
            quantization: quant,
            minRamGB: minRam,
            recommendedRamGB: recRam,
            performanceHint: performanceHint ?? "Verified HF benchmark model",
            bestLaptopHint: "\(recRam) GB+ Unified RAM",
            tierBadge: (recommendationLabel ?? sizeBucket).uppercased(),
            summary: compatibility?.explanation ?? repo
        )
    }
}

struct HFCompatibility: Decodable, Sendable {
    let state: String
    let explanation: String?
}

struct HFCategoryRanking: Decodable, Identifiable, Sendable {
    let id: String
    let label: String
    let symbol: String?
    let subtitle: String?
    let rankedModelIDs: [String]

    enum CodingKeys: String, CodingKey {
        case id, label, symbol, subtitle
        case rankedModelIDs = "ranked_model_ids"
    }
}

struct HFDiscoveryPayload: Decodable, Sendable {
    let hardware: DiscoveryHardware
    let models: [HFRecommendedModel]
    let categoryRankings: [HFCategoryRanking]?

    enum CodingKeys: String, CodingKey {
        case hardware, models
        case categoryRankings = "category_rankings"
    }
}

struct RankedHFEntry: Identifiable, Sendable {
    let model: HFRecommendedModel
    let displayRank: Int?
    var id: String { "\(model.id)::\(displayRank ?? 0)" }
}

@MainActor
final class TopHFRecommendationsStore: ObservableObject {
    enum BrowseMode: String, CaseIterable, Identifiable {
        case byCategory = "By Category Rank"
        case bySize = "By Size Range"
        var id: String { rawValue }
    }

    @Published var hardware: DiscoveryHardware?
    @Published var models: [HFRecommendedModel] = []
    @Published var categoryRankings: [HFCategoryRanking] = []
    @Published var browseMode: BrowseMode = .byCategory
    @Published var selectedRankingID: String = "coding"
    @Published var selectedBucket: String = "top"
    @Published var selectedCategory: String = "all"
    @Published var isLoading = false
    @Published var statusNote: String?

    let categories: [(id: String, label: String)] = [
        ("all", "All"), ("llm", "Text / LLM"), ("coding", "Coding"), ("reasoning", "Reasoning"),
        ("uncensored", "Uncensored"), ("image", "Image"), ("video", "Video"), ("voice", "Voice"),
        ("transcription", "Transcription"), ("music", "Music"), ("embedding", "Embeddings"), ("threed", "3D")
    ]

    let buckets: [(id: String, label: String)] = [
        ("top", "Top Picks"), ("0-2", "0–2 GB"), ("2-5", "2–5 GB"), ("5-7", "5–7 GB"),
        ("7-10", "7–10 GB"), ("10-14", "10–14 GB"), ("14-20", "14–20 GB"),
        ("20-24", "20–24 GB"), ("24-32", "24–32 GB"), ("32-48", "32–48 GB"),
        ("48-64", "48–64 GB"), ("64+", "64+ GB")
    ]

    var activeCategoryRanking: HFCategoryRanking? {
        categoryRankings.first { $0.id == selectedRankingID } ?? categoryRankings.first
    }

    var displayedEntries: [RankedHFEntry] {
        if browseMode == .byCategory, let ranking = activeCategoryRanking {
            let byID = Dictionary(uniqueKeysWithValues: models.map { ($0.id, $0) })
            var out: [RankedHFEntry] = []
            for (idx, mid) in ranking.rankedModelIDs.enumerated() {
                if let m = byID[mid] {
                    out.append(RankedHFEntry(model: m, displayRank: idx + 1))
                }
            }
            return out
        }

        let catFiltered: [HFRecommendedModel]
        if selectedCategory == "all" {
            catFiltered = models
        } else {
            catFiltered = models.filter { $0.category.lowercased() == selectedCategory }
        }
        if selectedBucket == "top" {
            if selectedCategory != "all" {
                return catFiltered
                    .sorted { ($0.tierRank ?? 99) < ($1.tierRank ?? 99) }
                    .map { RankedHFEntry(model: $0, displayRank: $0.tierRank) }
            }
            let topIDs: [String] = [
                "muse-glimmer-1.5-30b-ud-q4-k-xl", "bonsai-27b-ternary", "muse-glimmer-1.5-30b-unbound-int4",
                "gemma-4-26b-a4b-heretic-iq4-xs", "inkling-2-mini-q4-k-m", "bonsai-27b-1bit",
                "lfm3-1.7b-q4", "lfm3-omni-2b-mlx-4bit", "qwen3.5-9b-q4",
                "gemma-4-12b-unified-q4", "qwen3.6-27b-q4", "qwen4-35b-a3b-nvfp4",
                "qwen-image-2512", "flux2-klein-4b-q4", "ltx-2.5-22b",
                "hunyuanvideo-1.5", "chatterbox-tts", "qwen3-asr-1.7b",
                "acestep-v15-xl-turbo", "trellis-2"
            ]
            let byID = Dictionary(uniqueKeysWithValues: catFiltered.map { ($0.id, $0) })
            let ordered = topIDs.compactMap { byID[$0] }
            let list = ordered.isEmpty ? Array(catFiltered.prefix(16)) : ordered
            return list.map { RankedHFEntry(model: $0, displayRank: $0.tierRank) }
        }
        return catFiltered
            .filter { $0.sizeBucket == selectedBucket }
            .sorted { ($0.tierRank ?? 99) < ($1.tierRank ?? 99) }
            .map { RankedHFEntry(model: $0, displayRank: $0.tierRank) }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent("model_discovery.py")
        guard FileManager.default.fileExists(atPath: scriptURL.path) else {
            statusNote = "model_discovery.py not found"
            return
        }
        let data: Data? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                proc.arguments = ["python3", "-B", scriptURL.path, "catalog"]
                var env = ProcessInfo.processInfo.environment
                env["PYTHONDONTWRITEBYTECODE"] = "1"
                proc.environment = env
                let out = Pipe()
                let err = Pipe()
                proc.standardOutput = out
                proc.standardError = err
                do {
                    try proc.run()
                    let grp = DispatchGroup()
                    grp.enter()
                    DispatchQueue.global(qos: .utility).async {
                        _ = err.fileHandleForReading.readDataToEndOfFile()
                        grp.leave()
                    }
                    let bytes = out.fileHandleForReading.readDataToEndOfFile()
                    grp.wait()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0 ? bytes : nil)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
        guard let data, let payload = try? JSONDecoder().decode(HFDiscoveryPayload.self, from: data) else {
            statusNote = "Could not load Hugging Face recommendations catalog"
            return
        }
        hardware = payload.hardware
        models = payload.models
        categoryRankings = payload.categoryRankings ?? []
        if let first = categoryRankings.first, !categoryRankings.contains(where: { $0.id == selectedRankingID }) {
            selectedRankingID = first.id
        }
    }
}

struct TopHFRecommendationsSection: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var store = TopHFRecommendationsStore()
    @ObservedObject private var downloader = SectionModelDownloader.shared

    var body: some View {
        SectionCard(
            title: "Top Recommended Models (Hugging Face Research)",
            subtitle: hardwareSubtitle
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Picker("", selection: $store.browseMode) {
                        ForEach(TopHFRecommendationsStore.BrowseMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)

                    Spacer()
                    Text(store.browseMode == .byCategory
                         ? "\(store.categoryRankings.count) task & modality leaderboards"
                         : "11 granular size buckets · Dec 25, 2026")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }

                if store.browseMode == .byCategory {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.categoryRankings) { cat in
                                let selected = store.selectedRankingID == cat.id
                                Button {
                                    store.selectedRankingID = cat.id
                                } label: {
                                    HStack(spacing: 4) {
                                        if let sym = cat.symbol, !sym.isEmpty {
                                            Image(systemName: sym).font(.system(size: 11))
                                        }
                                        Text(cat.label)
                                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule().fill(selected ? Theme.gold : Theme.surfaceSunken)
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(selected ? Theme.gold : Theme.separator, lineWidth: 0.7)
                                    )
                                    .foregroundStyle(selected ? Color.black : Theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 1)
                    }

                    if let active = store.activeCategoryRanking, let sub = active.subtitle, !sub.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: active.symbol ?? "trophy.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.gold)
                            Text(sub)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.categories, id: \.id) { cat in
                                let selected = store.selectedCategory == cat.id
                                Button(cat.label) {
                                    store.selectedCategory = cat.id
                                }
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(selected ? Theme.vizCyan.opacity(0.22) : Theme.surfaceSunken)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? Theme.vizCyan : Theme.separator, lineWidth: 0.7)
                                )
                                .foregroundStyle(selected ? Theme.vizCyan : Theme.textSecondary)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 1)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.buckets, id: \.id) { bucket in
                                let selected = store.selectedBucket == bucket.id
                                Button(bucket.label) {
                                    store.selectedBucket = bucket.id
                                }
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(selected ? Theme.accent.opacity(0.22) : Theme.surfaceSunken)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? Theme.accent : Theme.separator, lineWidth: 0.7)
                                )
                                .foregroundStyle(selected ? Theme.accent : Theme.textSecondary)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                }
            }

            if store.isLoading {
                ProgressView("Loading verified Hugging Face recommendations…")
                    .controlSize(.small)
                    .padding(.vertical, 8)
            } else if let note = store.statusNote, store.models.isEmpty {
                Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else if store.displayedEntries.isEmpty {
                Text("No models in this filter. Switch Size Bucket to Top Picks or another range.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, 6)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(store.displayedEntries) { entry in
                        modelRow(entry.model, rank: entry.displayRank)
                    }
                }
            }
        }
        .task { await store.load() }
    }

    private var hardwareSubtitle: String {
        if let hw = store.hardware {
            return "\(hw.cpuModel) · \(String(format: "%.0f", hw.ramTotalGB)) GB Unified RAM · Ranked by Category & Size Range"
        }
        return "Curated from OpenEvals Local LLM Leaderboard & official Hugging Face model cards across categories & 11 size buckets"
    }

    private func rankBadgeColor(_ rank: Int) -> Color {
        switch rank {
        case 1: return Theme.gold
        case 2: return Color(red: 0.78, green: 0.82, blue: 0.88)
        case 3: return Color(red: 0.82, green: 0.56, blue: 0.34)
        default: return Theme.vizCyan.opacity(0.85)
        }
    }

    private func modelRow(_ model: HFRecommendedModel, rank: Int?) -> some View {
        let downloadable = model.toDownloadableModel()
        let taskState = downloader.states[downloadable.id] ?? SectionDownloadTaskState()
        let installed = downloader.installedIDs.contains(downloadable.id) || downloader.isInstalledOnDisk(downloadable)
        let fitState = model.compatibility?.state ?? "Unknown"
        let fitLow = fitState.lowercased()
        let fitColor: Color = {
            if fitLow.contains("excellent") || fitLow.contains("good") || fitLow.contains("comfortable") { return Theme.success }
            if fitLow.contains("tight") || fitLow.contains("quant") { return Theme.warning }
            if fitLow.contains("offload") || fitLow.contains("tier") { return Theme.vizPurple }
            return Theme.failure
        }()
        let ramGB = model.runtimeRamGB ?? (model.sizeGB * 1.35)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if let rank {
                            Text("#\(rank)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(rankBadgeColor(rank), in: Capsule())
                        }
                        Text(model.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        if let badge = model.recommendationLabel, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.accent.opacity(0.14), in: Capsule())
                        }
                        Text(model.license)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Theme.surfaceSunken, in: Capsule())
                        if installed {
                            StatusPill(text: "INSTALLED", color: Theme.success)
                        }
                    }
                    Text("\(model.repo) · File: \(String(format: "%.1f", model.sizeGB)) GB · Runtime RAM: ~\(String(format: "%.1f", ramGB)) GB · \(model.architecture ?? model.sizeBucket)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let hint = model.performanceHint ?? model.compatibility?.explanation, !hint.isEmpty {
                        Text(hint)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                    if let extras = model.optionalComponents, !extras.isEmpty {
                        Text("Optional add-ons: \(extras)")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.vizCyan)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                StatusPill(text: fitState.uppercased(), color: fitColor)

                HStack(spacing: 6) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.repo, forType: .string)
                        state.toast = "Copied \(model.repo)"
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .controlSize(.small)
                    .help("Copy Hugging Face repo ID (\(model.repo))")

                    switch taskState.phase {
                    case .downloading:
                        ProgressView().controlSize(.small)
                        Button("Pause") { downloader.pause(downloadable) }
                            .buttonStyle(QuietButtonStyle())
                            .controlSize(.small)
                        Button("Cancel") { downloader.cancel(downloadable) }
                            .buttonStyle(QuietButtonStyle())
                            .controlSize(.small)
                    case .paused:
                        Button("Resume") { downloader.resume(downloadable) }
                            .buttonStyle(GoldButtonStyle())
                            .controlSize(.small)
                        Button("Cancel") { downloader.cancel(downloadable) }
                            .buttonStyle(QuietButtonStyle())
                            .controlSize(.small)
                    case .failed:
                        Button("Retry") {
                            downloader.download(downloadable) {
                                Task { await state.refresh() }
                            }
                        }
                        .buttonStyle(GoldButtonStyle())
                        .controlSize(.small)
                    case .completed, .idle, .cancelled:
                        if installed {
                            Button("Verify") { downloader.verifyIntegrity(downloadable) }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                            Button("Remove") { downloader.removeInstalled(downloadable) }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                        } else {
                            Button {
                                downloader.download(downloadable) {
                                    Task { await state.refresh() }
                                }
                            } label: {
                                Label("Download", systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(GoldButtonStyle())
                            .controlSize(.small)
                        }
                    }
                }
            }

            if taskState.phase == .downloading {
                ProgressView()
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                if !taskState.lastLine.isEmpty {
                    Text(taskState.lastLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            } else if !taskState.lastLine.isEmpty && taskState.phase != .idle {
                Text(taskState.lastLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle({
                        if case .failed = taskState.phase { return Theme.failure }
                        return Theme.success
                    }())
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(installed ? Theme.success.opacity(0.4) : Theme.separator, lineWidth: 0.6)
        )
    }
}

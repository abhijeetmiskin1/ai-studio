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
    let recommendationLabel: String?
    let provenanceType: String?
    let performanceHint: String?
    let compatibility: HFCompatibility?

    enum CodingKeys: String, CodingKey {
        case id, name, family, category, license, compatibility
        case repo = "repo_id"
        case sizeGB = "size_gb"
        case runtimeRamGB = "runtime_ram_gb"
        case sizeBucket = "size_bucket"
        case recommendationLabel = "recommendation_label"
        case provenanceType = "provenance_type"
        case performanceHint = "performance_hint"
    }
}

struct HFCompatibility: Decodable, Sendable {
    let state: String
    let explanation: String?
}

struct HFDiscoveryPayload: Decodable, Sendable {
    let hardware: DiscoveryHardware
    let models: [HFRecommendedModel]
}

@MainActor
final class TopHFRecommendationsStore: ObservableObject {
    @Published var hardware: DiscoveryHardware?
    @Published var models: [HFRecommendedModel] = []
    @Published var selectedBucket: String = "top"
    @Published var isLoading = false
    @Published var statusNote: String?

    let buckets: [(id: String, label: String)] = [
        ("top", "Top Picks"), ("0-2", "0–2 GB"), ("2-5", "2–5 GB"), ("5-7", "5–7 GB"),
        ("7-10", "7–10 GB"), ("10-14", "10–14 GB"), ("14-20", "14–20 GB"),
        ("20-24", "20–24 GB"), ("24-32", "24–32 GB"), ("32-48", "32–48 GB"),
        ("48-64", "48–64 GB"), ("64+", "64+ GB")
    ]

    var filteredModels: [HFRecommendedModel] {
        if selectedBucket == "top" {
            let picks = models.filter { m in
                let label = (m.recommendationLabel ?? "").lowercased()
                return !label.isEmpty && (m.sizeBucket == "0-2" || m.sizeBucket == "2-5" || m.sizeBucket == "5-7" || m.sizeBucket == "7-10" || m.sizeBucket == "14-20")
            }
            return Array(picks.prefix(12))
        }
        return models.filter { $0.sizeBucket == selectedBucket }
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
                proc.arguments = ["python3", scriptURL.path, "catalog"]
                let out = Pipe()
                proc.standardOutput = out
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    let bytes = out.fileHandleForReading.readDataToEndOfFile()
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
    }
}

struct TopHFRecommendationsSection: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var store = TopHFRecommendationsStore()

    var body: some View {
        SectionCard(
            title: "Top Recommended Models (Hugging Face Research)",
            subtitle: hardwareSubtitle
        ) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.buckets, id: \.id) { bucket in
                        let selected = store.selectedBucket == bucket.id
                        Button(bucket.label) {
                            store.selectedBucket = bucket.id
                        }
                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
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
                .padding(.vertical, 2)
            }

            if store.isLoading {
                ProgressView("Loading verified Hugging Face recommendations…")
                    .controlSize(.small)
                    .padding(.vertical, 8)
            } else if let note = store.statusNote, store.models.isEmpty {
                Text(note).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(store.filteredModels) { model in
                        modelRow(model)
                    }
                }
            }
        }
        .task { await store.load() }
    }

    private var hardwareSubtitle: String {
        if let hw = store.hardware {
            return "\(hw.cpuModel) · \(String(format: "%.0f", hw.ramTotalGB)) GB Unified RAM · File size vs. realistic Runtime RAM (weights + KV cache)"
        }
        return "Curated from OpenEvals Local LLM Leaderboard & official Hugging Face model cards across 11 size buckets"
    }

    private func modelRow(_ model: HFRecommendedModel) -> some View {
        let fitState = model.compatibility?.state ?? "Unknown"
        let fitLow = fitState.lowercased()
        let fitColor: Color = {
            if fitLow.contains("excellent") || fitLow.contains("good") || fitLow.contains("comfortable") { return Theme.success }
            if fitLow.contains("tight") || fitLow.contains("quant") { return Theme.warning }
            if fitLow.contains("offload") || fitLow.contains("tier") { return Theme.vizPurple }
            return Theme.failure
        }()
        let ramGB = model.runtimeRamGB ?? (model.sizeGB * 1.35)

        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(model.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if let badge = model.recommendationLabel, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                    }
                    Text(model.license)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Theme.surfaceSunken, in: Capsule())
                }
                Text("\(model.repo) · File: \(String(format: "%.1f", model.sizeGB)) GB · Runtime RAM: ~\(String(format: "%.1f", ramGB)) GB · \(model.sizeBucket)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let hint = model.performanceHint ?? model.compatibility?.explanation, !hint.isEmpty {
                    Text(hint)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            StatusPill(text: fitState.uppercased(), color: fitColor)
            Button("Copy Repo") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.repo, forType: .string)
                state.toast = "Copied \(model.repo) — paste into Download Hub or LM Studio"
            }
            .buttonStyle(QuietButtonStyle())
            .controlSize(.small)
        }
        .padding(10)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.6))
    }
}

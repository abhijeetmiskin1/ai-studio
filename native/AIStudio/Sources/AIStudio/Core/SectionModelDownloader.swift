import AppKit
import Darwin
import Foundation
import SwiftUI

enum SectionModelCategory: String, CaseIterable, Identifiable {
    case image = "Image"
    case video = "Video"
    case voice = "Voice"
    case transcription = "Transcription"
    case music = "Music"
    case llm = "LLM"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .image: return "photo.artframe"
        case .video: return "film.fill"
        case .voice: return "waveform"
        case .transcription: return "text.bubble.fill"
        case .music: return "music.note"
        case .llm: return "cpu"
        }
    }

    var subfolder: String {
        switch self {
        case .image: return "Image"
        case .video: return "Video"
        case .voice: return "Voice"
        case .transcription: return "Transcription"
        case .music: return "Music"
        case .llm: return "LLM"
        }
    }

    var customPlaceholder: String {
        switch self {
        case .image: return "e.g. mflux-community/z-image-turbo-mflux-q4"
        case .video: return "e.g. mlx-community/Wan2.1-T2V-1.3B-8bit"
        case .voice: return "e.g. mlx-community/Kokoro-82M-bf16"
        case .transcription: return "e.g. mlx-community/whisper-large-v3-turbo-asr-4bit"
        case .music: return "e.g. mlx-community/ACE-Step-1.5-turbo-bf16"
        case .llm: return "e.g. bartowski/Qwen2.5-7B-Instruct-GGUF"
        }
    }
}

/// Live local Mac hardware profile used to match models to the user's laptop.
struct LocalMacProfile {
    let chipName: String
    let ramGB: Int
    let freeDiskGB: Int

    static let current: LocalMacProfile = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var chip = "Apple Silicon Mac"
        if size > 0 {
            var buf = [CChar](repeating: 0, count: size)
            if sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 {
                let raw = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty { chip = raw }
            }
        }
        let ramBytes = ProcessInfo.processInfo.physicalMemory
        let ramGB = max(1, Int((Double(ramBytes) / 1_073_741_824.0).rounded()))
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let freeBytes = (attrs?[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0
        let freeDiskGB = max(0, Int((freeBytes / 1_000_000_000.0).rounded()))
        return LocalMacProfile(chipName: chip, ramGB: ramGB, freeDiskGB: freeDiskGB)
    }()

    var tierLabel: String {
        switch ramGB {
        case ..<12: return "8 GB Compact Laptop"
        case 12..<20: return "16 GB Standard Mac"
        case 20..<30: return "24 GB Creator Mac"
        default: return "\(ramGB) GB Pro / Workstation Mac"
        }
    }
}

enum LaptopFitLevel {
    case ideal
    case good
    case tight
    case heavy

    var label: String {
        switch self {
        case .ideal: return "BEST FOR THIS MAC"
        case .good: return "GREAT FIT"
        case .tight: return "TIGHT RAM"
        case .heavy: return "NEEDS MORE RAM"
        }
    }

    var color: Color {
        switch self {
        case .ideal: return Theme.success
        case .good: return Theme.vizCyan
        case .tight: return Theme.warning
        case .heavy: return Theme.failure
        }
    }
}

struct DownloadableSectionModel: Identifiable, Hashable {
    let id: String
    let name: String
    let repoID: String
    let category: SectionModelCategory
    let parameters: String
    let sizeHint: String
    let sizeGB: Double
    let quantization: String
    let minRamGB: Int
    let recommendedRamGB: Int
    let performanceHint: String
    let bestLaptopHint: String
    let tierBadge: String
    let summary: String
    let externalRelativeDir: String?
    let scriptName: String?

    init(
        id: String? = nil,
        name: String,
        repoID: String,
        category: SectionModelCategory,
        parameters: String,
        sizeHint: String,
        sizeGB: Double,
        quantization: String,
        minRamGB: Int,
        recommendedRamGB: Int,
        performanceHint: String,
        bestLaptopHint: String,
        tierBadge: String,
        summary: String,
        externalRelativeDir: String? = nil,
        scriptName: String? = nil
    ) {
        self.id = id ?? "\(category.rawValue.lowercased())::\(repoID)"
        self.name = name
        self.repoID = repoID
        self.category = category
        self.parameters = parameters
        self.sizeHint = sizeHint
        self.sizeGB = sizeGB
        self.quantization = quantization
        self.minRamGB = minRamGB
        self.recommendedRamGB = recommendedRamGB
        self.performanceHint = performanceHint
        self.bestLaptopHint = bestLaptopHint
        self.tierBadge = tierBadge
        self.summary = summary
        self.externalRelativeDir = externalRelativeDir
        self.scriptName = scriptName
    }

    func fit(for mac: LocalMacProfile) -> LaptopFitLevel {
        if mac.ramGB >= recommendedRamGB {
            return minRamGB <= 8 && mac.ramGB <= 16 ? .ideal : (mac.ramGB >= recommendedRamGB ? .ideal : .good)
        }
        if mac.ramGB >= minRamGB {
            return (mac.ramGB - minRamGB) >= 4 ? .good : .tight
        }
        return .heavy
    }
}

struct SectionDownloadTaskState: Equatable {
    enum Phase: Equatable {
        case idle
        case downloading
        case completed
        case failed(String)
        case cancelled
    }

    var phase: Phase = .idle
    var lastLine: String = ""
    var startedAt: Date?
}

@MainActor
final class SectionModelDownloader: ObservableObject {
    static let shared = SectionModelDownloader()

    @Published var states: [String: SectionDownloadTaskState] = [:]
    @Published var installedIDs: Set<String> = []
    @Published var customModels: [SectionModelCategory: [DownloadableSectionModel]] = [:]

    private var processes: [String: Process] = [:]

    static let catalog: [SectionModelCategory: [DownloadableSectionModel]] = [
        .image: [
            DownloadableSectionModel(
                name: "Z-Image Turbo Q4",
                repoID: "mflux-community/z-image-turbo-mflux-q4",
                category: .image,
                parameters: "6B DiT",
                sizeHint: "3.8 GB",
                sizeGB: 3.8,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~8–15s per 512×512 (8 steps) · ~5.5 GB RAM",
                bestLaptopHint: "8 GB+ MacBook Air / Pro (M1–M4)",
                tierBadge: "FAST · DEFAULT",
                summary: "Best all-round on-device text-to-image model for fast creation."
            ),
            DownloadableSectionModel(
                name: "FLUX.2 Klein 4B Q4",
                repoID: "mflux-community/flux2-klein-4b-mflux-q4",
                category: .image,
                parameters: "4B DiT",
                sizeHint: "2.8 GB",
                sizeGB: 2.8,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~10–18s per edit (8–12 steps) · ~5 GB RAM",
                bestLaptopHint: "8 GB+ MacBook Air / Pro (M1–M4)",
                tierBadge: "IMAGE EDIT",
                summary: "Dedicated image-to-image editing, background swaps, and style transfer."
            ),
            DownloadableSectionModel(
                name: "FLUX.1 Schnell 4-bit",
                repoID: "dhairyashil/FLUX.1-schnell-mflux-4bit",
                category: .image,
                parameters: "12B DiT",
                sizeHint: "6.5 GB",
                sizeGB: 6.5,
                quantization: "4-bit MLX",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~14–28s per 1024×1024 (4 steps) · ~11 GB RAM",
                bestLaptopHint: "16–24 GB+ MacBook Pro (M2/M3/M4 Pro)",
                tierBadge: "HIGH DETAIL",
                summary: "Photorealistic 12B diffusion model for crisp 1024px artwork."
            ),
        ],
        .video: [
            DownloadableSectionModel(
                name: "Wan 2.1 T2V 1.3B (8-bit)",
                repoID: "mlx-community/Wan2.1-T2V-1.3B-8bit",
                category: .video,
                parameters: "1.3B DiT",
                sizeHint: "2.1 GB",
                sizeGB: 2.1,
                quantization: "8-bit MLX",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~45–90s per 25-frame clip · ~8–10 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro (M1–M4)",
                tierBadge: "LIGHTWEIGHT",
                summary: "Easiest local text-to-video model for 16 GB laptops via Shuttrr."
            ),
            DownloadableSectionModel(
                name: "FastMetal 5B QAD (720p MLX)",
                repoID: "FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers",
                category: .video,
                parameters: "5B DiT",
                sizeHint: "9.5 GB",
                sizeGB: 9.5,
                quantization: "INT8 MLX",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "3-step DMD native 720p · ~12–14 GB RAM",
                bestLaptopHint: "24 GB+ MacBook Pro (M2/M3/M4 Pro/Max)",
                tierBadge: "720P · 3-STEP",
                summary: "Native 704×1280 720p Apple Silicon video with optional RIFE boost.",
                externalRelativeDir: "Video/FastMetal-5B-QAD",
                scriptName: "fastmetal_fetch.sh"
            ),
            DownloadableSectionModel(
                name: "LTX-Video 0.9.5",
                repoID: "Lightricks/LTX-Video-0.9.5",
                category: .video,
                parameters: "2B DiT",
                sizeHint: "7.8 GB",
                sizeGB: 7.8,
                quantization: "bf16 Diffusers",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~60–120s per clip · ~11–13 GB RAM",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "CINEMATIC",
                summary: "Diffusers text-to-video pipeline with strong motion coherence.",
                externalRelativeDir: "Video/LTX-Video-0.9.5",
                scriptName: "ltx_fetch.sh"
            ),
        ],
        .voice: [
            DownloadableSectionModel(
                name: "Kokoro 82M (bf16)",
                repoID: "mlx-community/Kokoro-82M-bf16",
                category: .voice,
                parameters: "82M params",
                sizeHint: "330 MB",
                sizeGB: 0.33,
                quantization: "bf16 MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~8–15× realtime · <1 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "ULTRA FAST",
                summary: "Instant, tiny, natural English speech synthesis with minimal RAM."
            ),
            DownloadableSectionModel(
                name: "Qwen3-TTS 1.7B CustomVoice",
                repoID: "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit",
                category: .voice,
                parameters: "1.7B params",
                sizeHint: "1.2 GB",
                sizeGB: 1.2,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~2–4× realtime · ~2.5 GB RAM",
                bestLaptopHint: "8–16 GB+ MacBook Air / Pro",
                tierBadge: "EXPRESSIVE",
                summary: "Rich multi-voice neural speech with 9 expressive presets."
            ),
        ],
        .transcription: [
            DownloadableSectionModel(
                name: "Whisper Large V3 Turbo (4-bit)",
                repoID: "mlx-community/whisper-large-v3-turbo-asr-4bit",
                category: .transcription,
                parameters: "809M params",
                sizeHint: "500 MB",
                sizeGB: 0.5,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~15–25× realtime · ~1.2 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "COMPACT · FAST",
                summary: "Blazing-fast local speech-to-text with tiny memory footprint."
            ),
            DownloadableSectionModel(
                name: "Whisper Large V3 Turbo (fp16)",
                repoID: "mlx-community/whisper-large-v3-turbo-asr-fp16",
                category: .transcription,
                parameters: "809M params",
                sizeHint: "1.6 GB",
                sizeGB: 1.6,
                quantization: "fp16 MLX",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~10–18× realtime · ~2.5 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "MAX ACCURACY",
                summary: "Full-precision Whisper V3 Turbo for highest transcription fidelity."
            ),
        ],
        .music: [
            DownloadableSectionModel(
                name: "ACE-Step 1.5 Turbo (bf16)",
                repoID: "mlx-community/ACE-Step-1.5-turbo-bf16",
                category: .music,
                parameters: "3.5B params",
                sizeHint: "3.5 GB",
                sizeGB: 3.5,
                quantization: "bf16 MLX",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~12–25s per 15s track (8 steps) · ~7–9 GB RAM",
                bestLaptopHint: "16 GB+ Apple Silicon Mac",
                tierBadge: "INSTRUMENTAL",
                summary: "Full-band local instrumental music generation on Apple Silicon."
            ),
        ],
        .llm: [
            DownloadableSectionModel(
                name: "Gemma 3 4B IT (GGUF)",
                repoID: "lmstudio-community/gemma-3-4b-it-GGUF",
                category: .llm,
                parameters: "4B params",
                sizeHint: "2.8 GB",
                sizeGB: 2.8,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~55–95 tok/s · ~4 GB RAM",
                bestLaptopHint: "8 GB+ MacBook Air / Pro",
                tierBadge: "FAST · 8 GB MAC",
                summary: "Snappy everyday assistant that leaves plenty of RAM for other apps."
            ),
            DownloadableSectionModel(
                name: "Qwen 2.5 7B Instruct (GGUF)",
                repoID: "bartowski/Qwen2.5-7B-Instruct-GGUF",
                category: .llm,
                parameters: "7.6B params",
                sizeHint: "4.7 GB",
                sizeGB: 4.7,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~30–55 tok/s · ~6.5 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "BALANCED · CODING",
                summary: "Strong general chat, coding, and tool-calling sweet spot."
            ),
            DownloadableSectionModel(
                name: "DeepSeek R1 Distill Qwen 7B",
                repoID: "lmstudio-community/DeepSeek-R1-Distill-Qwen-7B-GGUF",
                category: .llm,
                parameters: "7.6B params",
                sizeHint: "4.7 GB",
                sizeGB: 4.7,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~28–50 tok/s · ~6.5 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "DEEP REASONING",
                summary: "Chain-of-thought math, logic, and multi-step problem solving."
            ),
            DownloadableSectionModel(
                name: "Qwen 2.5 Coder 14B (GGUF)",
                repoID: "bartowski/Qwen2.5-Coder-14B-Instruct-GGUF",
                category: .llm,
                parameters: "14.8B params",
                sizeHint: "9.0 GB",
                sizeGB: 9.0,
                quantization: "Q4_K_M",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~16–30 tok/s · ~11.5 GB RAM",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "PRO CODING",
                summary: "Heavyweight local coding & architecture model for 24 GB+ Macs."
            ),
        ],
    ]

    func models(for category: SectionModelCategory) -> [DownloadableSectionModel] {
        (Self.catalog[category] ?? []) + (customModels[category] ?? [])
    }

    func refreshInstalledStatus(for category: SectionModelCategory) {
        let items = models(for: category)
        for item in items {
            if isInstalledOnDisk(item) {
                installedIDs.insert(item.id)
            } else {
                installedIDs.remove(item.id)
            }
        }
    }

    func installedLocation(for model: DownloadableSectionModel) -> URL? {
        let fm = FileManager.default
        if let rel = model.externalRelativeDir {
            let extPath = StudioPaths.externalModelsRoot.appendingPathComponent(rel)
            if hasNonEmptyFiles(at: extPath, fm: fm) { return extPath }
        }
        let slug = sanitizeSlug(model.repoID)
        let extCustom = StudioPaths.externalModelsRoot
            .appendingPathComponent(model.category.subfolder)
            .appendingPathComponent(slug)
        if hasNonEmptyFiles(at: extCustom, fm: fm) { return extCustom }

        let hfFolder = "models--" + model.repoID.replacingOccurrences(of: "/", with: "--")
        let hfSnap = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".cache/huggingface/hub")
            .appendingPathComponent(hfFolder)
            .appendingPathComponent("snapshots")
        if hasNonEmptyFiles(at: hfSnap, fm: fm) { return hfSnap }

        if model.category == .llm {
            let lmRoot = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent(".lmstudio/models")
            let direct = lmRoot.appendingPathComponent(model.repoID)
            if hasNonEmptyFiles(at: direct, fm: fm) { return direct }
            let imported = lmRoot.appendingPathComponent("local-imports").appendingPathComponent(slug)
            if hasNonEmptyFiles(at: imported, fm: fm) { return imported }
        }
        return nil
    }

    func isInstalledOnDisk(_ model: DownloadableSectionModel) -> Bool {
        installedLocation(for: model) != nil
    }

    private func hasNonEmptyFiles(at url: URL, fm: FileManager) -> Bool {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return false }
        guard let items = try? fm.contentsOfDirectory(atPath: url.path) else { return false }
        return items.contains { !$0.hasPrefix(".") }
    }

    private func sanitizeSlug(_ repoID: String) -> String {
        let cleaned = repoID.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return String(cleaned.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
    }

    func downloadCustom(repoID rawRepo: String, category: SectionModelCategory, onComplete: (@MainActor @Sendable () -> Void)? = nil) {
        let trimmed = rawRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains("/"), !trimmed.contains("..") else { return }
        let name = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        let model = DownloadableSectionModel(
            name: name,
            repoID: trimmed,
            category: category,
            parameters: "Custom",
            sizeHint: "HF Repo",
            sizeGB: 0,
            quantization: "Auto",
            minRamGB: 8,
            recommendedRamGB: 16,
            performanceHint: "Depends on model size & quantization",
            bestLaptopHint: "Verify RAM before loading",
            tierBadge: "CUSTOM HF",
            summary: trimmed
        )
        var list = customModels[category] ?? []
        if !list.contains(where: { $0.id == model.id }) &&
            !(Self.catalog[category] ?? []).contains(where: { $0.repoID.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            list.append(model)
            customModels[category] = list
        }
        download(model, onComplete: onComplete)
    }

    func cancel(_ model: DownloadableSectionModel) {
        if let proc = processes[model.id] {
            if proc.isRunning { proc.terminate() }
            processes.removeValue(forKey: model.id)
        }
        states[model.id] = SectionDownloadTaskState(phase: .cancelled, lastLine: "Download cancelled")
    }

    func download(_ model: DownloadableSectionModel, onComplete: (@MainActor @Sendable () -> Void)? = nil) {
        if let existing = states[model.id], existing.phase == .downloading { return }
        states[model.id] = SectionDownloadTaskState(
            phase: .downloading,
            lastLine: "Starting download for \(model.repoID)…",
            startedAt: Date()
        )

        let proc = Process()
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(home)/.lmstudio/bin:\(home)/.local/bin:\(basePath)"
        env["AI_STUDIO_ROOT"] = StudioPaths.dataRoot.path
        env["AI_STUDIO_SCRIPTS_DIR"] = StudioPaths.scriptsRoot.path
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let slug = sanitizeSlug(model.repoID)
        let targetDir: String
        if let rel = model.externalRelativeDir {
            targetDir = StudioPaths.externalModelsRoot.appendingPathComponent(rel).path
        } else if model.category == .llm {
            targetDir = URL(fileURLWithPath: home)
                .appendingPathComponent(".lmstudio/models/local-imports")
                .appendingPathComponent(slug).path
        } else {
            targetDir = ""
        }

        if let scriptName = model.scriptName {
            let scriptURL = StudioPaths.scriptsRoot.appendingPathComponent(scriptName)
            if FileManager.default.isExecutableFile(atPath: scriptURL.path) || FileManager.default.fileExists(atPath: scriptURL.path) {
                proc.executableURL = URL(fileURLWithPath: "/bin/bash")
                proc.arguments = [scriptURL.path]
            } else {
                configureHFDownload(proc: proc, model: model, targetDir: targetDir)
            }
        } else {
            configureHFDownload(proc: proc, model: model, targetDir: targetDir)
        }

        processes[model.id] = proc

        let modelID = model.id
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = chunk
                .replacingOccurrences(of: "\r", with: "\n")
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let latest = lines.last else { return }
            Task { @MainActor [weak self] in
                guard let self, var st = self.states[modelID], st.phase == .downloading else { return }
                st.lastLine = String(latest.prefix(160))
                self.states[modelID] = st
            }
        }

        proc.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.processes.removeValue(forKey: modelID)
                let wasCancelled = (self.states[modelID]?.phase == .cancelled)
                if wasCancelled { return }
                if finished.terminationStatus == 0 {
                    self.states[modelID] = SectionDownloadTaskState(
                        phase: .completed,
                        lastLine: "Downloaded and ready."
                    )
                    self.installedIDs.insert(modelID)
                    self.refreshInstalledStatus(for: model.category)
                    onComplete?()
                } else {
                    let prev = self.states[modelID]?.lastLine ?? "Download failed"
                    self.states[modelID] = SectionDownloadTaskState(
                        phase: .failed("Exit \(finished.terminationStatus): \(prev)"),
                        lastLine: prev
                    )
                }
            }
        }

        do {
            try proc.run()
        } catch {
            processes.removeValue(forKey: model.id)
            states[model.id] = SectionDownloadTaskState(
                phase: .failed(error.localizedDescription),
                lastLine: error.localizedDescription
            )
        }
    }

    private func configureHFDownload(proc: Process, model: DownloadableSectionModel, targetDir: String) {
        let isLLM = (model.category == .llm)
        let shellScript = """
        set -e
        REPO="$1"
        TARGET_DIR="$2"
        IS_LLM="$3"
        if [ "$IS_LLM" = "1" ]; then
          for cand in "$HOME/.lmstudio/bin/lms" "/Applications/LM Studio.app/Contents/Resources/app/.webpack/lms" "$HOME/Applications/LM Studio.app/Contents/Resources/app/.webpack/lms" "$(command -v lms 2>/dev/null || true)"; do
            if [ -n "$cand" ] && [ -x "$cand" ]; then
              echo "Downloading via LM Studio CLI: $REPO"
              "$cand" get "$REPO" -y && exit 0
              break
            fi
          done
        fi
        if command -v hf >/dev/null 2>&1; then
          echo "Downloading via hf CLI: $REPO"
          if [ -n "$TARGET_DIR" ]; then
            mkdir -p "$TARGET_DIR"
            exec hf download "$REPO" --local-dir "$TARGET_DIR"
          else
            exec hf download "$REPO"
          fi
        fi
        if command -v huggingface-cli >/dev/null 2>&1; then
          echo "Downloading via huggingface-cli: $REPO"
          if [ -n "$TARGET_DIR" ]; then
            mkdir -p "$TARGET_DIR"
            exec huggingface-cli download "$REPO" --local-dir "$TARGET_DIR"
          else
            exec huggingface-cli download "$REPO"
          fi
        fi
        echo "Downloading via Python huggingface_hub: $REPO"
        exec python3 - "$REPO" "$TARGET_DIR" << 'PYEOF'
        import sys, os
        repo, target = sys.argv[1], sys.argv[2]
        try:
            from huggingface_hub import snapshot_download
        except ImportError:
            sys.stderr.write("huggingface_hub is not installed. Run: pip3 install -U huggingface_hub\\n")
            sys.exit(2)
        kwargs = {"repo_id": repo}
        if target:
            os.makedirs(target, exist_ok=True)
            kwargs["local_dir"] = target
        path = snapshot_download(**kwargs)
        print("Saved to:", path)
        PYEOF
        """
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = ["-c", shellScript, "_", model.repoID, targetDir, isLLM ? "1" : "0"]
    }
}

/// Hardware-aware, structured model downloader card embedded inside each workspace tab.
struct SectionModelDownloadCard: View {
    private enum FilterMode: String, CaseIterable, Identifiable {
        case all = "All"
        case bestFit = "Best for My Mac"
        case installed = "Installed"
        var id: String { rawValue }
    }

    let category: SectionModelCategory
    var onModelDownloaded: (@MainActor @Sendable () -> Void)? = nil

    @ObservedObject private var downloader = SectionModelDownloader.shared
    @State private var expanded = false
    @State private var didInitExpand = false
    @State private var filter: FilterMode = .all
    @State private var customRepo = ""
    @State private var copiedRepoID: String?

    private let mac = LocalMacProfile.current

    private var allItems: [DownloadableSectionModel] {
        downloader.models(for: category)
    }

    private var filteredItems: [DownloadableSectionModel] {
        switch filter {
        case .all:
            return allItems
        case .bestFit:
            return allItems.filter {
                let f = $0.fit(for: mac)
                return f == .ideal || f == .good
            }
        case .installed:
            return allItems.filter { downloader.installedIDs.contains($0.id) }
        }
    }

    private var installedCount: Int {
        allItems.filter { downloader.installedIDs.contains($0.id) }.count
    }

    private var activeCount: Int {
        allItems.filter { downloader.states[$0.id]?.phase == .downloading }.count
    }

    var body: some View {
        SectionCard(
            title: "\(category.rawValue) Models · Download & Hardware Match",
            subtitle: "Specs, parameters, expected Apple Silicon performance, and 1-click download"
        ) {
            // Top summary + laptop hardware strip
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.vizCyan)
                    Text("\(mac.chipName) · \(mac.ramGB) GB RAM · \(mac.freeDiskGB) GB free")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.background.opacity(0.75), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.separator.opacity(0.8)))

                StatusPill(
                    text: "\(installedCount)/\(allItems.count) INSTALLED",
                    color: installedCount > 0 ? Theme.success : Theme.warning
                )
                if activeCount > 0 {
                    StatusPill(text: "\(activeCount) DOWNLOADING", color: Theme.accent)
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
                } label: {
                    Label(expanded ? "Hide Models" : "Browse & Download", systemImage: expanded ? "chevron.up" : "arrow.down.circle.fill")
                }
                .buttonStyle(QuietButtonStyle())
            }

            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    // Filter bar
                    HStack(spacing: 8) {
                        Picker("", selection: $filter) {
                            ForEach(FilterMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 300)

                        Spacer()
                        Text("Your Mac tier: \(mac.tierLabel)")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 2)

                    if filteredItems.isEmpty {
                        Text(filter == .installed
                             ? "No \(category.rawValue.lowercased()) models installed yet — switch to All or Best for My Mac to download."
                             : "No models match this filter for your Mac RAM tier.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(filteredItems) { model in
                            modelCard(model)
                        }
                    }

                    Divider().opacity(0.4)

                    // Custom Hugging Face Repo downloader
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Download Any Custom Hugging Face Model")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 8) {
                            TextField(category.customPlaceholder, text: $customRepo)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button {
                                let repo = customRepo
                                customRepo = ""
                                downloader.downloadCustom(repoID: repo, category: category, onComplete: onModelDownloaded)
                            } label: {
                                Label("Download Repo", systemImage: "arrow.down.to.line")
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(!customRepo.contains("/"))
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .onAppear {
            downloader.refreshInstalledStatus(for: category)
            if !didInitExpand {
                didInitExpand = true
                // Auto-expand when nothing is installed yet so new users immediately see what to download
                if installedCount == 0 {
                    expanded = true
                }
            }
        }
    }

    private func modelCard(_ model: DownloadableSectionModel) -> some View {
        let taskState = downloader.states[model.id] ?? SectionDownloadTaskState()
        let installed = downloader.installedIDs.contains(model.id)
        let fit = model.fit(for: mac)

        return VStack(alignment: .leading, spacing: 7) {
            // Row 1: Name, Badges, Primary Actions
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(model.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        StatusPill(text: model.tierBadge, color: Theme.accent)
                        StatusPill(text: fit.label, color: fit.color)
                        if installed {
                            StatusPill(text: "INSTALLED", color: Theme.success)
                        }
                    }
                    Text(model.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 8)

                // Clean action buttons
                HStack(spacing: 6) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.repoID, forType: .string)
                        copiedRepoID = model.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copiedRepoID == model.id { copiedRepoID = nil }
                        }
                    } label: {
                        Image(systemName: copiedRepoID == model.id ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .help("Copy Hugging Face repo ID (\(model.repoID))")

                    if installed, let loc = downloader.installedLocation(for: model) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([loc])
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .help("Reveal model in Finder")
                    }

                    switch taskState.phase {
                    case .downloading:
                        ProgressView().controlSize(.small)
                        Button("Cancel") { downloader.cancel(model) }
                            .buttonStyle(QuietButtonStyle())
                    case .completed:
                        Button("Verify") { downloader.download(model, onComplete: onModelDownloaded) }
                            .buttonStyle(QuietButtonStyle())
                    case .failed:
                        Button("Retry") { downloader.download(model, onComplete: onModelDownloaded) }
                            .buttonStyle(GoldButtonStyle())
                    case .idle, .cancelled:
                        if installed {
                            Button("Update") {
                                downloader.download(model, onComplete: onModelDownloaded)
                            }
                            .buttonStyle(QuietButtonStyle())
                        } else {
                            Button {
                                downloader.download(model, onComplete: onModelDownloaded)
                            } label: {
                                Label("Download", systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(GoldButtonStyle())
                        }
                    }
                }
            }

            // Row 2: Structured Specs Strip (Parameters, Size, Quant, Min RAM)
            HStack(spacing: 8) {
                specBadge(icon: "cpu", label: "Params", value: model.parameters)
                specBadge(icon: "internaldrive", label: "Size", value: model.sizeHint)
                specBadge(icon: "dial.medium", label: "Precision", value: model.quantization)
                specBadge(icon: "memorychip", label: "Min RAM", value: "\(model.minRamGB) GB+")
                Spacer(minLength: 0)
            }

            // Row 3: Performance & Laptop Match Guidance
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    Image(systemName: "speedometer")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.vizAmber)
                    Text("Performance: \(model.performanceHint)")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 4) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.vizCyan)
                    Text("Laptop: \(model.bestLaptopHint)")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            // Row 4: Live Download Progress / Error
            if taskState.phase == .downloading {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                    if !taskState.lastLine.isEmpty {
                        Text(taskState.lastLine)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            } else if !taskState.lastLine.isEmpty && taskState.phase != .idle {
                Text(taskState.lastLine)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(isError(taskState.phase) ? Theme.failure : Theme.success)
                    .lineLimit(2)
            }
        }
        .padding(11)
        .background(Theme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    installed ? Theme.success.opacity(0.35)
                        : (fit == .ideal ? Theme.vizCyan.opacity(0.35) : Theme.separator.opacity(0.75)),
                    lineWidth: 1
                )
        )
    }

    private func specBadge(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
                .foregroundStyle(Theme.textTertiary)
            Text("\(label):")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func isError(_ phase: SectionDownloadTaskState.Phase) -> Bool {
        if case .failed = phase { return true }
        return false
    }
}

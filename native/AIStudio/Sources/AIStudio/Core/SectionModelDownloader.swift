import AppKit
import Darwin
import Foundation
import SwiftUI

enum SectionModelCategory: String, CaseIterable, Identifiable {
    case llm = "Text & Chat"
    case coding = "Coding"
    case reasoning = "Reasoning"
    case toolCalling = "Tool Calling"
    case uncensored = "Uncensored"
    case math = "Math & STEM"
    case multimodal = "Vision & Omni"
    case image = "Image"
    case video = "Video"
    case voice = "Voice"
    case transcription = "Transcription"
    case music = "Music"
    case threeD = "3D"

    var id: String { rawValue }

    static let llmTaskCategories: [SectionModelCategory] = [
        .llm, .coding, .reasoning, .toolCalling, .uncensored, .math, .multimodal
    ]

    var symbol: String {
        switch self {
        case .llm: return "bubble.left.and.text.bubble.right.fill"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .reasoning: return "brain.head.profile"
        case .toolCalling: return "wrench.and.screwdriver.fill"
        case .uncensored: return "flame.fill"
        case .math: return "function"
        case .multimodal: return "eye.fill"
        case .image: return "photo.artframe"
        case .video: return "film.fill"
        case .voice: return "waveform"
        case .transcription: return "text.bubble.fill"
        case .music: return "music.note"
        case .threeD: return "cube.transparent.fill"
        }
    }

    var subfolder: String {
        switch self {
        case .llm: return "LLM"
        case .coding: return "Coding"
        case .reasoning: return "Reasoning"
        case .toolCalling: return "ToolCalling"
        case .uncensored: return "Uncensored"
        case .math: return "Math"
        case .multimodal: return "Multimodal"
        case .image: return "Image"
        case .video: return "Video"
        case .voice: return "Voice"
        case .transcription: return "Transcription"
        case .music: return "Music"
        case .threeD: return "3D"
        }
    }

    var isLLMFamily: Bool {
        switch self {
        case .llm, .coding, .reasoning, .toolCalling, .uncensored, .math, .multimodal:
            return true
        default:
            return false
        }
    }

    var customPlaceholder: String {
        switch self {
        case .llm: return "e.g. unsloth/Muse-Glimmer-1.5-30B-GGUF"
        case .coding: return "e.g. InterpreticAI/Inkling-2-Mini-GGUF"
        case .reasoning: return "e.g. prism-ml/Ternary-Bonsai-27B-gguf"
        case .toolCalling: return "e.g. unsloth/Muse-Glimmer-1.5-30B-GGUF"
        case .uncensored: return "e.g. nokeepai/Muse-Glimmer-1.5-30B-Unbound-GGUF"
        case .math: return "e.g. unsloth/Qwen3.6-27B-GGUF"
        case .multimodal: return "e.g. LiquidAI/LFM3-Omni-2B-MLX-4bit"
        case .image: return "e.g. Qwen/Qwen-Image-2512"
        case .video: return "e.g. Lightricks/LTX-2.5"
        case .voice: return "e.g. ResembleAI/chatterbox"
        case .transcription: return "e.g. Qwen/Qwen3-ASR-1.7B-hf"
        case .music: return "e.g. ACE-Step/acestep-v15-xl-turbo"
        case .threeD: return "e.g. microsoft/TRELLIS.2"
        }
    }
}

enum ModelSizeRange: String, CaseIterable, Identifiable {
    case all = "All Sizes"
    case gb0to2 = "0–2 GB"
    case gb2to5 = "2–5 GB"
    case gb5to7 = "5–7 GB"
    case gb7to10 = "7–10 GB"
    case gb10to14 = "10–14 GB"
    case gb14to20 = "14–20 GB"
    case gb20to24 = "20–24 GB"
    case gb24to32 = "24–32 GB"
    case gb32to48 = "32–48 GB"
    case gb48to64 = "48–64 GB"
    case gb64Plus = "64 GB+"

    var id: String { rawValue }

    func matches(sizeGB: Double) -> Bool {
        if self == .all { return true }
        guard sizeGB > 0 else { return false }
        switch self {
        case .all: return true
        case .gb0to2: return sizeGB < 2.0
        case .gb2to5: return sizeGB >= 2.0 && sizeGB < 5.0
        case .gb5to7: return sizeGB >= 5.0 && sizeGB < 7.0
        case .gb7to10: return sizeGB >= 7.0 && sizeGB < 10.0
        case .gb10to14: return sizeGB >= 10.0 && sizeGB < 14.0
        case .gb14to20: return sizeGB >= 14.0 && sizeGB < 20.0
        case .gb20to24: return sizeGB >= 20.0 && sizeGB < 24.0
        case .gb24to32: return sizeGB >= 24.0 && sizeGB < 32.0
        case .gb32to48: return sizeGB >= 32.0 && sizeGB < 48.0
        case .gb48to64: return sizeGB >= 48.0 && sizeGB < 64.0
        case .gb64Plus: return sizeGB >= 64.0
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
                let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                let raw = String(decoding: bytes, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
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
            return .ideal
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
        case paused
        case completed
        case failed(String)
        case cancelled
    }

    var phase: Phase = .idle
    var lastLine: String = ""
    var startedAt: Date?
    var verificationNote: String? = nil
}

struct DownloadHistoryEntry: Codable, Identifiable, Equatable {
    let id: String
    let repoID: String
    let name: String
    let category: String
    let status: String
    let destinationPath: String
    let updatedAt: Date
}

@MainActor
final class SectionModelDownloader: ObservableObject {
    static let shared = SectionModelDownloader()

    @Published var states: [String: SectionDownloadTaskState] = [:]
    @Published var installedIDs: Set<String> = []
    @Published var customModels: [SectionModelCategory: [DownloadableSectionModel]] = [:]
    @Published var customDestinationPath: String = UserDefaults.standard.string(forKey: "ai.studio.download.customDest") ?? "" {
        didSet { UserDefaults.standard.set(customDestinationPath, forKey: "ai.studio.download.customDest") }
    }
    @Published var history: [DownloadHistoryEntry] = []

    private var processes: [String: Process] = [:]

    private var historyURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("AIStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("download_queue.json")
    }

    private init() {
        loadHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([DownloadHistoryEntry].self, from: data) else { return }
        history = decoded
    }

    private func recordHistory(model: DownloadableSectionModel, status: String, destination: String) {
        let entry = DownloadHistoryEntry(
            id: model.id,
            repoID: model.repoID,
            name: model.name,
            category: model.category.rawValue,
            status: status,
            destinationPath: destination,
            updatedAt: Date()
        )
        history.removeAll { $0.id == model.id }
        history.insert(entry, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }

    static let catalog: [SectionModelCategory: [DownloadableSectionModel]] = [
        .llm: [
            // ---- 0–2 GB (Dec 25, 2026 Ranked #1–#4) ----
            DownloadableSectionModel(
                name: "#1 Liquid AI LFM3 1.7B (Q4_K_M)",
                repoID: "LiquidAI/LFM3-1.7B-GGUF",
                category: .llm,
                parameters: "1.7B Hybrid",
                sizeHint: "1.1 GB",
                sizeGB: 1.10,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "256K ctx spec · Ultra-fast lightweight text & background agent",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#1 · 0–2 GB",
                summary: "Top 0–2 GB small text assistant & lightweight background agent (Oct 2026)."
            ),
            DownloadableSectionModel(
                name: "#2 Liquid AI LFM3 VL 2B (MLX 5-bit)",
                repoID: "LiquidAI/LFM3-VL-2B-MLX-5bit",
                category: .llm,
                parameters: "1.92B Hybrid VL",
                sizeHint: "1.6 GB",
                sizeGB: 1.57,
                quantization: "5-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "128K ctx · Native Apple Silicon image, chart, video & doc understanding",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#2 · 0–2 GB VISION",
                summary: "Compact Apple Silicon MLX vision-language model for images, charts & video."
            ),
            DownloadableSectionModel(
                name: "#3 Liquid AI LFM3 Audio 2B (MLX 4-bit)",
                repoID: "LiquidAI/LFM3-Audio-2B-MLX-4bit",
                category: .llm,
                parameters: "2.0B Any-to-Any",
                sizeHint: "1.7 GB",
                sizeGB: 1.73,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "Speech, transcription & TTS in 1.73 GB (includes audio codec)",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#3 · 0–2 GB AUDIO",
                summary: "Specialist speech-to-speech, ASR & TTS model in under 2 GB."
            ),
            DownloadableSectionModel(
                name: "#4 Llama 3.2 3B Instruct",
                repoID: "bartowski/Llama-3.2-3B-Instruct-GGUF",
                category: .llm,
                parameters: "3.2B Dense",
                sizeHint: "1.9 GB",
                sizeGB: 1.9,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~70–115 tok/s · 128K ctx · ~3.0 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#4 · 0–2 GB",
                summary: "Fast, punchy general chat fallback under 2 GB."
            ),
            // ---- 2–5 GB (Dec 25, 2026 Ranked #1–#4) ----
            DownloadableSectionModel(
                name: "#1 Prism Bonsai 27B (1-bit Q1_0_g128)",
                repoID: "prism-ml/Bonsai-27B-gguf",
                category: .llm,
                parameters: "27B (1-bit)",
                sizeHint: "3.9 GB",
                sizeGB: 3.9,
                quantization: "Q1_0_g128",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "27B-derived reasoning & coding in 3.9 GB · 2.7× denser than IQ2",
                bestLaptopHint: "8–16 GB+ Apple Silicon Mac",
                tierBadge: "#1 · 2–5 GB",
                summary: "Unmatched quality-per-GB 1-bit 27B model (+0.63 GB optional vision, +1.79 GB drafter)."
            ),
            DownloadableSectionModel(
                name: "#2 Liquid AI LFM3 Omni 2B (MLX 4-bit)",
                repoID: "LiquidAI/LFM3-Omni-2B-MLX-4bit",
                category: .llm,
                parameters: "2.17B Omni",
                sizeHint: "2.1 GB",
                sizeGB: 2.11,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "Voice + vision + video + speech in 2.11 GB (includes audio codec)",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#2 · 2–5 GB OMNI",
                summary: "Most versatile compact multimodal assistant (non-reasoning)."
            ),
            DownloadableSectionModel(
                name: "#3 Qwen 3.5 4B (Q4_K_M)",
                repoID: "Qwen/Qwen3.5-4B",
                category: .llm,
                parameters: "4B Dense",
                sizeHint: "2.8 GB",
                sizeGB: 2.8,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~55–90 tok/s · 79.1 MMLU-Pro · ~4.2 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#3 · 2–5 GB",
                summary: "Top small dense multimodal model with strong MMLU-Pro (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#4 Gemma 4 E4B (Multimodal)",
                repoID: "google/gemma-4-E4B-it",
                category: .llm,
                parameters: "4.5B Dense",
                sizeHint: "3.2 GB",
                sizeGB: 3.2,
                quantization: "4-bit",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~50–85 tok/s · Text + Vision + Audio · ~4.8 GB RAM",
                bestLaptopHint: "8–16 GB+ MacBook Air / Pro",
                tierBadge: "#4 · 2–5 GB",
                summary: "Google DeepMind Gemma 4 compact multimodal Apache 2.0 model."
            ),
            // ---- 5–7 GB (Dec 25, 2026 Ranked #1–#4) ----
            DownloadableSectionModel(
                name: "#1 Qwen 3.5 9B (Hybrid Reasoning)",
                repoID: "unsloth/Qwen3.5-9B-GGUF",
                category: .llm,
                parameters: "9B Dense",
                sizeHint: "6.0 GB",
                sizeGB: 6.0,
                quantization: "UD-Q4_K_XL",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "~24–42 tok/s · 256K ctx · ~8.3 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#1 · 5–7 GB",
                summary: "Hybrid thinking toggle, vision-ready, 201 languages (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#2 DeepSeek R1-0528 Qwen3 8B",
                repoID: "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF",
                category: .llm,
                parameters: "8.2B Reasoning",
                sizeHint: "5.2 GB",
                sizeGB: 5.2,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~26–46 tok/s · 86.0 AIME / 84.0 MMLU-Pro",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#2 · 5–7 GB REASONING",
                summary: "Top 5–7 GB deep chain-of-thought reasoning model (MIT license)."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 12B Heretic (QAT)",
                repoID: "SC117/gemma-4-12B-it-heretic-QAT-GGUF",
                category: .llm,
                parameters: "12B QAT",
                sizeHint: "6.7 GB",
                sizeGB: 6.7,
                quantization: "QAT 4-bit",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "QAT-derived 12B assistant in 6.7 GB · ~9.2 GB RAM",
                bestLaptopHint: "16–24 GB MacBook Pro",
                tierBadge: "#3 · 5–7 GB QAT",
                summary: "Quantization-aware 12B Gemma 4 community build under 7 GB."
            ),
            DownloadableSectionModel(
                name: "#4 Qwen 3.5 9B Heretic (Q4_K_M)",
                repoID: "spale04/Qwen3.5-9B-heretic-GGUF",
                category: .llm,
                parameters: "9B Dense",
                sizeHint: "5.6 GB",
                sizeGB: 5.63,
                quantization: "Q4_K_M",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "Retains MMLU/IFEval/HumanEval · 5/100 refusals",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#4 · 5–7 GB",
                summary: "Compact uncensored reasoning & coding build (see Uncensored tab for full ranking)."
            ),
            // ---- 7–10 GB (Dec 25, 2026 Ranked #1–#4) ----
            DownloadableSectionModel(
                name: "#1 Prism Bonsai 27B (Ternary Q2_0_g128)",
                repoID: "prism-ml/Ternary-Bonsai-27B-gguf",
                category: .llm,
                parameters: "27B (Ternary)",
                sizeHint: "7.2 GB",
                sizeGB: 7.2,
                quantization: "Q2_0_g128",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "~26 tok/s on M5 Pro · Math 93.4 · Coding 86.0 · Tool Use 74.0",
                bestLaptopHint: "16–24 GB+ Apple Silicon Mac (M5 Pro Priority)",
                tierBadge: "#1 · 7–10 GB",
                summary: "Best reasoning-per-GB local model (80.49 avg vs 72.73 IQ2; +0.63 GB optional vision)."
            ),
            DownloadableSectionModel(
                name: "#2 Gemma 4 12B Unified",
                repoID: "google/gemma-4-12B-it",
                category: .llm,
                parameters: "12B Unified",
                sizeHint: "7.4 GB",
                sizeGB: 7.4,
                quantization: "4-bit",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~20–36 tok/s · 77.2 MMLU-Pro · Text+Img+Audio+Video",
                bestLaptopHint: "16–24 GB MacBook Pro",
                tierBadge: "#2 · 7–10 GB MULTIMODAL",
                summary: "Encoder-free unified multimodal Gemma 4 (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#3 Muse Glimmer 1.5 30B (IQ2_XXS)",
                repoID: "bartowski/Muse-Glimmer-1.5-30B-GGUF",
                category: .llm,
                parameters: "29.6B Dense",
                sizeHint: "8.9 GB",
                sizeGB: 8.92,
                quantization: "IQ2_XXS",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "88.87% BF16 top-1 · 30B agentic model under 9 GB",
                bestLaptopHint: "16–24 GB MacBook Pro",
                tierBadge: "#3 · 7–10 GB",
                summary: "Compact 2-bit build of Meta Muse Glimmer 1.5 30B for 16 GB laptops."
            ),
            DownloadableSectionModel(
                name: "#4 Phi-4 14B (Q4_K_M)",
                repoID: "unsloth/phi-4-GGUF",
                category: .llm,
                parameters: "14.7B Dense",
                sizeHint: "8.9 GB",
                sizeGB: 8.9,
                quantization: "Q4_K_M",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~18–32 tok/s · 70.4 MMLU-Pro · Strong STEM & Math",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "#4 · 7–10 GB MIT",
                summary: "Microsoft MIT-licensed 14B dense STEM & reasoning model."
            ),
            // ---- 10–14 GB (Dec 25, 2026 Ranked #1–#4) ----
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 30B (UD-IQ3_M)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .llm,
                parameters: "29.6B Dense",
                sizeHint: "13.4 GB",
                sizeGB: 13.4,
                quantization: "UD-IQ3_M",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "92.52% BF16 top-1 (KL 0.0545) · Fits 24 GB Mac w/ headroom",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#1 · 10–14 GB",
                summary: "Efficient 3-bit Unsloth Dynamic Glimmer 1.5 for 24 GB Macs."
            ),
            DownloadableSectionModel(
                name: "#2 OpenAI gpt-oss-20b (MoE)",
                repoID: "openai/gpt-oss-20b",
                category: .llm,
                parameters: "21B MoE (3.6B active)",
                sizeHint: "12.5 GB",
                sizeGB: 12.5,
                quantization: "MXFP4 / Q4",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~45–75 tok/s · 128K ctx · ~16.4 GB RAM",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "#2 · 10–14 GB APACHE",
                summary: "OpenAI open-weight reasoning MoE built for 16–24 GB local Macs."
            ),
            DownloadableSectionModel(
                name: "#3 Muse Glimmer 1.5 30B (IQ3_S_RCO)",
                repoID: "meta-models/Muse-Glimmer-1.5-30B-GGUF",
                category: .llm,
                parameters: "29.6B Dense",
                sizeHint: "10.7 GB",
                sizeGB: 10.7,
                quantization: "IQ3_S_RCO",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "70.35 OpenEvals Index (TB 2.1: 78.2) · ~15.3 GB RAM",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "#3 · 10–14 GB PARETO",
                summary: "OpenEvals Pareto-optimal 3-bit RCO build of Glimmer 1.5."
            ),
            // ---- 14–20 GB (Dec 25, 2026 Ranked #1–#4 — 24 GB Mac Sweet Spot) ----
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 30B (UD-Q4_K_XL QAT)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .llm,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.7,
                quantization: "UD-Q4_K_XL (QAT)",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "99.90% QAT agreement · DeepSWE 74.1 · OSWorld 32.1 · Start 8K–16K ctx",
                bestLaptopHint: "24 GB+ MacBook Pro (M5 Pro Priority #1)",
                tierBadge: "#1 · 14–20 GB QAT",
                summary: "Best primary local agentic coding, tool-calling & computer-use model (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#2 Inkling 2 Mini (Q4_K_M MoE)",
                repoID: "InterpreticAI/Inkling-2-Mini-GGUF",
                category: .llm,
                parameters: "26.4B MoE (5.4B eff.)",
                sizeHint: "17.5 GB",
                sizeGB: 17.5,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "SWE-bench Verified 79.2% · OmniDocBench 92.8% · +0.64 GB vision",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#2 · 14–20 GB MOE",
                summary: "Thinking Machines Lab looped MoE for coding & multimodal docs (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 26B A4B (MoE 4-bit)",
                repoID: "google/gemma-4-26B-A4B-it",
                category: .llm,
                parameters: "25.2B MoE (3.8B active)",
                sizeHint: "15.5 GB",
                sizeGB: 15.5,
                quantization: "4-bit",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "~45–75 tok/s · 82.6 MMLU-Pro · 256K ctx",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#3 · 14–20 GB FAST",
                summary: "Top capability-to-speed local MoE on 24 GB Apple Silicon (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#4 Qwen 3.6 27B (4-bit)",
                repoID: "unsloth/Qwen3.6-27B-GGUF",
                category: .llm,
                parameters: "27B Dense",
                sizeHint: "15.0 GB",
                sizeGB: 15.0,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "~14–24 tok/s · 86.2 MMLU-Pro / 94.1 AIME",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#4 · 14–20 GB DENSE",
                summary: "Dense 2026 Qwen 3.6 flagship for research, math, and coding (Apache 2.0)."
            ),
            // ---- 20–24 GB & 24–32 GB & 32–48 GB ----
            DownloadableSectionModel(
                name: "#1 Qwen4-35B-A3B (Q8_0 Core + NVFP4)",
                repoID: "Blaze-Workshop/Qwen4-35B-A3B-GGUF",
                category: .llm,
                parameters: "35B MoE (3B active)",
                sizeHint: "21.8 GB",
                sizeGB: 21.8,
                quantization: "Q8_0 + NVFP4",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "OpenEvals 61.35 · Fast 3B active + AI Studio Low-RAM Q4 KV",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#1 · 20–24 GB",
                summary: "Latest Qwen4 sparse MoE with DFlash2 drafter support (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 30B (UD-Q6_K_XL)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .llm,
                parameters: "29.6B Dense",
                sizeHint: "26.2 GB",
                sizeGB: 26.2,
                quantization: "UD-Q6_K_XL",
                minRamGB: 32,
                recommendedRamGB: 48,
                performanceHint: "98.33% BF16 top-1 agreement (KL 0.0066)",
                bestLaptopHint: "36–64 GB MacBook Pro / Studio",
                tierBadge: "#1 · 24–32 GB",
                summary: "Near-lossless 6-bit Glimmer 1.5 for 36–64 GB workstation Macs."
            ),
            DownloadableSectionModel(
                name: "#2 Qwen4-35B-A3B (IQ4_XS MoE)",
                repoID: "Blaze-Workshop/Qwen4-35B-A3B-GGUF",
                category: .llm,
                parameters: "35B MoE (3B active)",
                sizeHint: "31.4 GB",
                sizeGB: 31.41,
                quantization: "IQ4_XS",
                minRamGB: 36,
                recommendedRamGB: 48,
                performanceHint: "New-gen multimodal MoE (+0.6 GB optional vision mmproj)",
                bestLaptopHint: "48–64 GB MacBook Pro / Studio",
                tierBadge: "#2 · 24–32 GB",
                summary: "Full per-layer embedding Qwen4 GGUF for workstation Macs."
            ),
            DownloadableSectionModel(
                name: "#1 Qwen4-35B-A3B (Q4_K_M MoE)",
                repoID: "OpenferenceLabs/Qwen4-35B-A3B-GGUF",
                category: .llm,
                parameters: "35B MoE (3B active)",
                sizeHint: "35.5 GB",
                sizeGB: 35.5,
                quantization: "Q4_K_M",
                minRamGB: 48,
                recommendedRamGB: 64,
                performanceHint: "Workstation Qwen4 Q4_K_M · AA Briefcase 1485 / DeepSWE 63.0",
                bestLaptopHint: "48–64 GB+ Mac Studio",
                tierBadge: "#1 · 32–48 GB",
                summary: "High-precision workstation Qwen4 MoE (not for 24 GB laptops)."
            ),
        ],

        .coding: [
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 30B (UD-Q4_K_XL QAT)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .coding,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.7,
                quantization: "UD-Q4_K_XL (QAT)",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "99.90% QAT agreement · DeepSWE 74.1 · Terminal-Bench 4.1: 34.9",
                bestLaptopHint: "24 GB+ MacBook Pro (M5 Pro Priority #1)",
                tierBadge: "#1 · CODING AGENT",
                summary: "Best local agentic coding & computer-use model; start with 8K–16K ctx on 24 GB."
            ),
            DownloadableSectionModel(
                name: "#2 Inkling 2 Mini (Q4_K_M MoE)",
                repoID: "InterpreticAI/Inkling-2-Mini-GGUF",
                category: .coding,
                parameters: "26.4B MoE (5.4B eff.)",
                sizeHint: "17.5 GB",
                sizeGB: 17.5,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "SWE-bench Verified 79.2% · SWE-bench Pro v2 77.9% · +0.64 GB vision",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#2 · MOE CODING",
                summary: "Thinking Machines Lab looped MoE coder with fast active-parameter decode."
            ),
            DownloadableSectionModel(
                name: "#3 Prism Bonsai 27B (Ternary Q2_0_g128)",
                repoID: "prism-ml/Ternary-Bonsai-27B-gguf",
                category: .coding,
                parameters: "27B (Ternary)",
                sizeHint: "7.2 GB",
                sizeGB: 7.2,
                quantization: "Q2_0_g128",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "~26 tok/s on M5 Pro · Coding 85.96 · Math 93.40 · Tool Use 74.01",
                bestLaptopHint: "16–24 GB+ Apple Silicon Mac",
                tierBadge: "#3 · 7–10 GB CODING",
                summary: "Compact 7.2 GB ternary 27B model with high coding & math retention."
            ),
            DownloadableSectionModel(
                name: "#4 Muse Glimmer 1.5 30B (UD-Q3_K_XL)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .coding,
                parameters: "29.6B Dense",
                sizeHint: "14.1 GB",
                sizeGB: 14.1,
                quantization: "UD-Q3_K_XL",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "93.35% BF16 top-1 agreement (KL 0.0454) · Best balanced Q3",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#4 · BEST Q3",
                summary: "Quality-first 3-bit Glimmer with extra RAM headroom on 24 GB Macs."
            ),
            DownloadableSectionModel(
                name: "Muse Glimmer 1.5 30B (UD-IQ4_XS BF16)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .coding,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.7,
                quantization: "UD-IQ4_XS",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "94.86% BF16 top-1 agreement (KL 0.0312) · Compare vs UD-Q4_K_XL",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "BF16-DERIVED Q4",
                summary: "Ordinary BF16-derived 4-bit Glimmer to benchmark against QAT UD-Q4_K_XL."
            ),
            DownloadableSectionModel(
                name: "Prism Bonsai 27B (1-bit Q1_0_g128)",
                repoID: "prism-ml/Bonsai-27B-gguf",
                category: .coding,
                parameters: "27B (1-bit)",
                sizeHint: "3.9 GB",
                sizeGB: 3.9,
                quantization: "Q1_0_g128",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "27B coding & reasoning in 3.9 GB · Runs on 8–16 GB laptops",
                bestLaptopHint: "8–16 GB+ Apple Silicon Mac",
                tierBadge: "2–5 GB #1 CODER",
                summary: "Smallest 27B-derived coding model for tight-memory laptops."
            ),
            DownloadableSectionModel(
                name: "Qwen4-35B-A3B (Q8_0 Core + NVFP4)",
                repoID: "Blaze-Workshop/Qwen4-35B-A3B-GGUF",
                category: .coding,
                parameters: "35B MoE (3B active)",
                sizeHint: "21.8 GB",
                sizeGB: 21.8,
                quantization: "Q8_0 + NVFP4",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "OpenEvals 61.35 · Fast 3B active + AI Studio Low-RAM Q4 KV",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "20–24 GB MOE",
                summary: "Latest Qwen4 sparse MoE with DFlash2 drafter support (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "Qwen 2.5 Coder 3B",
                repoID: "bartowski/Qwen2.5-Coder-3B-Instruct-GGUF",
                category: .coding,
                parameters: "3.1B Dense",
                sizeHint: "1.9 GB",
                sizeGB: 1.9,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~70–115 tok/s · ~3.2 GB RAM",
                bestLaptopHint: "8 GB+ MacBook Air / Pro",
                tierBadge: "0–2 GB FAST",
                summary: "Lightweight inline code completion and quick script helper."
            ),
        ],

        .uncensored: [
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 Unbound (INT4-Q4_K)",
                repoID: "nokeepai/Muse-Glimmer-1.5-30B-Unbound-GGUF",
                category: .uncensored,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.69,
                quantization: "INT4-Q4_K",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "0.1–0.2% refusals · GPQA 85.35% · BFCL 94% (publisher dual-judge eval)",
                bestLaptopHint: "24 GB+ MacBook Pro (M5 Pro Priority)",
                tierBadge: "#1 · UNCENSORED",
                summary: "Strongest combined uncensored agentic model; use app-side safety controls."
            ),
            DownloadableSectionModel(
                name: "#2 Gemma 4 31B Heretic (Q4_K_M)",
                repoID: "mradermacher/Gemma-4-31B-Heretic-GGUF",
                category: .uncensored,
                parameters: "30.7B Dense",
                sizeHint: "18.7 GB",
                sizeGB: 18.7,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "UGI 10/10 willingness · 36.1 knowledge score",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#2 · UNCENSORED",
                summary: "High-precision dense uncensored Gemma 4 31B build."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 26B-A4B Heretic (IQ4_XS)",
                repoID: "mradermacher/gemma-4-26B-A4B-it-heretic-GGUF",
                category: .uncensored,
                parameters: "25.2B MoE (3.8B active)",
                sizeHint: "14.1 GB",
                sizeGB: 14.1,
                quantization: "IQ4_XS",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "UGI 9.9/10 willingness · 34.0 knowledge · Fast 3.8B active MoE",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#3 · QUALITY/RAM",
                summary: "Best quality-to-memory uncensored MoE for 24 GB Apple Silicon."
            ),
            DownloadableSectionModel(
                name: "#4 Qwen 3.5 35B-A3B Heretic (Q4_K_M)",
                repoID: "Jongsim/Qwen3.5-35B-A3B-heretic-GGUF",
                category: .uncensored,
                parameters: "35B MoE (3B active)",
                sizeHint: "19.7 GB",
                sizeGB: 19.7,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "91→6 refusals · KL 0.0638 · Fast 3B active MoE",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#4 · UNCENSORED MOE",
                summary: "Uncensored Qwen 3.5 MoE (Q3_K_S 15.3 GB also available in repo)."
            ),
            DownloadableSectionModel(
                name: "#5 Qwen 3.5 9B Heretic (Q4_K_M)",
                repoID: "spale04/Qwen3.5-9B-heretic-GGUF",
                category: .uncensored,
                parameters: "9B Dense",
                sizeHint: "5.6 GB",
                sizeGB: 5.63,
                quantization: "Q4_K_M",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "5/100 refusals · Retains original MMLU, IFEval & HumanEval",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#5 · COMPACT #1",
                summary: "Best compact 5–7 GB uncensored model (Q8_0 9.53 GB also in repo)."
            ),
            DownloadableSectionModel(
                name: "Gemma 4 E4B Heretic (Q4_K_M)",
                repoID: "mradermacher/gemma-4-E4B-it-heretic-GGUF",
                category: .uncensored,
                parameters: "4.5B Dense",
                sizeHint: "5.3 GB",
                sizeGB: 5.34,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "Compact uncensored Gemma 4 · Vision projector optional",
                bestLaptopHint: "8–16 GB+ MacBook Air / Pro",
                tierBadge: "5–7 GB COMPACT",
                summary: "Lightweight uncensored assistant for 8–16 GB laptops."
            ),
            DownloadableSectionModel(
                name: "Gemma 4 31B Heretic (Q6_K)",
                repoID: "mradermacher/Gemma-4-31B-Heretic-GGUF",
                category: .uncensored,
                parameters: "30.7B Dense",
                sizeHint: "25.2 GB",
                sizeGB: 25.2,
                quantization: "Q6_K",
                minRamGB: 32,
                recommendedRamGB: 48,
                performanceHint: "High-precision 6-bit uncensored assistant (32–48 GB Macs)",
                bestLaptopHint: "36–64 GB MacBook Pro / Studio",
                tierBadge: "24–32 GB PRO",
                summary: "Workstation-grade high-precision Gemma 4 31B Heretic."
            ),
        ],

        .reasoning: [
            DownloadableSectionModel(
                name: "#1 Prism Bonsai 27B (Ternary Q2_0_g128)",
                repoID: "prism-ml/Ternary-Bonsai-27B-gguf",
                category: .reasoning,
                parameters: "27B (Ternary)",
                sizeHint: "7.2 GB",
                sizeGB: 7.2,
                quantization: "Q2_0_g128",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "~26 tok/s on M5 Pro · 80.49 15-bench avg · Math 93.4 · Coding 86.0",
                bestLaptopHint: "16–24 GB+ Apple Silicon Mac (M5 Pro Priority)",
                tierBadge: "#1 · REASONING/GB",
                summary: "Best reasoning-per-GB local model; +0.63 GB optional vision, +1.79 GB drafter."
            ),
            DownloadableSectionModel(
                name: "#2 Qwen 3.6 27B (4-bit Hybrid Reasoning)",
                repoID: "unsloth/Qwen3.6-27B-GGUF",
                category: .reasoning,
                parameters: "27B Dense",
                sizeHint: "15.0 GB",
                sizeGB: 15.0,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "~14–24 tok/s · 87.8 GPQA Diamond · 94.1 AIME · 86.2 MMLU-Pro",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#2 · FLAGSHIP LOGIC",
                summary: "Top dense 2026 reasoning & research model fitting 24 GB unified RAM."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 31B (4-bit)",
                repoID: "google/gemma-4-31B-it",
                category: .reasoning,
                parameters: "30.7B Dense",
                sizeHint: "18.2 GB",
                sizeGB: 18.2,
                quantization: "4-bit",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "89.2 AIME · 85.2 MMLU-Pro · 84.3 GPQA Diamond",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#3 · DENSE 31B",
                summary: "Google DeepMind flagship dense reasoning & vision model (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#4 Gemma 4 26B A4B (MoE 4-bit)",
                repoID: "google/gemma-4-26B-A4B-it",
                category: .reasoning,
                parameters: "25.2B MoE (3.8B active)",
                sizeHint: "15.5 GB",
                sizeGB: 15.5,
                quantization: "4-bit",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "~45–75 tok/s · 88.3 AIME · 82.6 MMLU-Pro · 3.8B active speed",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#4 · FAST MOE",
                summary: "Fastest flagship-class reasoning MoE on 24 GB Apple Silicon."
            ),
            DownloadableSectionModel(
                name: "#5 DeepSeek R1-0528 Qwen3 8B",
                repoID: "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF",
                category: .reasoning,
                parameters: "8.2B Reasoning",
                sizeHint: "5.2 GB",
                sizeGB: 5.2,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~26–46 tok/s · 86.0 AIME · 84.0 MMLU-Pro",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#5 · 5–7 GB #1",
                summary: "Best compact chain-of-thought reasoning model under 6 GB (MIT)."
            ),
            DownloadableSectionModel(
                name: "#6 Prism Bonsai 27B (1-bit Q1_0_g128)",
                repoID: "prism-ml/Bonsai-27B-gguf",
                category: .reasoning,
                parameters: "27B (1-bit)",
                sizeHint: "3.9 GB",
                sizeGB: 3.9,
                quantization: "Q1_0_g128",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "27B-derived reasoning in 3.9 GB · Runs on 8–16 GB laptops",
                bestLaptopHint: "8–16 GB+ Apple Silicon Mac",
                tierBadge: "#6 · 2–5 GB #1",
                summary: "Highest reasoning capacity under 5 GB for tight-memory laptops."
            ),
        ],

        .toolCalling: [
            DownloadableSectionModel(
                name: "#1 Muse Glimmer 1.5 30B (UD-Q4_K_XL QAT)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .toolCalling,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.7,
                quantization: "UD-Q4_K_XL (QAT)",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "99.90% QAT agreement · OSWorld 32.1 · Terminal-Bench 4.1: 34.9",
                bestLaptopHint: "24 GB+ MacBook Pro (M5 Pro Priority #1)",
                tierBadge: "#1 · TOOL & AGENT",
                summary: "Best local function-calling, MCP tool-use & computer-use agent (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#2 Muse Glimmer 1.5 Unbound (INT4-Q4_K)",
                repoID: "nokeepai/Muse-Glimmer-1.5-30B-Unbound-GGUF",
                category: .toolCalling,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.69,
                quantization: "INT4-Q4_K",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "BFCL 94% · GPQA 85.35% · Passed 10-prompt tool-calling check",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#2 · BFCL 94%",
                summary: "Uncensored agentic tool-calling build; apply app-side safety controls."
            ),
            DownloadableSectionModel(
                name: "#3 Inkling 2 Mini (Q4_K_M MoE)",
                repoID: "InterpreticAI/Inkling-2-Mini-GGUF",
                category: .toolCalling,
                parameters: "26.4B MoE (5.4B eff.)",
                sizeHint: "17.5 GB",
                sizeGB: 17.5,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "SWE-bench Verified 79.2% · Fast multi-step agentic tool loops",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#3 · MOE AGENT",
                summary: "Thinking Machines Lab looped MoE for fast multi-turn tool orchestration."
            ),
            DownloadableSectionModel(
                name: "#4 Prism Bonsai 27B (Ternary Q2_0_g128)",
                repoID: "prism-ml/Ternary-Bonsai-27B-gguf",
                category: .toolCalling,
                parameters: "27B (Ternary)",
                sizeHint: "7.2 GB",
                sizeGB: 7.2,
                quantization: "Q2_0_g128",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "Tool Calling 74.01 · ~26 tok/s on M5 Pro in 7.2 GB",
                bestLaptopHint: "16–24 GB+ Apple Silicon Mac",
                tierBadge: "#4 · 7–10 GB #1",
                summary: "Best mid-size tool-calling model under 8 GB with strong coding & math."
            ),
            DownloadableSectionModel(
                name: "#5 Phi-4 Mini Instruct (Q4_K_M)",
                repoID: "unsloth/Phi-4-mini-instruct-GGUF",
                category: .toolCalling,
                parameters: "3.8B Dense",
                sizeHint: "2.5 GB",
                sizeGB: 2.5,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~65–105 tok/s · Dedicated function-calling & fast local routing",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#5 · COMPACT 2.5 GB",
                summary: "Best tiny MIT-licensed function-calling model for lightweight agents."
            ),
        ],

        .math: [
            DownloadableSectionModel(
                name: "#1 Qwen 3.6 27B (4-bit)",
                repoID: "unsloth/Qwen3.6-27B-GGUF",
                category: .math,
                parameters: "27B Dense",
                sizeHint: "15.0 GB",
                sizeGB: 15.0,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "AIME 2026: 94.1 · GPQA Diamond: 87.8 · LiveCodeBench: 83.9",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#1 · 94.1 AIME",
                summary: "Highest local competition math & STEM score fitting 24 GB unified RAM."
            ),
            DownloadableSectionModel(
                name: "#2 Prism Bonsai 27B (Ternary Q2_0_g128)",
                repoID: "prism-ml/Ternary-Bonsai-27B-gguf",
                category: .math,
                parameters: "27B (Ternary)",
                sizeHint: "7.2 GB",
                sizeGB: 7.2,
                quantization: "Q2_0_g128",
                minRamGB: 12,
                recommendedRamGB: 16,
                performanceHint: "Math 93.40 · ~26 tok/s on M5 Pro in just 7.2 GB",
                bestLaptopHint: "16–24 GB+ Apple Silicon Mac",
                tierBadge: "#2 · 93.4 MATH",
                summary: "Best math-per-GB local model; fits easily on 16 GB laptops."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 31B (4-bit)",
                repoID: "google/gemma-4-31B-it",
                category: .math,
                parameters: "30.7B Dense",
                sizeHint: "18.2 GB",
                sizeGB: 18.2,
                quantization: "4-bit",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "AIME 2026: 89.2 (no tools) · GPQA: 84.3",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#3 · 89.2 AIME",
                summary: "Strong dense STEM, physics & proof assistant (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#4 Gemma 4 26B A4B (MoE 4-bit)",
                repoID: "google/gemma-4-26B-A4B-it",
                category: .math,
                parameters: "25.2B MoE (3.8B active)",
                sizeHint: "15.5 GB",
                sizeGB: 15.5,
                quantization: "4-bit",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "AIME 2026: 88.3 · ~45–75 tok/s on 24 GB Apple Silicon",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#4 · FAST MATH",
                summary: "Fastest high-scoring math MoE on 24 GB Macs."
            ),
            DownloadableSectionModel(
                name: "#5 DeepSeek R1-0528 Qwen3 8B",
                repoID: "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF",
                category: .math,
                parameters: "8.2B Reasoning",
                sizeHint: "5.2 GB",
                sizeGB: 5.2,
                quantization: "Q4_K_M",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "AIME 2024: 86.0 pass@1 in 5.2 GB · MIT license",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "#5 · COMPACT MATH",
                summary: "Top compact competition-math reasoner under 6 GB."
            ),
        ],

        .multimodal: [
            DownloadableSectionModel(
                name: "#1 Inkling 2 Mini (Q4_K_M + Vision)",
                repoID: "InterpreticAI/Inkling-2-Mini-GGUF",
                category: .multimodal,
                parameters: "26.4B MoE (5.4B eff.)",
                sizeHint: "17.5 GB",
                sizeGB: 17.5,
                quantization: "Q4_K_M",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "OmniDocBench v1.6: 92.8% · +0.64 GB vision mmproj",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "#1 · DOCS & OCR",
                summary: "Top local document, PDF, chart & visual coding model (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#2 Muse Glimmer 1.5 30B (UD-Q4_K_XL QAT)",
                repoID: "unsloth/Muse-Glimmer-1.5-30B-GGUF",
                category: .multimodal,
                parameters: "29.6B Dense",
                sizeHint: "15.7 GB",
                sizeGB: 15.7,
                quantization: "UD-Q4_K_XL (QAT)",
                minRamGB: 24,
                recommendedRamGB: 24,
                performanceHint: "Text + Image + Video + Computer Use (OSWorld 32.1)",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "#2 · VISION AGENT",
                summary: "Unified vision, video & GUI computer-use agent for 24 GB Macs."
            ),
            DownloadableSectionModel(
                name: "#3 Gemma 4 12B Unified",
                repoID: "google/gemma-4-12B-it",
                category: .multimodal,
                parameters: "12B Unified",
                sizeHint: "7.4 GB",
                sizeGB: 7.4,
                quantization: "4-bit",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "Text + Image + Audio + Video in 7.4 GB · 77.2 MMLU-Pro",
                bestLaptopHint: "16–24 GB MacBook Pro",
                tierBadge: "#3 · 7–10 GB OMNI",
                summary: "Encoder-free unified multimodal Gemma 4 (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "#4 Liquid AI LFM3 Omni 2B (MLX 4-bit)",
                repoID: "LiquidAI/LFM3-Omni-2B-MLX-4bit",
                category: .multimodal,
                parameters: "2.17B Omni",
                sizeHint: "2.1 GB",
                sizeGB: 2.11,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "Voice + Vision + Video + Speech in 2.11 GB (incl. codec)",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#4 · 2 GB OMNI",
                summary: "Most versatile tiny all-in-one multimodal Apple Silicon model."
            ),
            DownloadableSectionModel(
                name: "#5 Liquid AI LFM3 VL 2B (MLX 5-bit)",
                repoID: "LiquidAI/LFM3-VL-2B-MLX-5bit",
                category: .multimodal,
                parameters: "1.92B Hybrid VL",
                sizeHint: "1.6 GB",
                sizeGB: 1.57,
                quantization: "5-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "128K ctx · Fast charts, images, video & documents under 2 GB",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "#5 · 0–2 GB VISION",
                summary: "Native Apple Silicon MLX vision-language model in 1.57 GB."
            ),
        ],

        .image: [
            DownloadableSectionModel(
                name: "Qwen-Image-2512 (20B MMDiT)",
                repoID: "Qwen/Qwen-Image-2512",
                category: .image,
                parameters: "20B MMDiT",
                sizeHint: "14.5 GB",
                sizeGB: 14.5,
                quantization: "FP8 / 4-bit",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "#1 open image model on AI Arena (2026) · 18–24 GB RAM",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "2026 · #1 OPEN IMAGE",
                summary: "Top all-round 2026 open-source image & text rendering model (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "HiDream-I1 Full (17B MIT)",
                repoID: "HiDream-ai/HiDream-I1-Full",
                category: .image,
                parameters: "17B DiT",
                sizeHint: "9.8 GB",
                sizeGB: 9.8,
                quantization: "Q4 / FP8",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "17B photorealistic art · MIT commercial license",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "2026 · MIT FLAGSHIP",
                summary: "High-detail 2026 open image model under permissive MIT license."
            ),
            DownloadableSectionModel(
                name: "GLM-Image (16B Typography)",
                repoID: "zai-org/GLM-Image",
                category: .image,
                parameters: "16B AR+DiT",
                sizeHint: "11.2 GB",
                sizeGB: 11.2,
                quantization: "FP8 / Q4",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "#1 CVTG-2K text accuracy (0.9116) · Unified gen + edit",
                bestLaptopHint: "24–32 GB+ MacBook Pro",
                tierBadge: "2026 · #1 TEXT/POSTERS",
                summary: "Unmatched typography, posters, menus, and UI mockups (MIT)."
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
                tierBadge: "1–5 GB EDIT",
                summary: "Fast image-to-image editing, background swaps, and style transfer."
            ),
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
                tierBadge: "1–5 GB BEST",
                summary: "Best all-round on-device text-to-image model for fast creation."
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
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "5–7 GB BEST",
                summary: "Photorealistic 12B diffusion model for crisp 1024px artwork in 4 steps."
            ),
            DownloadableSectionModel(
                name: "FLUX.1 Dev 4-bit",
                repoID: "dhairyashil/FLUX.1-dev-mflux-4bit",
                category: .image,
                parameters: "12B DiT",
                sizeHint: "6.8 GB",
                sizeGB: 6.8,
                quantization: "4-bit MLX",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~35–65s per 1024×1024 (20 steps) · ~11.5 GB RAM",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "5–7 GB STUDIO",
                summary: "Highest prompt adherence and fine texture detail at 4-bit size."
            ),
            DownloadableSectionModel(
                name: "FLUX.1 Schnell 8-bit",
                repoID: "dhairyashil/FLUX.1-schnell-mflux-8bit",
                category: .image,
                parameters: "12B DiT",
                sizeHint: "11.8 GB",
                sizeGB: 11.8,
                quantization: "8-bit MLX",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "~18–34s per 1024×1024 (4 steps) · ~16 GB RAM",
                bestLaptopHint: "24–36 GB+ MacBook Pro",
                tierBadge: "7–12 GB PRO",
                summary: "Near-lossless 8-bit FLUX Schnell for maximum visual fidelity."
            ),
        ],

        .video: [
            DownloadableSectionModel(
                name: "HunyuanVideo 1.5 (8.3B)",
                repoID: "tencent/HunyuanVideo-1.5",
                category: .video,
                parameters: "8.3B DiT",
                sizeHint: "9.2 GB",
                sizeGB: 9.2,
                quantization: "FP8 / bf16",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "14 GB floor w/ offload · 5–10s 480p/720p T2V + I2V",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "2026 · LIGHTWEIGHT #1",
                summary: "2026 lightweight open video model with natural physics and motion."
            ),
            DownloadableSectionModel(
                name: "LTX-2.5 (22B Audio+Video)",
                repoID: "Lightricks/LTX-2.5",
                category: .video,
                parameters: "22B Dual-Stream",
                sizeHint: "22.0 GB",
                sizeGB: 22.0,
                quantization: "FP8",
                minRamGB: 24,
                recommendedRamGB: 36,
                performanceHint: "Single-pass synced audio + multi-shot video · Gemma 4 encoder",
                bestLaptopHint: "24–36 GB+ MacBook Pro / GPU",
                tierBadge: "2026 · AUDIO+VIDEO #1",
                summary: "Production 2026 open audio-video model with multi-shot coherence."
            ),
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
                tierBadge: "1–5 GB BEST",
                summary: "Easiest local text-to-video model for 16 GB laptops via Shuttrr."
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
                tierBadge: "7–12 GB CINEMATIC",
                summary: "Diffusers text-to-video pipeline with strong motion coherence.",
                externalRelativeDir: "Video/LTX-Video-0.9.5",
                scriptName: "ltx_fetch.sh"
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
                tierBadge: "7–12 GB · 720P",
                summary: "Native 704×1280 720p Apple Silicon video with optional RIFE boost.",
                externalRelativeDir: "Video/FastMetal-5B-QAD",
                scriptName: "fastmetal_fetch.sh"
            ),
            DownloadableSectionModel(
                name: "Wan 2.1 T2V 14B (4-bit)",
                repoID: "mlx-community/Wan2.1-T2V-14B-4bit",
                category: .video,
                parameters: "14B DiT",
                sizeHint: "14.5 GB",
                sizeGB: 14.5,
                quantization: "4-bit MLX",
                minRamGB: 32,
                recommendedRamGB: 48,
                performanceHint: "~2–4 min per clip · ~22–28 GB RAM",
                bestLaptopHint: "36–64 GB+ MacBook Pro / Studio",
                tierBadge: "12 GB+ CINEMA",
                summary: "High-motion 14B video generation for workstation Macs."
            ),
        ],

        .voice: [
            DownloadableSectionModel(
                name: "Chatterbox TTS (23-Lang Cloning)",
                repoID: "ResembleAI/chatterbox",
                category: .voice,
                parameters: "500M params",
                sizeHint: "900 MB",
                sizeGB: 0.9,
                quantization: "fp16",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "Zero-shot 23-language voice cloning · ~2 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "2026 · MIT CLONING #1",
                summary: "Top MIT-licensed multilingual voice cloning TTS of 2026."
            ),
            DownloadableSectionModel(
                name: "Orpheus TTS 3B (Expressive)",
                repoID: "canopylabs/orpheus-3b-0.1-ft",
                category: .voice,
                parameters: "3B params",
                sizeHint: "2.2 GB",
                sizeGB: 2.2,
                quantization: "Q4 / fp16",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~200ms streaming · Laughs, sighs & human emotion",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "2026 · EXPRESSIVE #1",
                summary: "Expressive LLM-backbone English speech synthesis (Apache 2.0)."
            ),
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
                tierBadge: "< 2 GB ULTRA FAST",
                summary: "Instant, tiny, natural English speech synthesis with minimal RAM."
            ),
            DownloadableSectionModel(
                name: "Qwen3-TTS 1.7B CustomVoice (4-bit)",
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
                tierBadge: "1–5 GB BEST",
                summary: "Rich multi-voice neural speech with 9 expressive presets."
            ),
            DownloadableSectionModel(
                name: "Dia 1.6B Dialogue (4-bit)",
                repoID: "mlx-community/Dia-1.6B-4bit",
                category: .voice,
                parameters: "1.6B params",
                sizeHint: "1.6 GB",
                sizeGB: 1.6,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~1.5–3× realtime · ~3.2 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "1–5 GB DIALOGUE",
                summary: "Two-speaker podcast and expressive conversational voice synthesis."
            ),
            DownloadableSectionModel(
                name: "Qwen3-TTS 1.7B CustomVoice (bf16)",
                repoID: "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-bf16",
                category: .voice,
                parameters: "1.7B params",
                sizeHint: "3.4 GB",
                sizeGB: 3.4,
                quantization: "bf16 MLX",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~1.5–2.5× realtime · ~5.0 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Pro",
                tierBadge: "1–5 GB STUDIO",
                summary: "Full-precision neural voice synthesis for broadcast-grade audio."
            ),
            DownloadableSectionModel(
                name: "Liquid AI LFM3 Audio 2B (MLX 4-bit)",
                repoID: "LiquidAI/LFM3-Audio-2B-MLX-4bit",
                category: .voice,
                parameters: "2.0B Any-to-Any",
                sizeHint: "1.7 GB",
                sizeGB: 1.73,
                quantization: "4-bit MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "Speech-to-speech, ASR & TTS in 1.73 GB (incl. audio codec)",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "2026 · OMNI AUDIO",
                summary: "Compact Apple Silicon MLX speech-to-speech, ASR & TTS model."
            ),
            DownloadableSectionModel(
                name: "Kyutai Pocket TTS (100M)",
                repoID: "kyutai/pocket-tts",
                category: .voice,
                parameters: "100M params",
                sizeHint: "250 MB",
                sizeGB: 0.25,
                quantization: "fp16",
                minRamGB: 4,
                recommendedRamGB: 8,
                performanceHint: "~200ms latency on CPU alone · <500 MB RAM · MIT license",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "2026 · CPU REALTIME",
                summary: "Ultra-compact MIT streaming TTS with ~200ms CPU latency."
            ),
        ],

        .transcription: [
            DownloadableSectionModel(
                name: "Qwen3-ASR 1.7B (2026 Multilingual)",
                repoID: "Qwen/Qwen3-ASR-1.7B-hf",
                category: .transcription,
                parameters: "1.7B params",
                sizeHint: "1.8 GB",
                sizeGB: 1.8,
                quantization: "bf16 / 4-bit",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "Top 2026 open multilingual ASR · Apache 2.0",
                bestLaptopHint: "8–16 GB+ Apple Silicon Mac",
                tierBadge: "2026 · MULTILINGUAL #1",
                summary: "Latest 2026 Qwen3 audio-LLM speech recognition for accents & noisy rooms."
            ),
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
                tierBadge: "< 2 GB BEST",
                summary: "Blazing-fast local speech-to-text with tiny memory footprint."
            ),
            DownloadableSectionModel(
                name: "Parakeet TDT 0.6B v2 (MLX)",
                repoID: "mlx-community/parakeet-tdt-0.6b-v2",
                category: .transcription,
                parameters: "600M params",
                sizeHint: "650 MB",
                sizeGB: 0.65,
                quantization: "fp16 MLX",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~30–50× realtime · ~1.5 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "< 2 GB FASTEST",
                summary: "Ultra-fast English ASR with word-level timestamps and low WER."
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
                tierBadge: "1–5 GB ACCURATE",
                summary: "Full-precision Whisper V3 Turbo for highest multilingual fidelity."
            ),
            DownloadableSectionModel(
                name: "Whisper Large V3 (fp16)",
                repoID: "mlx-community/whisper-large-v3-mlx",
                category: .transcription,
                parameters: "1.55B params",
                sizeHint: "3.1 GB",
                sizeGB: 3.1,
                quantization: "fp16 MLX",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~5–10× realtime · ~4.5 GB RAM",
                bestLaptopHint: "16 GB+ MacBook Pro",
                tierBadge: "1–5 GB MAX",
                summary: "Maximum multilingual accuracy for noisy rooms and accents."
            ),
        ],

        .music: [
            DownloadableSectionModel(
                name: "YuE2 3B (Full Songs + Vocals GGUF)",
                repoID: "audio-cpp/Yue2-3B-GGUF",
                category: .music,
                parameters: "3B params",
                sizeHint: "2.6 GB",
                sizeGB: 2.6,
                quantization: "Q4_K_M GGUF",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "Full vocal + instrumental tracks locally via GGUF",
                bestLaptopHint: "16 GB+ MacBook Air / Pro",
                tierBadge: "2026 · VOCAL SONGS #1",
                summary: "2026 lyrics-to-song generator with full vocals (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "ACE-Step 1.5 XL Turbo (5B)",
                repoID: "ACE-Step/acestep-v15-xl-turbo",
                category: .music,
                parameters: "5B params",
                sizeHint: "5.4 GB",
                sizeGB: 5.4,
                quantization: "bf16 / 8-bit",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "Flagship 5B 2026 studio music diffusion · 16–24 GB RAM",
                bestLaptopHint: "16–24 GB+ MacBook Pro",
                tierBadge: "2026 · STUDIO #1",
                summary: "Latest 5B ACE-Step XL Turbo for studio-grade local music (Apache 2.0)."
            ),
            DownloadableSectionModel(
                name: "MusicGen Small",
                repoID: "facebook/musicgen-small",
                category: .music,
                parameters: "300M params",
                sizeHint: "1.2 GB",
                sizeGB: 1.2,
                quantization: "fp16",
                minRamGB: 8,
                recommendedRamGB: 8,
                performanceHint: "~10–18s per 15s clip · ~3 GB RAM",
                bestLaptopHint: "Any 8 GB+ Apple Silicon Mac",
                tierBadge: "< 2 GB LIGHT",
                summary: "Compact background loops, beats, and quick musical ideas."
            ),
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
                tierBadge: "1–5 GB BEST",
                summary: "Full-band local instrumental music generation on Apple Silicon."
            ),
            DownloadableSectionModel(
                name: "MusicGen Large",
                repoID: "facebook/musicgen-large",
                category: .music,
                parameters: "3.3B params",
                sizeHint: "6.4 GB",
                sizeGB: 6.4,
                quantization: "fp16",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "~30–55s per 15s track · ~10 GB RAM",
                bestLaptopHint: "24 GB+ MacBook Pro",
                tierBadge: "5–7 GB STUDIO",
                summary: "Richer arrangement complexity and stereo separation."
            ),
        ],

        .threeD: [
            DownloadableSectionModel(
                name: "Microsoft TRELLIS.2 (1536³ PBR)",
                repoID: "microsoft/TRELLIS.2",
                category: .threeD,
                parameters: "4B sparse voxel",
                sizeHint: "9.8 GB",
                sizeGB: 9.8,
                quantization: "fp16",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "#1 MIT open 3D generator (2026) · PBR GLB export",
                bestLaptopHint: "24–32 GB+ Mac / Remote NVIDIA GPU",
                tierBadge: "2026 · MIT 3D #1",
                summary: "High-detail 1536³ sparse-voxel meshes with PBR materials (MIT)."
            ),
            DownloadableSectionModel(
                name: "Hunyuan3D 2.1 (PBR + macOS)",
                repoID: "tencent/Hunyuan3D-2.1",
                category: .threeD,
                parameters: "3.3B params",
                sizeHint: "10.2 GB",
                sizeGB: 10.2,
                quantization: "fp16",
                minRamGB: 16,
                recommendedRamGB: 32,
                performanceHint: "10 GB shape / low-VRAM mode · macOS & Windows support",
                bestLaptopHint: "16–32 GB+ MacBook Pro",
                tierBadge: "2026 · MAC PBR 3D",
                summary: "Latest Hunyuan3D 2.1 with full PBR texture synthesis."
            ),
            DownloadableSectionModel(
                name: "Step1X-3D (Apache 2.0)",
                repoID: "stepfun-ai/Step1X-3D",
                category: .threeD,
                parameters: "1.3B Geo + 3.5B Tex",
                sizeHint: "5.6 GB",
                sizeGB: 5.6,
                quantization: "fp16",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "Permissive Apache 2.0 textured 3D generation",
                bestLaptopHint: "16–24 GB+ Mac / Remote GPU",
                tierBadge: "2026 · APACHE 2.0",
                summary: "Open Apache 2.0 geometry + texture 3D generation pipeline."
            ),
            DownloadableSectionModel(
                name: "TripoSR (Fast Image-to-3D)",
                repoID: "stabilityai/TripoSR",
                category: .threeD,
                parameters: "420M params",
                sizeHint: "1.6 GB",
                sizeGB: 1.6,
                quantization: "fp16",
                minRamGB: 8,
                recommendedRamGB: 16,
                performanceHint: "~5–12s per mesh · ~4 GB RAM",
                bestLaptopHint: "8–16 GB+ Mac / Remote GPU",
                tierBadge: "< 2 GB FAST",
                summary: "Single-image to 3D mesh reconstruction with tiny footprint."
            ),
            DownloadableSectionModel(
                name: "Hunyuan3D-2 Mini",
                repoID: "tencent/Hunyuan3D-2mini",
                category: .threeD,
                parameters: "0.6B params",
                sizeHint: "3.4 GB",
                sizeGB: 3.4,
                quantization: "fp16",
                minRamGB: 16,
                recommendedRamGB: 16,
                performanceHint: "~15–30s per textured mesh · ~8 GB RAM",
                bestLaptopHint: "16 GB+ Mac / Compute Fabric GPU",
                tierBadge: "1–5 GB BEST",
                summary: "Compact high-detail 3D shape generator for rapid prototyping."
            ),
            DownloadableSectionModel(
                name: "TRELLIS Image-Large",
                repoID: "JeffreyXiang/TRELLIS-image-large",
                category: .threeD,
                parameters: "1.2B params",
                sizeHint: "5.8 GB",
                sizeGB: 5.8,
                quantization: "fp16",
                minRamGB: 16,
                recommendedRamGB: 24,
                performanceHint: "Best on Remote NVIDIA GPU · ~12 GB VRAM",
                bestLaptopHint: "24 GB+ Mac or Compute Fabric GPU",
                tierBadge: "5–7 GB PRO",
                summary: "Structured 3D latents for meshes, Gaussians, and radiance fields."
            ),
            DownloadableSectionModel(
                name: "Hunyuan3D-2 (Full)",
                repoID: "tencent/Hunyuan3D-2",
                category: .threeD,
                parameters: "2.6B params",
                sizeHint: "8.2 GB",
                sizeGB: 8.2,
                quantization: "fp16",
                minRamGB: 24,
                recommendedRamGB: 32,
                performanceHint: "Best on Remote NVIDIA GPU · ~16 GB VRAM",
                bestLaptopHint: "32 GB+ Mac or Compute Fabric GPU",
                tierBadge: "7–12 GB STUDIO",
                summary: "Production-grade geometry + PBR texture generation."
            ),
        ],
    ]

    func models(for category: SectionModelCategory) -> [DownloadableSectionModel] {
        (Self.catalog[category] ?? []) + (customModels[category] ?? [])
    }

    func allModels() -> [DownloadableSectionModel] {
        SectionModelCategory.allCases.flatMap { models(for: $0) }
    }

    func refreshAllInstalledStatus() {
        for cat in SectionModelCategory.allCases {
            refreshInstalledStatus(for: cat)
        }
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

        if model.category.isLLMFamily {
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

    func pause(_ model: DownloadableSectionModel) {
        guard let proc = processes[model.id], proc.isRunning else { return }
        kill(proc.processIdentifier, SIGSTOP)
        var st = states[model.id] ?? SectionDownloadTaskState()
        st.phase = .paused
        st.lastLine = "Paused — click Resume to continue"
        states[model.id] = st
        recordHistory(model: model, status: "paused", destination: customDestinationPath)
    }

    func resume(_ model: DownloadableSectionModel) {
        guard let proc = processes[model.id], proc.isRunning else { return }
        kill(proc.processIdentifier, SIGCONT)
        var st = states[model.id] ?? SectionDownloadTaskState()
        st.phase = .downloading
        st.lastLine = "Resumed download for \(model.repoID)…"
        states[model.id] = st
    }

    func cancel(_ model: DownloadableSectionModel) {
        if let proc = processes[model.id] {
            if proc.isRunning {
                kill(proc.processIdentifier, SIGCONT)
                proc.terminate()
            }
            processes.removeValue(forKey: model.id)
        }
        states[model.id] = SectionDownloadTaskState(phase: .cancelled, lastLine: "Download cancelled")
        recordHistory(model: model, status: "cancelled", destination: customDestinationPath)
    }

    func verifyIntegrity(_ model: DownloadableSectionModel) {
        guard let loc = installedLocation(for: model) else {
            states[model.id] = SectionDownloadTaskState(phase: .failed("Model directory not found on disk"), lastLine: "Model directory not found on disk")
            return
        }
        let fm = FileManager.default
        var totalBytes: Int64 = 0
        var weightFiles = 0
        if let enumerator = fm.enumerator(at: loc, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let fileURL as URL in enumerator {
                if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   vals.isRegularFile == true {
                    totalBytes += Int64(vals.fileSize ?? 0)
                    let ext = fileURL.pathExtension.lowercased()
                    if ext == "gguf" || ext == "safetensors" || ext == "bin" || ext == "npz" || ext == "pt" {
                        weightFiles += 1
                    }
                }
            }
        }
        let gb = Double(totalBytes) / 1_073_741_824.0
        let summary: String
        if totalBytes > 0 && weightFiles > 0 {
            summary = String(format: "Verified: %d weight file(s), %.2f GB on disk (%@)", weightFiles, gb, loc.lastPathComponent)
        } else if totalBytes > 0 {
            summary = String(format: "Present: %.2f GB on disk (no .gguf/.safetensors detected)", gb)
        } else {
            summary = "Verification failed: directory is empty (0 bytes)"
        }
        var st = states[model.id] ?? SectionDownloadTaskState(phase: .completed)
        st.verificationNote = summary
        st.lastLine = summary
        states[model.id] = st
    }

    func removeInstalled(_ model: DownloadableSectionModel) {
        guard let loc = installedLocation(for: model) else { return }
        do {
            try FileManager.default.removeItem(at: loc)
            installedIDs.remove(model.id)
            states[model.id] = SectionDownloadTaskState(phase: .idle, lastLine: "Removed from disk: \(loc.lastPathComponent)")
            recordHistory(model: model, status: "removed", destination: loc.path)
            refreshInstalledStatus(for: model.category)
        } catch {
            states[model.id] = SectionDownloadTaskState(phase: .failed("Remove failed: \(error.localizedDescription)"), lastLine: error.localizedDescription)
        }
    }

    func chooseDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Select Model Folder"
        if panel.runModal() == .OK, let url = panel.url {
            customDestinationPath = url.path
        }
    }

    func download(_ model: DownloadableSectionModel, onComplete: (@MainActor @Sendable () -> Void)? = nil) {
        if let existing = states[model.id], existing.phase == .downloading { return }
        states[model.id] = SectionDownloadTaskState(
            phase: .downloading,
            lastLine: "Starting download for \(model.repoID)…",
            startedAt: Date()
        )
        recordHistory(model: model, status: "downloading", destination: customDestinationPath)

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
        } else if model.category.isLLMFamily {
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
        let isLLM = model.category.isLLMFamily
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

/// Per-modality sub-category ranking definition for non-LLM Studio tabs (Image, Video, 3D, Voice, Transcription, Music).
struct ModalitySubRank: Identifiable, Hashable {
    let id: String
    let label: String
    let symbol: String
    let subtitle: String
    let orderedRepoIDs: [String]

    static func rankings(for category: SectionModelCategory) -> [ModalitySubRank] {
        switch category {
        case .image:
            return [
                ModalitySubRank(
                    id: "image_quality",
                    label: "Photorealism & Quality",
                    symbol: "sparkle",
                    subtitle: "Ranked by AI Arena open image quality, fine detail & prompt fidelity",
                    orderedRepoIDs: [
                        "Qwen/Qwen-Image-2512",
                        "HiDream-ai/HiDream-I1-Full",
                        "dhairyashil/FLUX.1-dev-mflux-4bit",
                        "dhairyashil/FLUX.1-schnell-mflux-8bit",
                        "dhairyashil/FLUX.1-schnell-mflux-4bit",
                        "mflux-community/z-image-turbo-mflux-q4"
                    ]
                ),
                ModalitySubRank(
                    id: "image_text",
                    label: "Typography & Posters",
                    symbol: "textformat",
                    subtitle: "Ranked by CVTG-2K text rendering accuracy for posters, UI mockups & signage",
                    orderedRepoIDs: [
                        "zai-org/GLM-Image",
                        "Qwen/Qwen-Image-2512",
                        "dhairyashil/FLUX.1-dev-mflux-4bit",
                        "HiDream-ai/HiDream-I1-Full"
                    ]
                ),
                ModalitySubRank(
                    id: "image_edit",
                    label: "Image Editing & Style",
                    symbol: "wand.and.stars",
                    subtitle: "Ranked for image-to-image editing, background swaps & unified gen+edit",
                    orderedRepoIDs: [
                        "mflux-community/flux2-klein-4b-mflux-q4",
                        "zai-org/GLM-Image",
                        "Qwen/Qwen-Image-2512",
                        "dhairyashil/FLUX.1-dev-mflux-4bit"
                    ]
                ),
                ModalitySubRank(
                    id: "image_fast",
                    label: "Fast / Low-RAM (< 7 GB)",
                    symbol: "bolt.fill",
                    subtitle: "Ranked for 4–8 step Apple Silicon MLX speed on 8–16 GB laptops",
                    orderedRepoIDs: [
                        "mflux-community/z-image-turbo-mflux-q4",
                        "mflux-community/flux2-klein-4b-mflux-q4",
                        "dhairyashil/FLUX.1-schnell-mflux-4bit",
                        "dhairyashil/FLUX.1-dev-mflux-4bit"
                    ]
                )
            ]
        case .video:
            return [
                ModalitySubRank(
                    id: "video_av",
                    label: "Synced Audio + Video",
                    symbol: "waveform.and.mic",
                    subtitle: "Ranked for single-pass audio-video generation and multi-shot coherence",
                    orderedRepoIDs: [
                        "Lightricks/LTX-2.5",
                        "tencent/HunyuanVideo-1.5",
                        "FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers"
                    ]
                ),
                ModalitySubRank(
                    id: "video_physics",
                    label: "Physics & I2V",
                    symbol: "figure.walk.motion",
                    subtitle: "Ranked for natural motion physics, T2V + I2V versatility & cinematic detail",
                    orderedRepoIDs: [
                        "tencent/HunyuanVideo-1.5",
                        "Lightricks/LTX-2.5",
                        "mlx-community/Wan2.1-T2V-14B-4bit",
                        "Lightricks/LTX-Video-0.9.5"
                    ]
                ),
                ModalitySubRank(
                    id: "video_mlx",
                    label: "Apple Silicon MLX",
                    symbol: "laptopcomputer",
                    subtitle: "Native MLX Metal video pipelines for MacBook Pro & Mac Studio",
                    orderedRepoIDs: [
                        "FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers",
                        "mlx-community/Wan2.1-T2V-1.3B-8bit",
                        "mlx-community/Wan2.1-T2V-14B-4bit"
                    ]
                ),
                ModalitySubRank(
                    id: "video_fast",
                    label: "Fast / 16 GB Laptop",
                    symbol: "bolt.fill",
                    subtitle: "Lowest memory footprint for local video generation on 16–24 GB Macs",
                    orderedRepoIDs: [
                        "mlx-community/Wan2.1-T2V-1.3B-8bit",
                        "Lightricks/LTX-Video-0.9.5",
                        "tencent/HunyuanVideo-1.5",
                        "FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers"
                    ]
                )
            ]
        case .threeD:
            return [
                ModalitySubRank(
                    id: "threed_pbr",
                    label: "PBR & Production Mesh",
                    symbol: "cube.fill",
                    subtitle: "Ranked for 1536³ geometry, full PBR textures & production GLB export",
                    orderedRepoIDs: [
                        "microsoft/TRELLIS.2",
                        "tencent/Hunyuan3D-2.1",
                        "stepfun-ai/Step1X-3D",
                        "tencent/Hunyuan3D-2",
                        "JeffreyXiang/TRELLIS-image-large"
                    ]
                ),
                ModalitySubRank(
                    id: "threed_mac",
                    label: "Local Mac & Low-VRAM",
                    symbol: "laptopcomputer",
                    subtitle: "Best 3D generators with macOS support or compact local RAM footprints",
                    orderedRepoIDs: [
                        "tencent/Hunyuan3D-2.1",
                        "tencent/Hunyuan3D-2mini",
                        "stabilityai/TripoSR",
                        "stepfun-ai/Step1X-3D"
                    ]
                ),
                ModalitySubRank(
                    id: "threed_fast",
                    label: "Fast Image-to-3D (< 6 GB)",
                    symbol: "bolt.fill",
                    subtitle: "Ranked for rapid 5–30s single-image mesh prototyping",
                    orderedRepoIDs: [
                        "stabilityai/TripoSR",
                        "tencent/Hunyuan3D-2mini",
                        "stepfun-ai/Step1X-3D",
                        "JeffreyXiang/TRELLIS-image-large"
                    ]
                )
            ]
        case .voice:
            return [
                ModalitySubRank(
                    id: "voice_cloning",
                    label: "Voice Cloning & Multilingual",
                    symbol: "person.wave.2.fill",
                    subtitle: "Ranked for zero-shot voice cloning, 23+ languages & MIT/Apache 2.0 licenses",
                    orderedRepoIDs: [
                        "ResembleAI/chatterbox",
                        "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit",
                        "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-bf16",
                        "LiquidAI/LFM3-Audio-2B-MLX-4bit"
                    ]
                ),
                ModalitySubRank(
                    id: "voice_expressive",
                    label: "Expressive & Dialogue",
                    symbol: "theatermasks.fill",
                    subtitle: "Ranked for natural laughs, sighs, acting & two-speaker podcast dialogue",
                    orderedRepoIDs: [
                        "canopylabs/orpheus-3b-0.1-ft",
                        "mlx-community/Dia-1.6B-4bit",
                        "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-bf16",
                        "ResembleAI/chatterbox"
                    ]
                ),
                ModalitySubRank(
                    id: "voice_fast",
                    label: "Ultra-Fast / Realtime",
                    symbol: "bolt.fill",
                    subtitle: "Ranked for sub-200ms streaming latency & <2 GB RAM on Apple Silicon",
                    orderedRepoIDs: [
                        "mlx-community/Kokoro-82M-bf16",
                        "kyutai/pocket-tts",
                        "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit",
                        "LiquidAI/LFM3-Audio-2B-MLX-4bit"
                    ]
                )
            ]
        case .transcription:
            return [
                ModalitySubRank(
                    id: "asr_multilingual",
                    label: "Multilingual & Noisy Rooms",
                    symbol: "globe",
                    subtitle: "Ranked by HF Open ASR Leaderboard WER, accents & noisy room accuracy",
                    orderedRepoIDs: [
                        "Qwen/Qwen3-ASR-1.7B-hf",
                        "mlx-community/whisper-large-v3-mlx",
                        "mlx-community/whisper-large-v3-turbo-asr-fp16",
                        "mlx-community/whisper-large-v3-turbo-asr-4bit"
                    ]
                ),
                ModalitySubRank(
                    id: "asr_english",
                    label: "Fastest English + Timestamps",
                    symbol: "bolt.fill",
                    subtitle: "Ranked for 30–50× realtime Apple Silicon speed & word-level timestamps",
                    orderedRepoIDs: [
                        "mlx-community/parakeet-tdt-0.6b-v2",
                        "mlx-community/whisper-large-v3-turbo-asr-4bit",
                        "Qwen/Qwen3-ASR-1.7B-hf"
                    ]
                ),
                ModalitySubRank(
                    id: "asr_compact",
                    label: "Compact / Low-RAM (< 1 GB)",
                    symbol: "memorychip",
                    subtitle: "Smallest Apple Silicon MLX transcription models under 1 GB download",
                    orderedRepoIDs: [
                        "mlx-community/whisper-large-v3-turbo-asr-4bit",
                        "mlx-community/parakeet-tdt-0.6b-v2",
                        "mlx-community/whisper-large-v3-turbo-asr-fp16"
                    ]
                )
            ]
        case .music:
            return [
                ModalitySubRank(
                    id: "music_vocals",
                    label: "Full Songs + Vocals",
                    symbol: "mic.fill",
                    subtitle: "Ranked for lyrics-to-song vocals + full-band local generation",
                    orderedRepoIDs: [
                        "audio-cpp/Yue2-3B-GGUF",
                        "ACE-Step/acestep-v15-xl-turbo",
                        "mlx-community/ACE-Step-1.5-turbo-bf16"
                    ]
                ),
                ModalitySubRank(
                    id: "music_studio",
                    label: "Studio Instrumental",
                    symbol: "pianokeys",
                    subtitle: "Ranked for studio arrangement quality, stereo separation & diffusion fidelity",
                    orderedRepoIDs: [
                        "ACE-Step/acestep-v15-xl-turbo",
                        "mlx-community/ACE-Step-1.5-turbo-bf16",
                        "facebook/musicgen-large",
                        "facebook/musicgen-small"
                    ]
                ),
                ModalitySubRank(
                    id: "music_fast",
                    label: "Fast / Low-RAM (< 4 GB)",
                    symbol: "bolt.fill",
                    subtitle: "Quickest local music & loop generators for 8–16 GB laptops",
                    orderedRepoIDs: [
                        "facebook/musicgen-small",
                        "audio-cpp/Yue2-3B-GGUF",
                        "mlx-community/ACE-Step-1.5-turbo-bf16"
                    ]
                )
            ]
        default:
            return []
        }
    }
}

/// Reusable structured model card used in both per-section drawers and the All-Category Downloads Hub.
struct DownloadableModelRowCard: View {
    let model: DownloadableSectionModel
    var showCategoryBadge: Bool = false
    var rankPosition: Int? = nil
    var onModelDownloaded: (@MainActor @Sendable () -> Void)? = nil

    @ObservedObject private var downloader = SectionModelDownloader.shared
    @State private var copied = false

    private let mac = LocalMacProfile.current

    var body: some View {
        let taskState = downloader.states[model.id] ?? SectionDownloadTaskState()
        let installed = downloader.installedIDs.contains(model.id)
        let fit = model.fit(for: mac)

        VStack(alignment: .leading, spacing: 7) {
            // Row 1: Name, Category/Tier/Fit Badges, Primary Action Buttons
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if let rankPosition {
                            let rankColor: Color = rankPosition == 1 ? Theme.gold : (rankPosition == 2 ? Theme.textPrimary : (rankPosition == 3 ? Theme.vizAmber : Theme.vizCyan))
                            Text("#\(rankPosition)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(rankPosition == 1 ? Color.black : rankColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(rankPosition == 1 ? Theme.gold : rankColor.opacity(0.16), in: Capsule())
                        }
                        if showCategoryBadge {
                            Label(model.category.rawValue, systemImage: model.category.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.vizCyan)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.vizCyan.opacity(0.12), in: Capsule())
                        }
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
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 8)

                // Clean action buttons
                HStack(spacing: 6) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.repoID, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copied = false
                        }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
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
                        Button("Pause") { downloader.pause(model) }
                            .buttonStyle(QuietButtonStyle())
                        Button("Cancel") { downloader.cancel(model) }
                            .buttonStyle(QuietButtonStyle())
                    case .paused:
                        Button("Resume") { downloader.resume(model) }
                            .buttonStyle(GoldButtonStyle())
                        Button("Cancel") { downloader.cancel(model) }
                            .buttonStyle(QuietButtonStyle())
                    case .completed:
                        Button("Verify") { downloader.verifyIntegrity(model) }
                            .buttonStyle(QuietButtonStyle())
                        if installed {
                            Button("Remove") { downloader.removeInstalled(model) }
                                .buttonStyle(QuietButtonStyle())
                        }
                    case .failed:
                        Button("Retry") { downloader.download(model, onComplete: onModelDownloaded) }
                            .buttonStyle(GoldButtonStyle())
                    case .idle, .cancelled:
                        if installed {
                            Button("Verify") { downloader.verifyIntegrity(model) }
                                .buttonStyle(QuietButtonStyle())
                            Button("Remove") { downloader.removeInstalled(model) }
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
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.vizAmber)
                    Text("Performance: \(model.performanceHint)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 4) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.vizCyan)
                    Text("Laptop: \(model.bestLaptopHint)")
                        .font(.system(size: 11.5))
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
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            } else if !taskState.lastLine.isEmpty && taskState.phase != .idle {
                Text(taskState.lastLine)
                    .font(.system(size: 11, design: .monospaced))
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
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
            Text("\(label):")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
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

/// Hardware-aware, size-range filterable model downloader card embedded inside each workspace tab.
struct SectionModelDownloadCard: View {
    private enum FitFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case bestFit = "Best for My Mac"
        case installed = "Installed"
        var id: String { rawValue }
    }

    let category: SectionModelCategory
    var startExpanded: Bool = false
    var onModelDownloaded: (@MainActor @Sendable () -> Void)? = nil

    @ObservedObject private var downloader = SectionModelDownloader.shared
    @State private var expanded = false
    @State private var didInitExpand = false
    @State private var selectedSubCategory: SectionModelCategory? = nil
    @State private var selectedSubRankID: String? = nil
    @State private var fitFilter: FitFilter = .all
    @State private var sizeRange: ModelSizeRange = .all
    @State private var customRepo = ""

    private let mac = LocalMacProfile.current

    private var activeCategory: SectionModelCategory {
        selectedSubCategory ?? category
    }

    private var modalitySubRanks: [ModalitySubRank] {
        ModalitySubRank.rankings(for: category)
    }

    private var activeSubRank: ModalitySubRank? {
        guard let id = selectedSubRankID else { return nil }
        return modalitySubRanks.first { $0.id == id }
    }

    private var allItems: [DownloadableSectionModel] {
        let base = downloader.models(for: activeCategory)
        guard let sub = activeSubRank else { return base }
        var byRepo: [String: DownloadableSectionModel] = [:]
        for m in base {
            if byRepo[m.repoID] == nil { byRepo[m.repoID] = m }
        }
        return sub.orderedRepoIDs.compactMap { byRepo[$0] }
    }

    private var availableSizeRanges: [ModelSizeRange] {
        ModelSizeRange.allCases.filter { range in
            range == .all || allItems.contains { range.matches(sizeGB: $0.sizeGB) }
        }
    }

    private var filteredItems: [DownloadableSectionModel] {
        allItems.filter { model in
            let matchesFit: Bool
            switch fitFilter {
            case .all: matchesFit = true
            case .bestFit:
                let f = model.fit(for: mac)
                matchesFit = (f == .ideal || f == .good)
            case .installed:
                matchesFit = downloader.installedIDs.contains(model.id)
            }
            return matchesFit && sizeRange.matches(sizeGB: model.sizeGB)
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
            title: "\(activeCategory.rawValue) Models · Download & Hardware Match",
            subtitle: "Ranked by category & size range · Specs, parameters, expected Apple Silicon performance, and 1-click download"
        ) {
            // Top summary + laptop hardware strip
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.vizCyan)
                    Text("\(mac.chipName) · \(mac.ramGB) GB RAM · \(mac.freeDiskGB) GB free")
                        .font(.system(size: 12, weight: .medium))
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
                    // Fit filter bar
                    HStack(spacing: 8) {
                        Picker("", selection: $fitFilter) {
                            ForEach(FitFilter.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 300)

                        Spacer()
                        Text("Your Mac tier: \(mac.tierLabel)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 2)

                    // Category-wise ranking selector for LLM views (Live Models & Chat)
                    if category == .llm {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Category Rank:")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                ForEach(SectionModelCategory.llmTaskCategories) { cat in
                                    let selected = (activeCategory == cat)
                                    Button {
                                        selectedSubCategory = cat
                                        sizeRange = .all
                                        downloader.refreshInstalledStatus(for: cat)
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: cat.symbol)
                                                .font(.system(size: 11))
                                            Text(cat == .llm ? "All (By Size)" : cat.rawValue)
                                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                        }
                                        .foregroundStyle(selected ? Color.black : Theme.textPrimary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(selected ? Theme.vizCyan : Theme.surfaceSunken, in: Capsule())
                                        .overlay(Capsule().strokeBorder(selected ? Theme.vizCyan : Theme.separator.opacity(0.7), lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Category-wise sub-ranking selector for non-LLM Studio tabs (Image, Video, 3D, Voice, Transcription, Music)
                    if !modalitySubRanks.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Category Rank:")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                let allSelected = (selectedSubRankID == nil)
                                Button {
                                    selectedSubRankID = nil
                                    sizeRange = .all
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: category.symbol)
                                            .font(.system(size: 11))
                                        Text("All (By Rank)")
                                            .font(.system(size: 11.5, weight: allSelected ? .semibold : .medium))
                                    }
                                    .foregroundStyle(allSelected ? Color.black : Theme.textPrimary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(allSelected ? Theme.vizCyan : Theme.surfaceSunken, in: Capsule())
                                    .overlay(Capsule().strokeBorder(allSelected ? Theme.vizCyan : Theme.separator.opacity(0.7), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)

                                ForEach(modalitySubRanks) { sub in
                                    let selected = (selectedSubRankID == sub.id)
                                    Button {
                                        selectedSubRankID = sub.id
                                        sizeRange = .all
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: sub.symbol)
                                                .font(.system(size: 11))
                                            Text(sub.label)
                                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                        }
                                        .foregroundStyle(selected ? Color.black : Theme.textPrimary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(selected ? Theme.vizCyan : Theme.surfaceSunken, in: Capsule())
                                        .overlay(Capsule().strokeBorder(selected ? Theme.vizCyan : Theme.separator.opacity(0.7), lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if let sub = activeSubRank {
                            HStack(spacing: 5) {
                                Image(systemName: sub.symbol)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.vizCyan)
                                Text("\(sub.label): \(sub.subtitle)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }

                    // Size range pills
                    if availableSizeRanges.count > 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Size Range:")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                ForEach(availableSizeRanges) { range in
                                    let selected = (sizeRange == range)
                                    Button {
                                        sizeRange = range
                                    } label: {
                                        Text(range.rawValue)
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected ? Color.black : Theme.textPrimary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(selected ? Theme.gold : Theme.surfaceSunken, in: Capsule())
                                            .overlay(Capsule().strokeBorder(selected ? Theme.gold : Theme.separator.opacity(0.7), lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if filteredItems.isEmpty {
                        Text(fitFilter == .installed
                             ? "No \(category.rawValue.lowercased()) models installed in this size range yet — switch to All or Best for My Mac to download."
                             : "No models match this combination of size range and RAM filter.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(Array(filteredItems.enumerated()), id: \.element.id) { idx, model in
                            DownloadableModelRowCard(
                                model: model,
                                showCategoryBadge: false,
                                rankPosition: activeSubRank != nil ? (idx + 1) : nil,
                                onModelDownloaded: onModelDownloaded
                            )
                        }
                    }

                    Divider().opacity(0.4)

                    // Custom Hugging Face Repo downloader
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Download Any Custom Hugging Face Model")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 8) {
                            TextField(category.customPlaceholder, text: $customRepo)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5, design: .monospaced))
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
                if startExpanded || installedCount == 0 {
                    expanded = true
                }
            }
        }
    }
}

/// Full All-Category Model Download Hub embedded in the Downloads tab so users can
/// browse and download Text, Coding, Image, Video, Voice, Transcription, Music & 3D
/// models in one unified, size-range filtered view.
struct AllModelsDownloadHubView: View {
    private enum FitFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case bestFit = "Best for My Mac"
        case installed = "Installed"
        var id: String { rawValue }
    }

    var onModelDownloaded: (@MainActor @Sendable () -> Void)? = nil

    @ObservedObject private var downloader = SectionModelDownloader.shared
    @State private var selectedCategory: SectionModelCategory? = nil
    @State private var sizeRange: ModelSizeRange = .all
    @State private var fitFilter: FitFilter = .all
    @State private var searchQuery = ""
    @State private var customCategory: SectionModelCategory = .llm
    @State private var customRepo = ""

    private let mac = LocalMacProfile.current

    private var baseItems: [DownloadableSectionModel] {
        if let selectedCategory {
            return downloader.models(for: selectedCategory)
        }
        return downloader.allModels()
    }

    private var filteredItems: [DownloadableSectionModel] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return baseItems.filter { model in
            let matchesFit: Bool
            switch fitFilter {
            case .all: matchesFit = true
            case .bestFit:
                let f = model.fit(for: mac)
                matchesFit = (f == .ideal || f == .good)
            case .installed:
                matchesFit = downloader.installedIDs.contains(model.id)
            }
            let matchesSize = sizeRange.matches(sizeGB: model.sizeGB)
            let matchesSearch = q.isEmpty
                || model.name.lowercased().contains(q)
                || model.repoID.lowercased().contains(q)
                || model.summary.lowercased().contains(q)
                || model.tierBadge.lowercased().contains(q)
                || model.category.rawValue.lowercased().contains(q)
            return matchesFit && matchesSize && matchesSearch
        }
    }

    private var totalInstalledCount: Int {
        downloader.allModels().filter { downloader.installedIDs.contains($0.id) }.count
    }

    var body: some View {
        SectionCard(
            title: "All-Category Model Download Hub",
            subtitle: "Top local models for Text, Coding, Image, Video, Voice, Transcription, Music & 3D — filtered by size range and your Mac's RAM"
        ) {
            VStack(alignment: .leading, spacing: 11) {
                // Hardware + inventory strip
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.vizCyan)
                        Text("\(mac.chipName) · \(mac.ramGB) GB RAM · \(mac.freeDiskGB) GB free · \(mac.tierLabel)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Theme.background.opacity(0.75), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.separator.opacity(0.8)))

                    StatusPill(
                        text: "\(totalInstalledCount)/\(downloader.allModels().count) INSTALLED",
                        color: totalInstalledCount > 0 ? Theme.success : Theme.warning
                    )
                    Spacer()
                }

                // Category selector chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        categoryChip(title: "All Categories", symbol: "square.grid.2x2.fill", isSelected: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(SectionModelCategory.allCases) { cat in
                            categoryChip(title: cat.rawValue, symbol: cat.symbol, isSelected: selectedCategory == cat) {
                                selectedCategory = cat
                                customCategory = cat
                            }
                        }
                    }
                }

                // Size range pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Size Range:")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        ForEach(ModelSizeRange.allCases) { range in
                            let selected = (sizeRange == range)
                            Button {
                                sizeRange = range
                            } label: {
                                Text(range.rawValue)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.black : Theme.textPrimary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(selected ? Theme.gold : Theme.surfaceSunken, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? Theme.gold : Theme.separator.opacity(0.7), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Fit filter + search box
                HStack(spacing: 10) {
                    Picker("", selection: $fitFilter) {
                        ForEach(FitFilter.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 300)

                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                        TextField("Filter by model, params, or task…", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator.opacity(0.8)))

                    Text("\(filteredItems.count) shown")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }

                if filteredItems.isEmpty {
                    Text("No models match your current category, size range, and RAM filter. Try switching Size Range to All Sizes.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(filteredItems) { model in
                        DownloadableModelRowCard(
                            model: model,
                            showCategoryBadge: selectedCategory == nil,
                            onModelDownloaded: onModelDownloaded
                        )
                    }
                }

                Divider().opacity(0.4)

                // Custom Hugging Face repo downloader with category picker
                VStack(alignment: .leading, spacing: 5) {
                    Text("Download Any Custom Hugging Face Model")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 8) {
                        Picker("", selection: $customCategory) {
                            ForEach(SectionModelCategory.allCases) { cat in
                                Text(cat.rawValue).tag(cat)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 125)

                        TextField(customCategory.customPlaceholder, text: $customRepo)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))

                        Button {
                            let repo = customRepo
                            customRepo = ""
                            downloader.downloadCustom(repoID: repo, category: customCategory, onComplete: onModelDownloaded)
                        } label: {
                            Label("Download Repo", systemImage: "arrow.down.to.line")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(!customRepo.contains("/"))
                    }
                }
            }
        }
        .onAppear {
            downloader.refreshAllInstalledStatus()
        }
    }

    private func categoryChip(title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5))
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Color.black : Theme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isSelected ? Theme.accent : Theme.surfaceSunken, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Theme.accent : Theme.separator.opacity(0.75), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}

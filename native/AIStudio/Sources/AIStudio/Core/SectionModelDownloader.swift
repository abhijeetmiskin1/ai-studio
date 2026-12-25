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

struct DownloadableSectionModel: Identifiable, Hashable {
    let id: String
    let name: String
    let repoID: String
    let category: SectionModelCategory
    let sizeHint: String
    let summary: String
    let externalRelativeDir: String?
    let scriptName: String?

    init(
        id: String? = nil,
        name: String,
        repoID: String,
        category: SectionModelCategory,
        sizeHint: String,
        summary: String,
        externalRelativeDir: String? = nil,
        scriptName: String? = nil
    ) {
        self.id = id ?? "\(category.rawValue.lowercased())::\(repoID)"
        self.name = name
        self.repoID = repoID
        self.category = category
        self.sizeHint = sizeHint
        self.summary = summary
        self.externalRelativeDir = externalRelativeDir
        self.scriptName = scriptName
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
                sizeHint: "~3.8 GB",
                summary: "Fast 8-step on-device image generation (MFlux)"
            ),
            DownloadableSectionModel(
                name: "FLUX.2 Klein 4B Q4",
                repoID: "mflux-community/flux2-klein-4b-mflux-q4",
                category: .image,
                sizeHint: "~2.8 GB",
                summary: "Image-to-image editing & style transfer (MFlux)"
            ),
            DownloadableSectionModel(
                name: "FLUX.1 Schnell 4-bit",
                repoID: "dhairyashil/FLUX.1-schnell-mflux-4bit",
                category: .image,
                sizeHint: "~6.5 GB",
                summary: "High-detail 4-step text-to-image (MFlux)"
            ),
        ],
        .video: [
            DownloadableSectionModel(
                name: "FastMetal 5B QAD (720p MLX)",
                repoID: "FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers",
                category: .video,
                sizeHint: "~9.5 GB",
                summary: "3-step native 720p Apple Silicon text-to-video",
                externalRelativeDir: "Video/FastMetal-5B-QAD",
                scriptName: "fastmetal_fetch.sh"
            ),
            DownloadableSectionModel(
                name: "Wan 2.1 T2V 1.3B (8-bit)",
                repoID: "mlx-community/Wan2.1-T2V-1.3B-8bit",
                category: .video,
                sizeHint: "~2.1 GB",
                summary: "Lightweight local text-to-video (Shuttrr / MLX)"
            ),
            DownloadableSectionModel(
                name: "LTX-Video 0.9.5",
                repoID: "Lightricks/LTX-Video-0.9.5",
                category: .video,
                sizeHint: "~7.8 GB",
                summary: "Diffusers text-to-video checkpoint",
                externalRelativeDir: "Video/LTX-Video-0.9.5",
                scriptName: "ltx_fetch.sh"
            ),
        ],
        .voice: [
            DownloadableSectionModel(
                name: "Qwen3-TTS 1.7B CustomVoice (4-bit)",
                repoID: "mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit",
                category: .voice,
                sizeHint: "~1.2 GB",
                summary: "Expressive multi-voice neural speech (MLX)"
            ),
            DownloadableSectionModel(
                name: "Kokoro 82M (bf16)",
                repoID: "mlx-community/Kokoro-82M-bf16",
                category: .voice,
                sizeHint: "~330 MB",
                summary: "Ultra-fast lightweight neural TTS (MLX)"
            ),
        ],
        .transcription: [
            DownloadableSectionModel(
                name: "Whisper Large V3 Turbo (fp16)",
                repoID: "mlx-community/whisper-large-v3-turbo-asr-fp16",
                category: .transcription,
                sizeHint: "~1.6 GB",
                summary: "High-accuracy local speech-to-text (MLX)"
            ),
            DownloadableSectionModel(
                name: "Whisper Large V3 Turbo (4-bit)",
                repoID: "mlx-community/whisper-large-v3-turbo-asr-4bit",
                category: .transcription,
                sizeHint: "~500 MB",
                summary: "Compact low-RAM speech-to-text (MLX)"
            ),
        ],
        .music: [
            DownloadableSectionModel(
                name: "ACE-Step 1.5 Turbo (bf16)",
                repoID: "mlx-community/ACE-Step-1.5-turbo-bf16",
                category: .music,
                sizeHint: "~3.5 GB",
                summary: "Local instrumental music generation (MLX)"
            ),
        ],
        .llm: [
            DownloadableSectionModel(
                name: "Qwen 2.5 7B Instruct (GGUF)",
                repoID: "bartowski/Qwen2.5-7B-Instruct-GGUF",
                category: .llm,
                sizeHint: "~4.7 GB",
                summary: "Balanced general chat & coding LLM"
            ),
            DownloadableSectionModel(
                name: "Gemma 3 4B IT (GGUF)",
                repoID: "lmstudio-community/gemma-3-4b-it-GGUF",
                category: .llm,
                sizeHint: "~2.8 GB",
                summary: "Fast compact assistant for 8–16 GB Macs"
            ),
            DownloadableSectionModel(
                name: "DeepSeek R1 Distill Qwen 7B",
                repoID: "lmstudio-community/DeepSeek-R1-Distill-Qwen-7B-GGUF",
                category: .llm,
                sizeHint: "~4.7 GB",
                summary: "Strong step-by-step reasoning LLM"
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

    func isInstalledOnDisk(_ model: DownloadableSectionModel) -> Bool {
        let fm = FileManager.default
        if let rel = model.externalRelativeDir {
            let extPath = StudioPaths.externalModelsRoot.appendingPathComponent(rel)
            if hasNonEmptyFiles(at: extPath, fm: fm) { return true }
        }
        let slug = sanitizeSlug(model.repoID)
        let extCustom = StudioPaths.externalModelsRoot
            .appendingPathComponent(model.category.subfolder)
            .appendingPathComponent(slug)
        if hasNonEmptyFiles(at: extCustom, fm: fm) { return true }

        // Check standard Hugging Face cache (~/.cache/huggingface/hub/models--org--repo)
        let hfFolder = "models--" + model.repoID.replacingOccurrences(of: "/", with: "--")
        let hfSnap = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".cache/huggingface/hub")
            .appendingPathComponent(hfFolder)
            .appendingPathComponent("snapshots")
        if hasNonEmptyFiles(at: hfSnap, fm: fm) { return true }

        // Check LM Studio models directory for LLMs
        if model.category == .llm {
            let lmRoot = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent(".lmstudio/models")
            let direct = lmRoot.appendingPathComponent(model.repoID)
            if hasNonEmptyFiles(at: direct, fm: fm) { return true }
            let imported = lmRoot.appendingPathComponent("local-imports").appendingPathComponent(slug)
            if hasNonEmptyFiles(at: imported, fm: fm) { return true }
        }
        return false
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
            sizeHint: "Custom HF",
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
            targetDir = "" // Let Hugging Face cache handle MFlux / mlx-audio / Whisper / ACE-Step natively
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
        // Shell wrapper tries native tool first (lms get for LLMs, hf / huggingface-cli / python3 huggingface_hub for all).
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

/// Reusable collapsible model-downloader card embedded directly inside each section tab.
struct SectionModelDownloadCard: View {
    let category: SectionModelCategory
    var onModelDownloaded: (@MainActor @Sendable () -> Void)? = nil

    @ObservedObject private var downloader = SectionModelDownloader.shared
    @State private var expanded = false
    @State private var customRepo = ""

    private var items: [DownloadableSectionModel] {
        downloader.models(for: category)
    }

    private var installedCount: Int {
        items.filter { downloader.installedIDs.contains($0.id) }.count
    }

    private var activeCount: Int {
        items.filter { downloader.states[$0.id]?.phase == .downloading }.count
    }

    var body: some View {
        SectionCard(
            title: "\(category.rawValue) Models · Download & Install",
            subtitle: "Download \(category.rawValue.lowercased()) models directly in this tab"
        ) {
            HStack(spacing: 8) {
                StatusPill(
                    text: "\(installedCount)/\(items.count) INSTALLED",
                    color: installedCount > 0 ? Theme.success : Theme.textSecondary
                )
                if activeCount > 0 {
                    StatusPill(text: "\(activeCount) DOWNLOADING", color: Theme.accent)
                }
                Spacer()
                Button(expanded ? "Hide Downloader" : "Download Models") {
                    withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
                }
                .buttonStyle(QuietButtonStyle())
            }

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { model in
                        modelRow(model)
                    }

                    Divider().opacity(0.4)

                    HStack(spacing: 8) {
                        TextField("Custom Hugging Face repo (\(category.customPlaceholder))", text: $customRepo)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                        Button("Download Repo") {
                            let repo = customRepo
                            customRepo = ""
                            downloader.downloadCustom(repoID: repo, category: category, onComplete: onModelDownloaded)
                        }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(!customRepo.contains("/"))
                    }
                }
                .padding(.top, 4)
            }
        }
        .onAppear {
            downloader.refreshInstalledStatus(for: category)
        }
    }

    private func modelRow(_ model: DownloadableSectionModel) -> some View {
        let state = downloader.states[model.id] ?? SectionDownloadTaskState()
        let installed = downloader.installedIDs.contains(model.id)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(model.name)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(model.sizeHint)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                        if installed {
                            StatusPill(text: "INSTALLED", color: Theme.success)
                        }
                    }
                    Text("\(model.summary) · \(model.repoID)")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                switch state.phase {
                case .downloading:
                    ProgressView().controlSize(.small)
                    Button("Cancel") { downloader.cancel(model) }
                        .buttonStyle(QuietButtonStyle())
                case .completed:
                    Button("Re-verify") { downloader.download(model, onComplete: onModelDownloaded) }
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
                        Button("Download") {
                            downloader.download(model, onComplete: onModelDownloaded)
                        }
                        .buttonStyle(GoldButtonStyle())
                    }
                }
            }

            if !state.lastLine.isEmpty && state.phase != .idle {
                Text(state.lastLine)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(isError(state.phase) ? Theme.failure : Theme.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator.opacity(0.7)))
    }

    private func isError(_ phase: SectionDownloadTaskState.Phase) -> Bool {
        if case .failed = phase { return true }
        return false
    }
}

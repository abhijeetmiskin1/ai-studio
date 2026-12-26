import SwiftUI

/// Video generation across the installed local video models. Runs through the
/// same job engine as every other capability; only T2V is offered.
struct VideoStudioView: View {
    @EnvironmentObject private var state: AppState
    private enum Engine: String, CaseIterable, Identifiable {
        case wan = "Wan 2.1 1.3B"
        case ltx = "LTX-Video 0.9.5"
        case fastmetal = "FastMetal 5B"
        var id: String { rawValue }
    }
    @State private var engine: Engine = VideoStudioView.defaultEngine
    @State private var prompt = "A red fox running through fresh snow, cinematic"
    @State private var width = 384
    @State private var height = 640
    @State private var frames = 25
    @State private var steps = 40
    @State private var fast = false
    @State private var fastMetalReady = false
    @State private var ltxReady = false
    @State private var busy = false
    @State private var cancelRequested = false
    @State private var status = ""
    @State private var jobID: String?
    @State private var output: String?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Video Studio",
                    subtitle: "Native local text-to-video on Apple Silicon",
                    symbol: "film.fill",
                    colors: [Theme.vizCyan, Theme.accent],
                    badge: engine.rawValue)

                SectionCard(title: "Model", subtitle: "T2V only — image-to-video is not supported by these MLX paths") {
                    Picker("Engine", selection: $engine) {
                        ForEach(Engine.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if engine == .fastmetal {
                        HStack(spacing: 8) {
                            StatusPill(text: fastMetalReady ? "READY" : "DOWNLOADING",
                                       color: fastMetalReady ? Theme.success : Theme.warning)
                            Text(fastMetalReady
                                 ? "FastMetal 5B INT8 is installed and verified."
                                 : "Weights are still downloading; Generate unlocks when complete.")
                                .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                        }
                    } else if engine == .ltx {
                        HStack(spacing: 8) {
                            StatusPill(text: ltxReady ? "READY" : "CHECKPOINT INCOMPLETE",
                                       color: ltxReady ? Theme.success : Theme.warning)
                            Text(ltxReady
                                 ? "LTX-Video 0.9.5 diffusers weights are present."
                                 : "LTX needs its transformer and VAE weights; Generate stays disabled.")
                                .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }

                SectionModelDownloadCard(category: .video) {
                    fastMetalReady = Self.fastMetalAssetsPresent()
                    ltxReady = Self.ltxAssetsPresent()
                    Task { await state.refresh(full: true) }
                }

                SectionCard(title: "Prompt", subtitle: "Describe motion, subject and camera") {
                    TextEditor(text: $prompt)
                        .font(.system(size: 13))
                        .frame(minHeight: 80)
                        .scrollContentBackground(.hidden)
                        .padding(7)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
                    HStack(spacing: 10) {
                        Stepper("Width \(width)", value: $width, in: 256...1280, step: 64)
                        Stepper("Height \(height)", value: $height, in: 256...1280, step: 64)
                        Stepper("Frames \(frames)", value: $frames, in: 9...121, step: 8)
                        if engine != .fastmetal {
                            Stepper("Steps \(steps)", value: $steps, in: 10...60, step: 5)
                        } else {
                            Text("3-step DMD").font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    HStack(spacing: 8) {
                        Button("Draft") { applyPreset(draft: true) }
                        Button("Standard") { applyPreset(draft: false) }
                        Button("High") { applyPreset(draft: false, high: true) }
                    }
                    .buttonStyle(QuietButtonStyle())
                    if engine == .fastmetal {
                        Toggle("Fast mode (RIFE interpolation)", isOn: $fast)
                        Text("Standard/High use FastMetal's native 704×1280 (720p) grid.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        Text("High (448×704) wants ~10 GB free; the engine holds the job until memory fits.")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        Button(busy ? "Generating…" : "Generate video") { Task { await generate() } }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(busy || prompt.isEmpty
                                      || (engine == .fastmetal && !fastMetalReady)
                                      || (engine == .ltx && !ltxReady))
                        if busy {
                            Button("Stop") { Task { await stop() } }
                                .buttonStyle(QuietButtonStyle())
                        }
                        if let output {
                            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: output)) }
                                .buttonStyle(QuietButtonStyle())
                            Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: output)]) }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                }

                if !status.isEmpty || output != nil {
                    SectionCard(title: "Job", subtitle: jobID ?? "") {
                        if !status.isEmpty { Text(status).font(.system(size: 12.5)) }
                        if let output {
                            Text(output).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
                if let error { ErrorBanner(message: error) }
            }
            .padding(18)
        }
        .background(Color.clear)
        .onChange(of: engine) { _, newEngine in
            if newEngine == .fastmetal { applyPreset(draft: false) }
        }
        .task(id: engine) {
            if engine == .fastmetal { fastMetalReady = Self.fastMetalAssetsPresent() }
            if engine == .ltx { ltxReady = Self.ltxAssetsPresent() }
        }
    }

    /// Prefer the native-720p FastMetal engine once its weights are installed.
    private static var defaultEngine: Engine {
        fastMetalAssetsPresent() ? .fastmetal : .wan
    }

    /// All FastMetal weights the runner needs before it can start.
    private static func fastMetalAssetsPresent() -> Bool {
        let base = StudioPaths.externalModelsRoot
            .appendingPathComponent("Video/FastMetal-5B-QAD")
        let required = [
            "mlx_dit.safetensors",
            "vae/diffusion_pytorch_model.safetensors",
            "text_encoder/model-00001-of-00003.safetensors",
            "text_encoder/model-00002-of-00003.safetensors",
            "text_encoder/model-00003-of-00003.safetensors",
            "tokenizer/tokenizer.json",
        ]
        return required.allSatisfy {
            FileManager.default.fileExists(atPath: base.appendingPathComponent($0).path)
        }
    }

    /// LTX needs its transformer + VAE weights, not just the text encoder.
    private static func ltxAssetsPresent() -> Bool {
        let base = StudioPaths.externalModelsRoot
            .appendingPathComponent("Video/LTX-Video-0.9.5")
        let fm = FileManager.default
        guard fm.fileExists(atPath: base.appendingPathComponent("model_index.json").path),
              fm.fileExists(atPath: base.appendingPathComponent("vae/config.json").path)
        else { return false }
        let transformer = base.appendingPathComponent("transformer")
        let weights = (try? fm.contentsOfDirectory(atPath: transformer.path))?
            .contains { $0.hasSuffix(".safetensors") } ?? false
        return weights
    }

    private func applyPreset(draft: Bool, high: Bool = false) {
        switch engine {
        case .fastmetal:
            if draft { width = 448; height = 832; frames = 41 }
            else if high { width = 704; height = 1280; frames = 121 }
            else { width = 704; height = 1280; frames = 81 }
        case .wan, .ltx:
            if draft { width = 320; height = 512; frames = 17; steps = 25 }
            else if high { width = 448; height = 704; frames = 25; steps = 40 }
            else { width = 384; height = 640; frames = 25; steps = 40 }
        }
    }

    @MainActor private func stop() async {
        guard let id = jobID else { return }
        cancelRequested = true
        status = "Stopping…"
        try? await state.api.cancel(id)
    }

    @MainActor private func generate() async {
        busy = true; error = nil; output = nil; status = "Submitting…"; cancelRequested = false
        let startedAt = Date()
        defer { busy = false }
        do {
            let cap: String
            let model: String
            var payload: [String: JSONValue] = ["prompt": .string(prompt)]
            switch engine {
            case .wan:
                cap = "wan_video"; model = "wan2.1-t2v-1.3b-8bit"
                payload["width"] = .number(Double(width))
                payload["height"] = .number(Double(height))
                payload["num_frames"] = .number(Double(frames))
                payload["steps"] = .number(Double(steps))
            case .ltx:
                cap = "ltx_video"; model = "ltx-video-095"
            case .fastmetal:
                cap = "fastmetal_video"; model = "fastmetal-5b-mlx"
                payload["width"] = .number(Double(width))
                payload["height"] = .number(Double(height))
                payload["num_frames"] = .number(Double(frames))
                payload["steps"] = .number(Double(steps))
                payload["fast"] = .bool(fast)
            }
            let res = try await state.api.submitRaw(capability: cap, model: model, payload: payload)
            guard let id = res.id else { throw NSError(domain: "video", code: 1) }
            jobID = id
            status = "Queued"
            for _ in 0..<900 {
                if cancelRequested { status = "Stopped"; break }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let detail = try await state.api.job(id)
                guard let job = detail.job else { continue }
                status = "\(job.state ?? "—") \(job.waitReason ?? "") · \(Int(Date().timeIntervalSince(startedAt)))s"
                if ["COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"].contains(job.state ?? "") {
                    output = job.outputPath
                    if job.state == "FAILED" { error = job.error ?? "generation failed" }
                    break
                }
            }
        } catch { self.error = error.localizedDescription }
    }
}

/// 3D models are staged but their runtimes are CUDA/NVIDIA only.
struct ThreeDStudioView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var registry = RegistryStore.shared
    private var items: [RegistryModel] {
        registry.models.filter { $0.tasks?.contains("image_to_3d") == true }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "3D Studio",
                    subtitle: "Installed 3D assets and their runtime requirements",
                    symbol: "cube.transparent.fill",
                    colors: [Theme.vizPurple, Theme.accent],
                    badge: "\(items.count) models"
                ) {
                    Button("Open Compute Fabric") { state.workspace = .compute }
                        .buttonStyle(QuietButtonStyle())
                }

                SectionModelDownloadCard(category: .threeD) {
                    registry.loadIfNeeded()
                    Task { await state.refresh(full: true) }
                }

                if items.isEmpty {
                    SectionCard(title: "No 3D models", subtitle: "Install Hunyuan3D or TRELLIS") {
                        Text("No image-to-3D models are registered.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                ForEach(items) { model in
                    SectionCard(title: model.id, subtitle: model.source ?? "") {
                        HStack {
                            Text("\(model.quant ?? "—") · \(String(format: "%.2f", model.sizeGB ?? 0)) GB")
                                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            StatusPill(text: model.runtimeSupported == true ? "Available" : "Remote GPU Only",
                                       color: model.runtimeSupported == true ? Theme.success : Theme.warning)
                        }
                        if let limits = model.knownLimitations, !limits.isEmpty {
                            ForEach(limits, id: \.self) { Text("• \($0)").font(.system(size: 12)).foregroundStyle(Theme.textSecondary) }
                        } else {
                            Text("Requires a remote NVIDIA GPU node; no local MPS path.")
                                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .padding(18)
        }
        .onAppear { registry.loadIfNeeded() }
        .background(Color.clear)
    }
}
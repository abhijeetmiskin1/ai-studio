import AppKit
import SwiftUI

struct ImageStudioView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var mode = 0

    // Create
    @State private var prompt = ""
    @State private var width = 512
    @State private var height = 512
    @State private var steps = 8
    @State private var seed = 42

    // Edit
    @State private var sourceImage: String = ""
    @State private var editPrompt = ""
    @State private var editSteps = 12
    @State private var selectedOutput: OutputItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Image Studio",
                    subtitle: "On-device diffusion · Z-Image Turbo Q4 for creation & FLUX.2 Klein 4B for editing",
                    symbol: "photo.artframe",
                    colors: [Theme.vizBlue, Theme.vizCyan],
                    badge: mode == 0 ? "Create" : "Edit"
                ) {
                    Picker("", selection: $mode) {
                        Text("Create").tag(0)
                        Text("Edit").tag(1)
                    }.pickerStyle(.segmented).frame(width: 160)
                }

                VisualPipelineStrip(
                    title: "On-Device MFlux Diffusion Pipeline",
                    nodes: [
                        PipelineNodeItem(title: mode == 0 ? "Text Prompt" : "Source + Edit", subtitle: "\(width)×\(height) · \(steps) steps", symbol: "text.bubble.fill", color: Theme.vizBlue),
                        PipelineNodeItem(title: "Admission Gate", subtitle: "Unloads idle LLM", symbol: "memorychip", color: Theme.vizCyan),
                        PipelineNodeItem(title: mode == 0 ? "Z-Image Turbo" : "FLUX.2 Klein 4B", subtitle: "Offline MLX", symbol: "wand.and.stars", color: Theme.vizPurple),
                        PipelineNodeItem(title: "Studio Gallery", subtitle: "0600 Local PNG", symbol: "photo.stack.fill", color: Theme.success)
                    ]
                )

                if mode == 0 { createForm } else { editForm }

                SectionModelDownloadCard(category: .image) {
                    Task { await state.refresh(full: true) }
                }

                if runner.isRunning || runner.job != nil {
                    SectionCard(title: "Job") {
                        JobStatusLine(runner: runner) { runner.cancel() }
                        if let job = runner.job {
                            Text("\(job.capability ?? "") · \(job.state ?? "") · \(job.id)")
                                .font(.system(size: 11.5)).monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                if let url = runner.outputFileURL, OutputKind.isImage(url.lastPathComponent) {
                    SectionCard(title: "Result") {
                        AsyncImageFile(url: url, maxHeight: 340)
                        HStack {
                            Text(url.lastPathComponent).font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Button("Use as edit source") {
                                sourceImage = url.path
                                mode = 1
                            }.buttonStyle(QuietButtonStyle())
                            Menu("Export") {
                                ForEach(UniversalExporter.ImageFormat.allCases) { fmt in
                                    Button("Export as \(fmt.rawValue)…") {
                                        if let img = NSImage(contentsOf: url) {
                                            let res = UniversalExporter.exportImage(img, defaultName: url.deletingPathExtension().lastPathComponent, format: fmt)
                                            state.toast = res.message
                                        } else {
                                            let res = UniversalExporter.exportExistingFile(from: url)
                                            state.toast = res.message
                                        }
                                    }
                                }
                            }.buttonStyle(QuietButtonStyle())
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }
                if let error = runner.error { ErrorBanner(message: error) }

                SectionCard(title: "Gallery", subtitle: "Existing studio images") {
                    let images = state.outputs.filter { $0.group == "images" && OutputKind.isImage($0.name) }
                    if images.isEmpty {
                        Text("No images yet.").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        OutputGallery(items: images) { selectedOutput = $0 }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .sheet(item: $selectedOutput) { item in
            VStack(alignment: .leading, spacing: 10) {
                Text(item.name).font(.system(size: 13, weight: .semibold))
                AsyncImageFile(url: StudioFiles.outputs
                    .appendingPathComponent(item.group ?? "images")
                    .appendingPathComponent(item.name), maxHeight: 460)
                HStack {
                    Button("Use as edit source") {
                        sourceImage = StudioFiles.outputs
                            .appendingPathComponent(item.group ?? "images")
                            .appendingPathComponent(item.name).path
                        mode = 1
                        selectedOutput = nil
                    }.buttonStyle(GoldButtonStyle())
                    Menu("Export") {
                        let itemURL = StudioFiles.outputs.appendingPathComponent(item.group ?? "images").appendingPathComponent(item.name)
                        ForEach(UniversalExporter.ImageFormat.allCases) { fmt in
                            Button("Export as \(fmt.rawValue)…") {
                                if let img = NSImage(contentsOf: itemURL) {
                                    let res = UniversalExporter.exportImage(img, defaultName: itemURL.deletingPathExtension().lastPathComponent, format: fmt)
                                    state.toast = res.message
                                } else {
                                    let res = UniversalExporter.exportExistingFile(from: itemURL)
                                    state.toast = res.message
                                }
                            }
                        }
                    }.buttonStyle(QuietButtonStyle())
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            StudioFiles.outputs.appendingPathComponent(item.group ?? "images")
                                .appendingPathComponent(item.name)
                        ])
                    }.buttonStyle(QuietButtonStyle())
                    Spacer()
                    Button("Close") { selectedOutput = nil }
                }
            }
            .padding(16)
        }
    }

    private var createForm: some View {
        SectionCard(title: "Create", subtitle: "Queued through the scheduler") {
            Text("Prompt").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            TextEditor(text: $prompt)
                .font(.system(size: 13)).frame(height: 74)
                .scrollContentBackground(.hidden).padding(7)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
            HStack(spacing: 12) {
                Picker("Size", selection: $width) {
                    Text("512 × 512").tag(512)
                    Text("768 × 768").tag(768)
                    Text("1024 × 1024").tag(1024)
                    Text("1280 × 1280").tag(1280)
                }.frame(width: 200)
                .onChange(of: width) { _, newValue in height = newValue }
                Stepper("Steps \(steps)", value: $steps, in: 1...50)
                Stepper("Seed \(seed)", value: $seed, in: 0...999_999)
                Spacer()
                Button("Generate") {
                    let payload = ImagePayload(prompt: prompt, width: width, height: height,
                                               steps: steps, seed: seed)
                    Task { await runner.submit(capability: "image", model: "z-image-turbo", payload: payload) }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(prompt.trimmingCharacters(in: .whitespaces).isEmpty || runner.isRunning)
            }
            .font(.system(size: 12.5))
        }
    }

    private var editForm: some View {
        SectionCard(title: "Edit", subtitle: "Image-to-image with FLUX.2 Klein 4B") {
            HStack(spacing: 10) {
                if !sourceImage.isEmpty {
                    AsyncImageFile(url: URL(fileURLWithPath: sourceImage), maxHeight: 150)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(URL(fileURLWithPath: sourceImage).lastPathComponent)
                            .font(.system(size: 12))
                        Text(sourceImage).font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                } else {
                    Text("Choose a studio image from the gallery, or import one.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Choose image…") { chooseSource() }.buttonStyle(QuietButtonStyle())
            }
            Text("Instruction").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            TextEditor(text: $editPrompt)
                .font(.system(size: 13)).frame(height: 60)
                .scrollContentBackground(.hidden).padding(7)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
            HStack {
                Text("The source image must be inside the studio outputs folder.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                Stepper("Steps \(editSteps)", value: $editSteps, in: 4...30)
                Spacer()
                Button("Edit") {
                    let payload = ImageEditPayload(image: sourceImage, prompt: editPrompt, steps: editSteps, seed: 42)
                    Task { await runner.submit(capability: "image_edit", model: "flux2-klein-4b", payload: payload) }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(sourceImage.isEmpty || editPrompt.isEmpty || runner.isRunning)
            }
        }
    }

    private func chooseSource() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if StudioFiles.isInsideOutputs(url.path) {
            sourceImage = url.path
        } else if let copied = try? StudioFiles.copyIntoOutputs(url, group: "images") {
            sourceImage = copied.path
            Task { await state.refresh(full: true) }
        }
    }
}

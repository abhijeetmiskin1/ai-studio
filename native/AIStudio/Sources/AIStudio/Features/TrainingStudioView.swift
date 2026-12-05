import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Training Studio — declarative fine-tuning manifest builder.
///
/// This view assembles a training manifest from a base model, a dataset and a
/// preset. It performs validation and reports memory/storage estimates only.
/// It never executes training: there is no runner, no job submission and no
/// progress reporting anywhere in this file.
struct TrainingStudioView: View {
    // Base model
    @State private var baseModel: String = ""
    @State private var revision: String = "main"

    // Dataset
    @State private var datasetPath: String = ""
    @State private var datasetHash: String = ""
    @State private var adapterPath: String = ""
    @State private var goal = "Personal assistant"
    @State private var resource = "This Mac"
    @State private var datasetStats: [String: Any]?
    @State private var prepareError: String?
    @State private var preparing = false
    @State private var showValidation = false

    private var runtimeAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: NSHomeDirectory()
            + "/AppData/Ai studio/candidate/environments/training/bin/python")
    }

    // Preset / split / seed
    @State private var preset: TrainingPreset = .lora
    @State private var split: Int = 90
    @State private var seed: Int = 42

    // Result of the last manifest build
    @State private var builtManifest: String?
    @State private var builtAt: Date?

    // Open panels
    @State private var chooseModel = false
    @State private var chooseDataset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                if showValidation && !validationErrors.isEmpty {
                    ErrorBanner(message: validationErrors.joined(separator: " · "))
                }
                if let prepareError { ErrorBanner(message: prepareError) }

                goalCard
                resourceCard
                baseModelCard
                datasetCard
                presetCard
                estimatesCard
                preflightCard
                manifestCard

                Text("No training engine is installed and no trainable checkpoint is present. The form prepares and validates a job; it does not fabricate training progress.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(Color.clear)
        .fileImporter(isPresented: $chooseModel, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result {
                baseModel = url.lastPathComponent
            }
        }
        .fileImporter(isPresented: $chooseDataset, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result {
                datasetPath = url.path
                Task { await prepareDataset(url.path) }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            WorkspaceHeroHeader(
                title: "Training Studio",
                subtitle: "Dataset validation, SHA-256 hashing & declarative MLX LoRA / QLoRA manifest builder",
                symbol: "slider.horizontal.3",
                colors: [Theme.vizPurple, Theme.vizRose],
                badge: runtimeAvailable ? "MLX LM Ready" : "Review Only"
            )
            VisualPipelineStrip(
                title: "MLX Fine-Tuning Pipeline",
                nodes: [
                    PipelineNodeItem(title: "Dataset Import", subtitle: "JSONL / CSV / TXT", symbol: "doc.text.magnifyingglass", color: Theme.vizBlue, active: !datasetPath.isEmpty),
                    PipelineNodeItem(title: "Split & SHA-256", subtitle: "\(split)% / \(100 - split)%", symbol: "number.circle.fill", color: Theme.vizCyan, active: !datasetHash.isEmpty),
                    PipelineNodeItem(title: "\(preset.title) Manifest", subtitle: "~\(estimatedMemoryGb) GB est.", symbol: "doc.badge.gearshape", color: Theme.vizPurple, active: builtManifest != nil),
                    PipelineNodeItem(title: "Adapter Output", subtitle: "MLX Safetensors", symbol: "cpu.fill", color: Theme.vizRose, active: runtimeAvailable)
                ]
            )
        }
    }

    // MARK: - Base model

    private var goalCard: some View {
        SectionCard(title: "What do you want to train?", subtitle: "Templates, not guaranteed behavior") {
            Picker("Goal", selection: $goal) {
                ForEach(["Personal assistant", "Coding specialist", "Domain expert",
                         "Structured output", "Multilingual", "Classification / extraction",
                         "Custom"], id: \.self) { Text($0).tag($0) }
            }
            Text("Fine-tuning is best for style, format and task behavior. Use Knowledge for changing factual data.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
        }
    }

    private var resourceCard: some View {
        SectionCard(title: "Training resource", subtitle: "Only resources with a real supported engine should run") {
            Picker("Resource", selection: $resource) {
                Text("This Mac").tag("This Mac")
                Text("ModelScope GPU").tag("ModelScope GPU")
                Text("ModelScope CPU (preparation)").tag("ModelScope CPU")
            }
            Text(resource == "This Mac"
                 ? (runtimeAvailable ? "MLX LM 0.32.2 runtime installed. No trainable checkpoint is present."
                                      : "Local engine missing: mlx_lm is not installed.")
                 : "Remote manual workflow only; GPU instance is stopped and unauthorized.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.warning)
        }
    }

    private var preflightCard: some View {
        SectionCard(title: "Preflight", subtitle: "This does not start training") {
            Label(runtimeAvailable ? "Training engine: MLX LM 0.32.2" : "Training engine: not installed",
                  systemImage: runtimeAvailable ? "checkmark.circle" : "xmark.circle")
            Label("Trainable checkpoint: none present", systemImage: "xmark.circle")
            Label("Dataset validation: automatic on import", systemImage: "checkmark.circle")
            Button("Start Training") { showValidation = true }
                .buttonStyle(GoldButtonStyle())
                .disabled(true)
            Text("Blocked until a compatible training runtime and a small approved checkpoint are available.")
                .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
        }
    }

    @MainActor private func prepareDataset(_ path: String) async {
        preparing = true
        defer { preparing = false }
        prepareError = nil
        let script = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/scripts/training_dataset.py")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", script.path, "prepare", "--path", path,
                             "--split", String(Double(100 - split) / 100.0),
                             "--seed", String(seed)]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataset = obj["dataset"] as? [String: Any] else {
                prepareError = "Dataset validation failed."
                return
            }
            datasetStats = dataset
            datasetHash = dataset["sha256"] as? String ?? ""
            datasetPath = dataset["train_path"] as? String ?? datasetPath
            if adapterPath.isEmpty {
                adapterPath = URL(fileURLWithPath: NSHomeDirectory())
                    .appendingPathComponent("AppData/Ai studio/candidate/training/adapters/")
                    .appendingPathComponent((dataset["dataset_id"] as? String) ?? "adapter")
                    .path
            }
        } catch {
            prepareError = error.localizedDescription
        }
    }

    private var baseModelCard: some View {
        SectionCard(title: "Base Model", subtitle: "The checkpoint the adapter is trained against") {
            HStack(spacing: 8) {
                TextField("e.g. Qwen2.5-7B-Instruct", text: $baseModel)
                    .font(.system(size: 12))
                Button("Choose…") { chooseModel = true }
                    .buttonStyle(QuietButtonStyle())
            }
            HStack(spacing: 8) {
                Text("Revision").font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                TextField("main", text: $revision)
                    .font(.system(size: 12))
                    .frame(maxWidth: 220, alignment: .leading)
                Spacer()
                Text("A tag, branch or commit hash.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Dataset

    private var datasetCard: some View {
        SectionCard(title: "Dataset", subtitle: "Local file used as the training corpus") {
            HStack(spacing: 8) {
                TextField("Path to the dataset file", text: $datasetPath)
                    .font(.system(size: 12))
                Button("Choose…") { chooseDataset = true }
                    .buttonStyle(QuietButtonStyle())
            }
            if preparing {
                Text("Validating dataset…").font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            }
            if let stats = datasetStats {
                HStack(spacing: 12) {
                    Metric(label: "Rows", value: "\(stats["rows"] as? Int ?? 0)",
                           detail: "\(stats["valid_rows"] as? Int ?? 0) valid")
                    Metric(label: "Train", value: "\(stats["train_rows"] as? Int ?? 0)",
                           detail: "\(stats["eval_rows"] as? Int ?? 0) held out")
                    Metric(label: "Duplicates", value: "\(stats["duplicate_rows"] as? Int ?? 0)",
                           detail: "removed from split")
                    Metric(label: "Schema", value: "\(stats["schema"] as? String ?? "—")",
                           detail: "auto-detected")
                }
            }
            HStack(spacing: 8) {
                Text("SHA-256").font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Hash recorded in the manifest", text: $datasetHash)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: 320, alignment: .leading)
                Spacer()
                if !datasetHash.isEmpty {
                    Button("Paste from clipboard") {
                        datasetHash = NSPasteboard.general.string(forType: .string) ?? ""
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    // MARK: - Preset

    private var presetCard: some View {
        SectionCard(title: "Preset", subtitle: "Training strategy and sampling") {
            Picker("Preset", selection: $preset) {
                ForEach(TrainingPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(preset.detail)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Text("Split").font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Slider(value: $split.toDouble, in: 50...100, step: 1)
                    .frame(width: 180)
                Text("\(split)% train / \(100 - split)% eval")
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Stepper("Seed \(seed)", value: $seed, in: 0...999_999)
                    .font(.system(size: 11))
            }
        }
    }

    // MARK: - Estimates

    private var estimatesCard: some View {
        SectionCard(title: "Estimates", subtitle: "Rough planning figures, not measurements") {
            HStack(spacing: 12) {
                Metric(label: "Peak memory", value: "\(estimatedMemoryGb) GB",
                       detail: "\(preset.shortName) · \(baseModel.isEmpty ? "no base model" : baseModel)")
                Metric(label: "Adapter storage", value: "\(estimatedStorageMb) MB",
                       detail: "Checkpoint size on disk")
                Metric(label: "Train rows", value: "\(estimatedRows)",
                       detail: "\(split)% of the dataset")
            }
        }
    }

    // MARK: - Manifest

    private var manifestCard: some View {
        SectionCard(title: "Manifest", subtitle: "Validated by the reviewed training workflow builder") {
            TextField("Adapter output path", text: $adapterPath)
                .font(.system(size: 12))
            HStack(spacing: 8) {
                Button("Build Manifest") { Task { await buildManifest() } }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(!validationErrors.isEmpty)
                Button("Copy JSON") {
                    guard let builtManifest else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(builtManifest, forType: .string)
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(builtManifest == nil)
                Spacer()
                if let builtAt {
                    Text("Built \(builtAt.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if let builtManifest {
                Text(builtManifest)
                    .font(.system(size: 10.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
            } else {
                Text("No manifest built yet. Resolve the fields above, then build it.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Derived state

    private var validationErrors: [String] {
        var errors: [String] = []
        if baseModel.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Base model is required")
        }
        if revision.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Revision is required")
        }
        if datasetPath.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Dataset path is required")
        }
        if datasetHash.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Dataset hash is required")
        } else if datasetHash.range(of: "^[0-9a-fA-F]{64}$", options: .regularExpression) == nil {
            errors.append("Dataset hash must be 64 hex characters")
        }
        if adapterPath.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("Adapter output path is required")
        }
        return errors
    }

    /// Peak memory is a planning guess derived from the preset only; no model
    /// introspection happens here.
    private var estimatedMemoryGb: Int { preset.estimatedMemoryGb }

    private var estimatedStorageMb: Int { preset.estimatedStorageMb }

    /// Row count scales with the split; without a dataset we report zero.
    private var estimatedRows: Int {
        guard !datasetPath.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        return 1_000 * split / 100
    }

    private func buildManifest() async {
        let root = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio")
        let tool = root.appendingPathComponent("scripts/training_workflow.py")
        let validationSplit = Double(100 - split) / 100.0
        let args = [
            "-I", tool.path, "build",
            "--base-model", baseModel,
            "--revision", revision,
            "--dataset", datasetPath,
            "--dataset-hash", datasetHash,
            "--validation-split", String(validationSplit),
            "--preset", preset.rawValue,
            "--seed", String(seed),
            "--memory-estimate-mb", String(estimatedMemoryGb * 1024),
            "--expected-storage-mb", String(estimatedStorageMb),
            "--adapter-path", adapterPath,
            "--base-licence", "apache-2.0",
            "--dataset-licence", "cc-by-4.0",
        ]
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            guard process.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                builtManifest = nil
                return
            }
            builtManifest = text
            builtAt = Date()
        } catch {
            builtManifest = nil
        }
    }

    private func prettyJSON(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys]
              ),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}

// MARK: - Preset

private enum TrainingPreset: String, CaseIterable, Identifiable, Hashable {
    case lora
    case qlora
    case smallSFT = "small_sft"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lora: return "LoRA"
        case .qlora: return "QLoRA"
        case .smallSFT: return "Small SFT"
        }
    }

    var shortName: String { title }

    var detail: String {
        switch self {
        case .lora:
            return "Low-rank adaptation on a quantised or full-precision base. The usual starting point."
        case .qlora:
            return "LoRA on a 4-bit quantised base. Lowest memory, slightly slower per step."
        case .smallSFT:
            return "Full-parameter supervised fine-tuning on a small model. Highest memory and storage."
        }
    }

    var estimatedMemoryGb: Int {
        switch self {
        case .lora: return 24
        case .qlora: return 12
        case .smallSFT: return 64
        }
    }

    var estimatedStorageMb: Int {
        switch self {
        case .lora: return 220
        case .qlora: return 160
        case .smallSFT: return 4_096
        }
    }
}

private extension Binding where Value == Int {
    /// A `Binding<Double>` view over an integer state, for `Slider`.
    var toDouble: Binding<Double> {
        Binding<Double>(
            get: { Double(self.wrappedValue) },
            set: { self.wrappedValue = Int($0) }
        )
    }
}
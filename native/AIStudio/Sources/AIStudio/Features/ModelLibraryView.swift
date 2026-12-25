import AppKit
import SwiftUI

struct ModelLibraryView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var registry = RegistryStore.shared
    @StateObject private var prefs = PreferencesStore.shared

    enum Filter: String, CaseIterable, Identifiable {
        case all, llm, vision, embeddings, image, speech, transcription, music, loaded, unloaded, heavy, verified, favorites
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "All"
            case .llm: return "LLMs"
            case .vision: return "Vision"
            case .embeddings: return "Embeddings"
            case .image: return "Image"
            case .speech: return "Speech"
            case .transcription: return "Transcription"
            case .music: return "Music"
            case .loaded: return "Loaded"
            case .unloaded: return "Unloaded"
            case .heavy: return "Heavy (>10 GB)"
            case .verified: return "Verified"
            case .favorites: return "Favorites"
            }
        }
    }
    enum SortKey: String, CaseIterable, Identifiable {
        case name, size, runtime, state
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    @State private var filter: Filter = .all
    @State private var sort: SortKey = .name
    @State private var search = ""
    @State private var selection: StudioModel.ID?
    @State private var showLoad = false
    @State private var loadContext = 8192

    private var registryOnly: [StudioModel] {
        let runtimeIDs = Set(state.models.map(\.id))
        return registry.models
            .filter { !runtimeIDs.contains($0.id) }
            .filter { model in
                let tasks = model.tasks ?? []
                return !tasks.contains("text_to_video") && !tasks.contains("image_to_3d")
            }
            .map {
                StudioModel(id: $0.id, state: "not-loaded", type: nil, arch: nil,
                            quantization: $0.quant, maxContext: nil, publisher: $0.publisher)
            }
    }
    private var allModels: [StudioModel] { state.models + registryOnly }

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeroHeader(
                title: "Model Library",
                subtitle: "Installed local GGUF, MLX & creative weights with registry metadata and load controls",
                symbol: "books.vertical.fill",
                colors: [Theme.vizBlue, Theme.accent],
                badge: "\(allModels.count) models"
            )
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)
            toolbar
            Divider()
            HStack(spacing: 0) {
                list
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                Divider()
                detail
                    .frame(minWidth: 280, idealWidth: 340, maxWidth: 420, maxHeight: .infinity)
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.clear)
        .onAppear { registry.loadIfNeeded() }
        .sheet(isPresented: $showLoad) {
            if let selected = selectedModel { LoadModelSheet(model: selected, context: $loadContext) }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Search models…", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(minWidth: 160, maxWidth: 240)
            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.6))

            Picker("Filter", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 140)
            Picker("Sort", selection: $sort) {
                ForEach(SortKey.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 100)
            Spacer()
            Text("\(filtered.count) of \(allModels.count)")
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).monospacedDigit()
            Button { Task { await state.refresh(full: true) } } label: {
                Image(systemName: "arrow.clockwise")
            }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var list: some View {
        VStack(spacing: 0) {
            headerRow
            Divider()
            if filtered.isEmpty {
                EmptyState(symbol: "cube.box", title: "No models match",
                           message: "Adjust the filter or search text. All \(allModels.count) installed models remain available.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { model in
                            let isSelected = (selection == model.id)
                            Button {
                                selection = model.id
                            } label: {
                                row(model)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(isSelected ? Theme.goldSoft : Color.clear)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text("MODEL").frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            Text("RUNTIME").frame(width: 82, alignment: .leading)
            Text("QUANT").frame(width: 68, alignment: .leading)
            Text("SIZE").frame(width: 58, alignment: .trailing)
            Text("STATE").frame(width: 58, alignment: .trailing)
        }
        .font(.system(size: 9.5, weight: .semibold)).tracking(0.5)
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 14).padding(.vertical, 7)
    }

    private func row(_ model: StudioModel) -> some View {
        let reg = registry.model(id: model.id)
        let leaseCount = state.leases.filter { $0.model == model.id }.count
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if prefs.prefs.favorites.contains(model.id) {
                        Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.gold)
                    }
                    Text(model.id).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                }
                Text(model.publisher ?? reg?.publisher ?? "Unknown publisher")
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            Text(shortRuntime(model)).font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary).lineLimit(1).frame(width: 82, alignment: .leading)
            Text(model.quantization ?? reg?.quant ?? "—").font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary).lineLimit(1).frame(width: 68, alignment: .leading)
            Text(sizeText(reg)).font(.system(size: 10.5)).monospacedDigit()
                .foregroundStyle(Theme.textSecondary).lineLimit(1).frame(width: 58, alignment: .trailing)
            HStack(spacing: 4) {
                if leaseCount > 0 { Text("\(leaseCount)L").font(.system(size: 9)).foregroundStyle(Theme.gold) }
                let isOpt = state.isModelOptimized(model.id)
                Text(isOpt ? "Optimized" : (model.isLoaded ? "Loaded" : "Idle"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isOpt ? Theme.vizAmber : (model.isLoaded ? Theme.success : Theme.textSecondary))
            }
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder private var detail: some View {
        if let model = selectedModel {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.id).font(.system(size: 16, weight: .semibold))
                        Text(registry.model(id: model.id)?.source ?? "source unknown")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    }
                    HStack(spacing: 6) {
                        if state.isModelOptimized(model.id) {
                            StatusPill(text: "OPTIMIZED", color: Theme.vizAmber)
                        } else {
                            StatusPill(text: model.isLoaded ? "LOADED" : "IDLE",
                                       color: model.isLoaded ? Theme.success : Theme.textSecondary)
                        }
                        if let verified = registry.model(id: model.id)?.verified, verified {
                            StatusPill(text: "VERIFIED", color: Theme.success)
                        }
                        if let lease = state.leases.first(where: { $0.model == model.id }) {
                            StatusPill(text: "LEASED · \(lease.jobId ?? "")", color: Theme.gold)
                        }
                    }
                    SectionCard(title: "Specification") {
                        field("Architecture", model.arch ?? "Unknown")
                        field("Quantization", model.quantization ?? registry.model(id: model.id)?.quant ?? "Unknown")
                        field("Parameters", model.type ?? "Unknown")
                        field("Size on disk", sizeText(registry.model(id: model.id)))
                        field("Runtime", registry.model(id: model.id)?.runtime ?? shortRuntime(model))
                        field("Context", model.maxContext.map(String.init) ?? "Unknown")
                        field("License", registry.model(id: model.id)?.license ?? "Unverified")
                        field("Revision", registry.model(id: model.id)?.revision ?? "Unverified")
                        field("Integrity", registry.model(id: model.id)?.integrity ?? "Unverified")
                    }
                    SectionCard(title: "Measured") {
                        if let usage = state.usage.first(where: { $0.model == model.id }) {
                            field("Peak memory", usage.peakMemoryMb.map { "\($0) MB" } ?? "Unknown")
                            field("Last used", usage.lastUsedAt ?? "Unknown")
                            field("Load count", usage.loadCount.map(String.init) ?? "Unknown")
                        } else {
                            Text("No local measurement yet for this model.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        if let bench = benchmarkScore(for: model.id) {
                            field("Local benchmark", String(format: "%.1f / 100", bench))
                        }
                        if let cap = registry.model(id: model.id)?.capabilitiesVerified, !cap.isEmpty {
                            field("Verified capabilities", cap.joined(separator: ", "))
                        }
                        if let limits = registry.model(id: model.id)?.knownLimitations, !limits.isEmpty {
                            field("Known limitations", limits.joined(separator: "; "))
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            if state.isModelOptimized(model.id) {
                                Button("Chat") { state.openInChat(model.id) }
                                    .buttonStyle(GoldButtonStyle())
                                Button("Unload Optimized") { Task { await state.unloadOptimizedModel(model.id) } }
                                    .buttonStyle(QuietButtonStyle())
                                    .disabled(state.busyLabels.contains("magnitude:unload") || state.busyLabels.contains("magnitude:unload:\(model.id)"))
                            } else {
                                Button(state.optimizationEnabled ? "Load Optimized…" : "Load…") { showLoad = true }
                                    .buttonStyle(GoldButtonStyle())
                                    .disabled(model.isLoaded && !state.optimizationEnabled)
                                Button("Unload") { Task { await state.unloadAll() } }
                                    .buttonStyle(QuietButtonStyle())
                            }
                            Menu {
                                Button("Copy identifier") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(model.id, forType: .string)
                                }
                                Button(prefs.prefs.favorites.contains(model.id) ? "Remove favorite" : "Add favorite") {
                                    prefs.toggleFavorite(model.id)
                                }
                                if let source = registry.model(id: model.id)?.source,
                                   let url = URL(string: "https://huggingface.co/\(source)") {
                                    Button("Open upstream source") { NSWorkspace.shared.open(url) }
                                }
                                Button("Open model folder") {
                                    NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory())
                                        .appendingPathComponent(".lmstudio/models"))
                                }
                            } label: { Text("More") }
                            .menuStyle(.borderlessButton).frame(width: 60)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(state.optimizationEnabled ? Theme.vizAmber : Theme.textSecondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Optimized Mode")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Tiered VRAM / RAM / NVMe sparse-MoE execution")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { state.optimizationEnabled },
                                set: { enabled in Task { await state.setOptimizationEnabled(enabled) } }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(state.optimizationEnabled ? Theme.vizAmber.opacity(0.55) : Theme.separator, lineWidth: 0.7))
                    }
                    if model.isLoaded {
                        Text("To stop a running generation, use Jobs. Unloading releases the model.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    } else if !ModelFacts.isResidentRuntime(model, registry: registry) {
                        Text("On-demand engine: it runs for each request and is not kept resident, so memory returns to 0 after Load completes successfully.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
        } else {
            EmptyState(symbol: "sidebar.right", title: "Select a model",
                       message: "Inspect runtime state, license, measured memory, and load controls.")
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                .frame(width: 118, alignment: .leading)
            Text(value).font(.system(size: 11)).foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Derived

    private var selectedModel: StudioModel? { allModels.first { $0.id == selection } }

    private var filtered: [StudioModel] {
        var items = allModels
        if !search.isEmpty {
            items = items.filter {
                $0.id.localizedCaseInsensitiveContains(search) ||
                ($0.publisher ?? "").localizedCaseInsensitiveContains(search) ||
                ($0.arch ?? "").localizedCaseInsensitiveContains(search)
            }
        }
        items = items.filter { model in
            switch filter {
            case .all: return true
            case .llm: return kind(model) == .llm
            case .vision: return kind(model) == .vision
            case .embeddings: return kind(model) == .embedding
            case .image: return kind(model) == .image
            case .speech: return kind(model) == .speech
            case .transcription: return kind(model) == .transcription
            case .music: return kind(model) == .music
            case .loaded: return model.isLoaded || state.isModelOptimized(model.id)
            case .unloaded: return !model.isLoaded && !state.isModelOptimized(model.id)
            case .heavy: return (registry.model(id: model.id)?.sizeGB ?? 0) > 10
            case .verified: return registry.model(id: model.id)?.verified == true
            case .favorites: return prefs.prefs.favorites.contains(model.id)
            }
        }
        switch sort {
        case .name: items.sort { $0.id < $1.id }
        case .size: items.sort { (registry.model(id: $0.id)?.sizeGB ?? 0) > (registry.model(id: $1.id)?.sizeGB ?? 0) }
        case .runtime: items.sort { shortRuntime($0) < shortRuntime($1) }
        case .state:
            items.sort {
                let rank0 = state.isModelOptimized($0.id) ? 0 : ($0.isLoaded ? 1 : 2)
                let rank1 = state.isModelOptimized($1.id) ? 0 : ($1.isLoaded ? 1 : 2)
                return (rank0, $0.id) < (rank1, $1.id)
            }
        }
        return items
    }

    private enum Kind { case llm, vision, embedding, image, speech, transcription, music }
    private func kind(_ model: StudioModel) -> Kind {
        let id = model.id.lowercased()
        if id.contains("embed") || model.type == "embedding" { return .embedding }
        if id.contains("z-image") || id.contains("flux") { return .image }
        if id.contains("tts") || id.contains("kokoro") { return .speech }
        if id.contains("whisper") { return .transcription }
        if id.contains("ace-step") { return .music }
        if (registry.model(id: model.id)?.tasks ?? []).contains("vision") || model.type == "vlm" { return .vision }
        return .llm
    }

    private func shortRuntime(_ model: StudioModel) -> String {
        if let regRuntime = registry.model(id: model.id)?.runtime, !regRuntime.isEmpty {
            if regRuntime.lowercased().contains("mlx") { return "MLX" }
            if regRuntime.lowercased().contains("llama") { return "llama.cpp" }
            return regRuntime
        }
        let low = model.id.lowercased()
        if low.contains("mlx") || low.contains("27b") { return "MLX" }
        return "llama.cpp"
    }

    private func sizeText(_ reg: RegistryModel?) -> String {
        guard let gb = reg?.sizeGB else { return "Unknown" }
        return String(format: "%.1f GB", gb)
    }

    private func benchmarkScore(for id: String) -> Double? {
        state.benchmarks.first { $0.name.contains(id) }?.data?.weightedScore
    }
}

struct LoadModelSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let model: StudioModel
    @Binding var context: Int
    @State private var optimized: Bool = false
    @State private var submitting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Load \(model.id)").font(.system(size: 15, weight: .semibold))
            Text(optimized
                 ? "Launches and operates this model using AI Studio's tiered VRAM / Unified RAM / NVMe optimization engine."
                 : "The request is queued through the studio scheduler. Admission is decided by the backend.")
                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            SectionCard {
                HStack(spacing: 10) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(optimized ? Theme.vizAmber : Theme.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Optimized")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Tiered VRAM → RAM → NVMe sparse-MoE execution")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: $optimized)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                Divider()

                if !optimized {
                    Picker("Context length", selection: $context) {
                        Text("2048").tag(2048)
                        Text("4096").tag(4096)
                        Text("8192").tag(8192)
                        Text("16384").tag(16384)
                        Text("32768 (32K)").tag(32768)
                        Text("65536 (64K)").tag(65536)
                        Text("131072 (128K)").tag(131072)
                    }
                    HStack {
                        Text("Admission headroom").font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("\(state.status?.memory?.admissionMb ?? 0) MB")
                            .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                    HStack {
                        Text("Mode").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text((state.status?.mode ?? "balanced").capitalized).font(.system(size: 11))
                    }
                } else {
                    HStack {
                        Text("Optimization Engine").font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(state.magnitudeOn ? "Online" : "Auto-Start on Load")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(state.magnitudeOn ? Theme.success : Theme.vizAmber)
                    }
                    HStack {
                        Text("Memory Tiering").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("GPU VRAM → Unified RAM → NVMe SSD")
                            .font(.system(size: 11))
                    }
                    HStack {
                        Text("Chat & API Routing").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text("Automatic in AI Studio")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.success)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(submitting ? "Loading…" : (optimized ? "Load Optimized" : "Load")) {
                    submitting = true
                    Task {
                        if optimized {
                            await state.launchOptimizedModel(model.id)
                        } else {
                            await state.loadModel(model.id, context: context)
                        }
                        dismiss()
                    }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(submitting)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear {
            optimized = state.optimizationEnabled
            if model.id.lowercased().contains("muse-glimmer") {
                context = 131072
            }
        }
    }
}

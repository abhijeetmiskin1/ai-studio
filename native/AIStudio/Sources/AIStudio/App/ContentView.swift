import AppKit
import SwiftUI

// MARK: - Navigation

/// The navigation is organised in exactly three groups. Help deliberately
/// lives at the bottom of the sidebar so it is always reachable without
/// widening the Management group.
private enum SidebarGroup: String, CaseIterable, Identifiable {
    case controlCenter, aiWorkspace, management

    var id: String { rawValue }

    var title: String {
        switch self {
        case .controlCenter: return "Control Center"
        case .aiWorkspace: return "AI Workspace"
        case .management: return "Management"
        }
    }

    var workspaces: [Workspace] {
        switch self {
        case .controlCenter:
            return [.overview, .liveModels, .optimizationLab, .optimizationEngine, .compute, .training, .datasets, .jobs, .apiServer]
        case .aiWorkspace:
            return [.chat, .developer, .images, .video, .threeD, .voice, .transcription, .music, .library, .knowledge]
        case .management:
            return [.models, .downloads, .runtimes, .settings]
        }
    }
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var theme = ThemeState.shared
    @State private var showPalette = false
    @State private var showProcesses = false
    @State private var refreshSpinCount = 0
    @FocusState private var focusedWorkspace: Workspace?
    @Namespace private var sidebarSelectionNS

    @AppStorage("ai.studio.sidebar.control") private var showControl = true
    @AppStorage("ai.studio.sidebar.workspace") private var showWorkspace = true
    @AppStorage("ai.studio.sidebar.management") private var showManagement = true

    var body: some View {
        NavigationSplitView {
            sidebar
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .navigationSplitViewColumnWidth(min: 192, ideal: 218, max: 280)
        } detail: {
            VStack(spacing: 0) {
                ZStack {
                    PremiumBackground()
                    WorkspaceFadeContainer(workspace: state.workspace, reduceMotion: reduceMotion) {
                        detail
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
                StatusBar()
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .toolbar { toolbar }
        .tint(Theme.accent)
        .preferredColorScheme(theme.colorScheme)
        .sheet(isPresented: $showPalette) { CommandPalette(isPresented: $showPalette) }
        .sheet(isPresented: $state.showOnboarding) { OnboardingWizardView().environmentObject(state) }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                toast
                if let op = state.activeModelOperation {
                    ModelOperationHUD(operation: op)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, 38)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: state.toast)
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84), value: state.activeModelOperation)
        .environmentObject(theme)
        .id(theme.rebuildKey)
        .onReceive(NotificationCenter.default.publisher(for: .aiStudioToggleCommandPalette)) { _ in
            showPalette.toggle()
        }
        .task { await MCPToolBridge.shared.sync() }
    }

    private var orderedWorkspaces: [Workspace] {
        var items: [Workspace] = []
        if showControl { items.append(contentsOf: SidebarGroup.controlCenter.workspaces) }
        if showWorkspace { items.append(contentsOf: SidebarGroup.aiWorkspace.workspaces) }
        if showManagement { items.append(contentsOf: SidebarGroup.management.workspaces) }
        items.append(.help)
        return items
    }

    private func stepWorkspace(by delta: Int) {
        let list = orderedWorkspaces
        guard !list.isEmpty else { return }
        if let idx = list.firstIndex(of: state.workspace) {
            let next = max(0, min(list.count - 1, idx + delta))
            state.workspace = list[next]
            focusedWorkspace = list[next]
        } else {
            state.workspace = list[0]
            focusedWorkspace = list[0]
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            sidebarHeader

            ScrollViewReader { _ in
                ScrollView(.vertical) {
                    VStack(spacing: 1) {
                        group(.controlCenter, isOpen: $showControl)
                        group(.aiWorkspace, isOpen: $showWorkspace)
                        group(.management, isOpen: $showManagement)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84), value: state.workspace)
                }
                .scrollIndicators(.automatic)
            }
            .focusable(false)
            .onKeyPress(.downArrow) {
                stepWorkspace(by: 1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                stepWorkspace(by: -1)
                return .handled
            }

            sidebarFooter
        }
        .background(.ultraThinMaterial)
        .background(Theme.sidebar.opacity(0.68))
    }

    private var sidebarHeader: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.brandGradient)
                    .frame(width: 18, height: 18)
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("AI Studio")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("Local inference")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 4)
            Circle()
                .fill(connectionColor)
                .frame(width: 7, height: 7)
                .help(connectionHelp)
                .accessibilityLabel("Backend status")
                .accessibilityValue(connectionText)
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func group(_ group: SidebarGroup, isOpen: Binding<Bool>) -> some View {
        VStack(spacing: 1) {
            groupHeader(group, isOpen: isOpen)
            if isOpen.wrappedValue {
                ForEach(group.workspaces) { workspace in
                    row(workspace)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func groupHeader(_ group: SidebarGroup, isOpen: Binding<Bool>) -> some View {
        Button {
            toggle(isOpen)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                Text(group.title.uppercased())
                    .font(.system(size: 11.5, weight: .semibold))
                    .tracking(0.5)
                Spacer(minLength: 4)
                if !isOpen.wrappedValue {
                    Text("\(group.workspaces.count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen.wrappedValue ? "Collapse \(group.title)" : "Expand \(group.title)")
        .accessibilityLabel("\(group.title) group")
        .accessibilityValue(isOpen.wrappedValue ? "Expanded, \(group.workspaces.count) items" : "Collapsed, \(group.workspaces.count) items")
    }

    private func toggle(_ isOpen: Binding<Bool>) {
        if reduceMotion {
            isOpen.wrappedValue.toggle()
        } else {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) { isOpen.wrappedValue.toggle() }
        }
    }

    private func badge(for workspace: Workspace) -> Int? {
        switch workspace {
        case .liveModels:
            let total = state.loadedModels.count
            return total == 0 ? nil : total
        case .optimizationEngine:
            return state.loadedModels.isEmpty ? nil : state.loadedModels.count
        case .jobs: return state.activeJobs.isEmpty ? nil : state.activeJobs.count
        default: return nil
        }
    }

    private func row(_ workspace: Workspace) -> some View {
        let selected = state.workspace == workspace
        return SidebarRow(workspace: workspace, isSelected: selected, badgeCount: badge(for: workspace), selectionNamespace: sidebarSelectionNS) {
            guard state.workspace != workspace else { return }
            state.workspace = workspace
            focusedWorkspace = workspace
        }
        .id(workspace)
        .focused($focusedWorkspace, equals: workspace)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(focusedWorkspace == workspace ? Theme.focusRing : Color.clear,
                              lineWidth: 1.5)
                .allowsHitTesting(false)
        )
        .accessibilityLabel(workspace.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            VStack(alignment: .leading, spacing: 7) {
                memorySummary
                HStack(spacing: 6) {
                    Button {
                        state.workspace = .help
                        focusedWorkspace = .help
                    } label: {
                        Label("Help", systemImage: "questionmark.circle")
                            .font(.system(size: 12.5, weight: state.workspace == .help ? .semibold : .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(state.workspace == .help ? Theme.sidebarSelection : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(state.workspace == .help ? Theme.accent : Theme.textSecondary)
                    .keyboardShortcut("?", modifiers: .command)
                    .help("Help, shortcuts and known limitations (⌘?)")
                    .accessibilityLabel("Help")

                    Spacer(minLength: 4)

                    SidebarProcessesButton()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var memorySummary: some View {
        if let memory = state.status?.memory {
            let headroom = memory.freePct
            HStack(spacing: 5) {
                Image(systemName: "memorychip").font(.system(size: 11))
                Text(headroom.map { "Headroom \($0)%" } ?? "Headroom unknown")
                Spacer(minLength: 4)
                Text("\(state.loadedModels.count) loaded")
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(headroom != nil ? pressureColor(memory.pressure) : Theme.textSecondary)
            .help("Backend admission headroom \(headroom.map { "\($0)%" } ?? "unknown"), pressure \(memory.pressure ?? "unknown"). This is not exact free RAM.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Memory headroom")
            .accessibilityValue("\(headroom.map { "\($0) percent" } ?? "unknown"), pressure \(memory.pressure ?? "unknown"), \(state.loadedModels.count) models loaded")
        } else {
            HStack(spacing: 5) {
                Image(systemName: "memorychip").font(.system(size: 11))
                Text("Memory headroom unavailable")
                Spacer(minLength: 0)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch state.workspace {
        case .overview: OverviewView()
        case .liveModels: LiveModelsView()
        case .intelligence: ModelIntelligenceView()
        case .optimizationLab: OptimizationLabView()
        case .usage: UsageView()
        case .observability: ObservabilityLabView()
        case .evalLab: EvaluationLabView()
        case .compute: ComputeFabricView()
        case .training: TrainingStudioView()
        case .experiments: ExperimentsLabView()
        case .datasets: DatasetLabView()
        case .workflows: WorkflowStudioView()
        case .chat: ChatView()
        case .developer: DeveloperView()
        case .optimizationEngine: OptimizationEngineView()
        case .images: ImageStudioView()
        case .video: VideoStudioView()
        case .threeD: ThreeDStudioView()
        case .library: LibraryView()
        case .voice: VoiceStudioView()
        case .transcription: TranscriptionView()
        case .music: MusicStudioView()
        case .audio: AudioEditorView()
        case .knowledge: KnowledgeView()
        case .calculator: CalculatorView()
        case .models: ModelLibraryView()
        case .downloads: DownloadsView()
        case .runtimes: RuntimesView()
        case .performance: PerformanceView()
        case .jobs: JobsView()
        case .apiServer: APIServerView()
        case .integrations: IntegrationsView()
        case .security: SecurityView()
        case .settings: SettingsView()
        case .help: HelpView()
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { showPalette = true } label: {
                Image(systemName: "magnifyingglass")
            }
            .keyboardShortcut("k", modifiers: .command)
            .help("Search workspaces, models and commands (⌘K)")
            .accessibilityLabel("Search")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            modelMenu
            modeMenu
            memoryIndicator
            requestsIndicator
            gatewayMenu
            processesButton
            appearanceMenu
            refreshButton
        }
    }

    private struct ModelSummary {
        var name: String
        var readiness: String
        var color: Color
    }

    private var modelSummary: ModelSummary {
        if let op = state.activeModelOperation {
            return ModelSummary(
                name: "\(op.action.verb) \(op.modelName)…",
                readiness: op.phase,
                color: op.action == .loading ? Theme.accent : Theme.warning
            )
        }
        if let resident = state.loadedModels.first {
            let ready = (resident.state ?? "").lowercased() == "loaded"
            return ModelSummary(name: resident.id,
                                readiness: ready ? "Ready" : (resident.state?.capitalized ?? "Resident"),
                                color: ready ? Theme.success : Theme.warning)
        }
        if let pending = state.pendingChatModel {
            let loading = state.jobs.contains { $0.model == pending && !$0.isTerminal }
            return ModelSummary(name: pending,
                                readiness: loading ? "Loading" : "Selected",
                                color: loading ? Theme.warning : Theme.accent)
        }
        return ModelSummary(name: "No model", readiness: "Not loaded", color: Theme.textTertiary)
    }

    private var loadCandidates: [StudioModel] {
        Array(state.models.filter { !$0.isLoaded && !state.isModelOptimized($0.id) }.prefix(8))
    }

    private var modelMenu: some View {
        let summary = modelSummary
        return Menu {
            if state.loadedModels.isEmpty {
                Text("No model resident")
            } else if !state.loadedModels.isEmpty {
                Section("Resident") {
                    ForEach(state.loadedModels) { model in
                        Button {
                            state.openInChat(model.id)
                        } label: {
                            Label("Chat · \(model.id)", systemImage: "bubble.left.and.bubble.right")
                        }
                        Button {
                            Task { await state.unload(model.id) }
                        } label: {
                            Label("Unload \(model.id)", systemImage: "eject")
                        }
                    }
                }
            }
            if !loadCandidates.isEmpty {
                Section(state.optimizationEnabled ? "Load Optimized" : "Load") {
                    ForEach(loadCandidates) { model in
                        Button {
                            Task { await state.quickLoad(model.id) }
                        } label: {
                            Label(model.id, systemImage: state.optimizationEnabled ? "square.stack.3d.up.fill" : "bolt")
                        }
                    }
                }
            }
            Divider()
            Button(state.optimizationEnabled ? "Turn Off Model Optimization" : "Turn On Model Optimization") {
                Task { await state.setOptimizationEnabled(!state.optimizationEnabled) }
            }
            Button("Open Model Optimization") { state.workspace = .optimizationEngine }
            Button("Open Live Models") { state.workspace = .liveModels }
        } label: {
            HStack(spacing: 5) {
                if state.activeModelOperation != nil {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                } else {
                    Circle().fill(summary.color).frame(width: 6, height: 6)
                }
                Text(summary.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 150, alignment: .leading)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Resident model: \(summary.name) — \(summary.readiness)")
        .accessibilityLabel("Resident model")
        .accessibilityValue("\(summary.name), \(summary.readiness)")
    }

    private var modeMenu: some View {
        Menu {
            ForEach(["eco", "balanced", "power", "creative"], id: \.self) { mode in
                Button {
                    Task { await state.setMode(mode) }
                } label: {
                    if state.status?.mode == mode {
                        Label(mode.capitalized, systemImage: "checkmark")
                    } else {
                        Text(mode.capitalized)
                    }
                }
            }
        } label: {
            Label((state.status?.mode ?? "—").capitalized,
                  systemImage: "gauge.with.dots.needle.33percent")
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
        }
        .help("Operating mode — the backend enforces memory admission and leases")
        .accessibilityLabel("Operating mode")
        .accessibilityValue((state.status?.mode ?? "unknown").capitalized)
    }

    @ViewBuilder private var memoryIndicator: some View {
        if let memory = state.status?.memory {
            let headroom = memory.freePct
            HStack(spacing: 4) {
                Image(systemName: "memorychip")
                Text(headroom.map { "Headroom \($0)%" } ?? "Headroom unknown").monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 4)
            .foregroundStyle(headroom != nil ? pressureColor(memory.pressure) : Theme.textSecondary)
            .help("Memory headroom: backend admission headroom \(headroom.map { "\($0)%" } ?? "unknown"), pressure \(memory.pressure ?? "unknown"). Not exact free RAM.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Memory headroom")
            .accessibilityValue("\(headroom.map { "\($0) percent" } ?? "unknown"), \(memory.pressure ?? "unknown") pressure")
        }
    }

    private var requestsIndicator: some View {
        let active = state.activeJobs.count
        let waiting = state.waitingJobs.count
        return Button {
            state.workspace = .jobs
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "gearshape.2")
                Text("\(active)").monospacedDigit()
                if waiting > 0 {
                    Text("+\(waiting)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.warning)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active > 0 ? Theme.textPrimary : Theme.textSecondary)
            .lineLimit(1)
        }
        .buttonStyle(.plain)
        .help("\(active) active request\(active == 1 ? "" : "s"), \(waiting) waiting")
        .accessibilityLabel("Active requests")
        .accessibilityValue("\(active) active, \(waiting) waiting")
    }

    private var gatewayMenu: some View {
        Menu {
            Button(state.gatewayOn ? "Stop managed gateway" : "Start managed gateway") {
                Task {
                    if state.gatewayOn {
                        await ServiceManager.shared.stopGateway()
                    } else {
                        _ = await ServiceManager.shared.startGateway()
                    }
                    await state.refresh()
                }
            }
            Button("Open API Server") { state.workspace = .apiServer }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(state.gatewayOn ? Theme.success : Theme.textTertiary)
                    .frame(width: 5, height: 5)
                Image(systemName: "network")
                Text("GW").font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(state.gatewayOn ? Theme.success : Theme.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(state.gatewayOn
              ? "Managed gateway running on 127.0.0.1:17817"
              : "Managed gateway stopped (127.0.0.1:17817)")
        .accessibilityLabel("Managed gateway")
        .accessibilityValue(state.gatewayOn ? "Running" : "Stopped")
    }

    private var processesButton: some View {
        Button { showProcesses.toggle() } label: {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 12.5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textSecondary)
        .help("Processes, memory detail and service ports")
        .accessibilityLabel("Processes and services")
        .popover(isPresented: $showProcesses, arrowEdge: .bottom) {
            ProcessesPopover()
                .environmentObject(state)
        }
    }

    private var appearanceMenu: some View {
        Menu {
            Section("Appearance") {
                ForEach(ThemeAppearance.allCases) { mode in
                    Button {
                        theme.appearance = mode
                    } label: {
                        if theme.appearance == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Text(mode.title)
                        }
                    }
                }
            }
            Section("Experience") {
                Button {
                    state.experienceMode = state.experienceMode == "beginner" ? "advanced" : "beginner"
                    state.toast = "Switched to \(state.experienceMode.capitalized) mode"
                } label: {
                    Label(state.experienceMode == "beginner" ? "Switch to Advanced Mode" : "Switch to Beginner Mode",
                          systemImage: "slider.horizontal.3")
                }
                Button {
                    state.showOnboarding = true
                } label: {
                    Label("Run Setup Wizard…", systemImage: "sparkles")
                }
            }
        } label: {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 13))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Appearance: \(theme.appearance.title)")
        .accessibilityLabel("Appearance")
        .accessibilityValue(theme.appearance.title)
    }

    private var refreshButton: some View {
        Button {
            refreshSpinCount += 1
            Task { await state.refresh(full: true) }
        } label: {
            Image(systemName: "arrow.clockwise")
                .symbolEffect(.bounce, value: refreshSpinCount)
        }
        .keyboardShortcut("r", modifiers: .command)
        .help("Refresh status (⌘R)")
        .accessibilityLabel("Refresh status")
    }

    // MARK: Toast

    @ViewBuilder private var toast: some View {
        if let text = state.toast {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.success)
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 13).padding(.vertical, 7.5)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator.opacity(0.8), lineWidth: 0.7))
            .shadow(color: Color.black.opacity(0.18), radius: 12, y: 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Notice")
            .accessibilityValue(text)
            .task(id: text) {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                if state.toast == text { state.toast = nil }
            }
        }
    }

    // MARK: Helpers

    private var connectionColor: Color {
        switch state.connection {
        case .ready: return Theme.success
        case .connecting: return Theme.warning
        case .offline: return Theme.failure
        }
    }

    private var connectionHelp: String {
        switch state.connection {
        case .ready: return "Backend ready on 127.0.0.1:17802"
        case .connecting: return "Connecting to the backend"
        case .offline(let message): return message
        }
    }

    private var connectionText: String {
        switch state.connection {
        case .ready: return "Online"
        case .connecting: return "Connecting"
        case .offline: return "Offline"
        }
    }

    private func pressureColor(_ value: String?) -> Color {
        switch value {
        case "red": return Theme.failure
        case "yellow": return Theme.warning
        default: return Theme.textPrimary
        }
    }
}

// MARK: - Sidebar row

private struct SidebarRow: View {
    let workspace: Workspace
    let isSelected: Bool
    var badgeCount: Int? = nil
    var selectionNamespace: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    private var iconAccent: Color {
        switch workspace {
        case .overview, .chat: return Theme.accent
        case .liveModels, .models: return Theme.vizCyan
        case .usage, .performance: return Theme.vizBlue
        case .compute, .workflows: return Theme.vizGreen
        case .training, .developer: return Theme.vizPurple
        case .optimizationEngine: return Theme.vizAmber
        case .images: return Theme.vizBlue
        case .video: return Theme.vizCyan
        case .threeD: return Theme.vizPurple
        case .library: return Theme.accent
        case .voice, .transcription, .audio: return Theme.vizCyan
        case .music: return Theme.vizRose
        case .knowledge: return Theme.vizGreen
        case .calculator, .jobs: return Theme.vizAmber
        default: return Theme.accent
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8.5) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .frame(width: 17, alignment: .center)
                    .foregroundStyle(isSelected ? iconAccent
                                     : (hovering ? iconAccent.opacity(0.9) : Theme.textSecondary))
                    .symbolEffect(.bounce.up.byLayer, value: isSelected)
                Text(workspace.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Theme.textPrimary
                                     : (hovering ? Theme.textPrimary : Theme.textSecondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let badgeCount, badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(iconAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(iconAccent.opacity(0.16), in: Capsule())
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .contentShape(Rectangle())
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.sidebarSelection)
                        .matchedGeometryEffect(id: "sidebarActivePill", in: selectionNamespace)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.sidebarSelection.opacity(0.45))
                }
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(iconAccent)
                        .frame(width: 3, height: 15)
                        .padding(.leading, 2)
                        .matchedGeometryEffect(id: "sidebarActiveBar", in: selectionNamespace)
                }
            }
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(StudioPressButtonStyle(pressScale: 0.975, hoverScale: 1.0))
        .onHover { hovering = $0 }
        .help(workspace.title)
    }
}

private struct SidebarProcessesButton: View {
    @EnvironmentObject private var state: AppState
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            Label("Processes", systemImage: "list.bullet.rectangle")
                .font(.system(size: 12))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textSecondary)
        .help("Processes, memory detail and service ports")
        .accessibilityLabel("Processes and services")
        .popover(isPresented: $presented, arrowEdge: .bottom) {
            ProcessesPopover()
                .environmentObject(state)
        }
    }
}

// MARK: - Processes popover

/// Verbose process names and service ports live here instead of the toolbar.
private struct ProcessesPopover: View {
    @EnvironmentObject private var state: AppState
    @State private var diag: DiagnosticsBundle?
    @State private var diagExportPath: String?
    @State private var diagLoading = false
    @State private var diagError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Processes & services")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Loopback-only; nothing is routed to a cloud service.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Self-Diagnostics (Privacy-Redacted)") {
                    HStack(spacing: 8) {
                        Button {
                            Task { await runDiagnostics(export: false) }
                        } label: {
                            Label(diagLoading ? "Checking…" : "Run Check", systemImage: "stethoscope")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(diagLoading)

                        Button {
                            Task { await runDiagnostics(export: true) }
                        } label: {
                            Label("Export JSON", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(diagLoading)
                    }

                    if let diagError {
                        Text(diagError)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.failure)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let d = diag {
                        fact("Health", (d.healthStatus ?? "unknown").replacingOccurrences(of: "_", with: " ").capitalized)
                        if let db = d.database {
                            fact("SQLite", "\(db.integrity ?? "?") · \((db.journalMode ?? "?").uppercased()) · \(db.sizeMb.map { String(format: "%.2f MB", $0) } ?? "—")")
                            if let mcp = db.mcpGovernance {
                                fact("MCP Governance", "\(mcp.approved ?? 0)/\(mcp.total ?? 0) approved")
                            }
                        }
                        if let recs = d.recommendations, !recs.isEmpty {
                            ForEach(recs, id: \.self) { rec in
                                Text("• \(rec)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if let exported = diagExportPath, !exported.isEmpty {
                        Text("Saved (0600): \(URL(fileURLWithPath: exported).lastPathComponent)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.success)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                section("Services") {
                    service("Studio API", port: "127.0.0.1:17802", running: state.connection.isReady)
                    service("Managed gateway", port: "127.0.0.1:17817", running: state.gatewayOn)
                    service("Model Optimization", port: "Built-in Native Engine", running: state.optimizationEnabled)
                    service("LM Studio", port: "127.0.0.1:1234", running: nil)
                    Text("LM Studio on port 1234 bypasses Studio scheduling; its presence is not verified by the Studio API.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let memory = state.status?.memory {
                    section("Memory") {
                        fact("Admission", mb(memory.admissionMb))
                        fact("Headroom", memory.freePct.map { "\($0)%" } ?? "—")
                        fact("Headroom reported", mb(memory.headroomMb))
                        fact("Swap used", mb(memory.swapUsedMb))
                        fact("Swap growth", mb(memory.swapGrowthMb))
                        fact("Compressor", memory.compressorPct.map { "\($0)%" } ?? "—")
                        fact("Pressure", (memory.pressure ?? "unknown").capitalized)
                        if let recommendation = memory.recommendation, !recommendation.isEmpty {
                            Text(recommendation)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let top = state.status?.memory?.top, !top.isEmpty {
                    section("Top memory process") {
                        Text(top)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                section("Job engine") {
                    fact("Mode", (state.status?.mode ?? "—").capitalized)
                    fact("Worker", state.status?.worker == true ? "Active" : "Idle")
                    if let lock = state.status?.lock, !lock.isEmpty { fact("Lock", lock) }
                    fact("Leases", "\(state.status?.leasesActive ?? 0)")
                    fact("Waiting", "\(state.status?.jobsWaiting ?? 0)")
                    fact("Approvals", "\(state.status?.approvalsPending ?? 0)")
                    Button {
                        Task { await state.restartBackend() }
                    } label: {
                        Label("Restart Studio Backend & Workers", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.top, 4)
                }
            }
            .padding(14)
        }
        .frame(width: 370)
        .frame(maxHeight: 520)
        .background(Theme.content)
    }

    private func runDiagnostics(export: Bool) async {
        diagLoading = true
        diagError = nil
        do {
            let env = try await APIClient.shared.diagnostics(export: export, probe: true)
            diag = env.diagnostics
            if let path = env.exportedPath ?? env.diagnostics?.exportedPath {
                diagExportPath = path
            }
        } catch {
            diagError = error.localizedDescription
        }
        diagLoading = false
    }

    private func section<Content: View>(_ title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Theme.textSecondary)
            content()
        }
    }

    private func service(_ name: String, port: String, running: Bool?) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(running == true ? Theme.success : Theme.textTertiary)
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(port)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 6)
            Text(running == true ? "Running" : (running == false ? "Stopped" : "Not verified"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(running == true ? Theme.success : Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
    }

    private func mb(_ value: Int?) -> String {
        value.map { "\($0) MB" } ?? "—"
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var theme = ThemeState.shared
    @State private var showAssistant = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 760
            let veryCompact = geo.size.width < 560
            HStack(spacing: compact ? 6 : 8) {
                HStack(spacing: 4) {
                    Circle().fill(connectionColor).frame(width: 6, height: 6)
                    Text(connectionText).font(.system(size: 11, weight: .medium))
                    if case .offline = state.connection {
                        Button("Restart") {
                            Task { await state.restartBackend() }
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .help("Restart the local Studio backend")
                    } else if state.connection.isReady && state.status?.worker == false {
                        Button(veryCompact ? "Restart" : "Worker idle · Restart") {
                            Task { await state.restartBackend() }
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                        .help("Studio worker is idle — click to restart backend workers")
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
                .help(connectionHelp)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Backend")
                .accessibilityValue(connectionText)

                divider

                Label("\(state.loadedModels.count) loaded", systemImage: "bolt.fill")
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .help("Models active in standard and optimized runtimes")

                if let op = state.activeModelOperation {
                    StatusBarModelOpBadge(operation: op)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if !state.leases.isEmpty && !veryCompact {
                    HStack(spacing: 3) {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                        Text("\(state.leases.count) leased")
                    }
                    .help("Active model leases")
                }

                let running = state.jobs.filter { $0.state == "RUNNING" || $0.state == "LOADING" }.count
                let waiting = state.jobs.filter {
                    $0.state == "QUEUED" || $0.state == "WAITING_FOR_MEMORY" || $0.state == "WAITING_FOR_LEASE"
                }.count
                if running > 0 {
                    Label("\(running) running", systemImage: "gearshape.2.fill")
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Jobs currently running or loading")
                }
                if waiting > 0 {
                    Label("\(waiting) waiting", systemImage: "hourglass")
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Jobs queued or waiting for memory / a lease")
                }

                Spacer(minLength: 4)

                if state.gatewayOn {
                    HStack(spacing: 3) {
                        Image(systemName: "network")
                        Text(veryCompact ? "GW" : "GW :17817").monospacedDigit()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Theme.success)
                    .help("Managed gateway running on 127.0.0.1:17817")
                    .accessibilityLabel("Managed gateway running on port 17817")
                }
                if state.optimizationEnabled {
                    Button { state.workspace = .optimizationEngine } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.up.fill")
                            Text(veryCompact ? "Opt" : "Optimized")
                        }
                        .foregroundStyle(Theme.vizAmber)
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("AI Studio Native Optimization Engine active (Low-RAM + 2x Context)")
                    .accessibilityLabel("Model Optimization")
                }

                if !compact {
                    Label(theme.appearance.shortTitle,
                          systemImage: "circle.lefthalf.filled")
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .help("Appearance: \(theme.appearance.title). \(theme.effectiveDescription)")
                        .accessibilityLabel("Appearance")
                        .accessibilityValue(theme.appearance.title)
                }

                if state.workspace != .chat {
                    divider
                    Button { showAssistant.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            Text("Assist")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Open AI Studio Quick Assistant")
                    .popover(isPresented: $showAssistant, arrowEdge: .top) {
                        BotHubPopoverContent(dismiss: { showAssistant = false })
                            .environmentObject(state)
                    }
                }

                divider

                Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0")")
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                    .help("AI Studio version")
            }
            .font(.system(size: 12.5))
            .lineLimit(1)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .frame(width: geo.size.width, height: 26, alignment: .leading)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: 26)
        .frame(height: 26)
        .background(.bar)
        .clipped()
        .help("Loopback-only studio — no cloud routing")
    }

    private var divider: some View {
        Rectangle().fill(Theme.separator).frame(width: 0.5, height: 10)
    }

    private var connectionColor: Color {
        switch state.connection {
        case .ready: return Theme.success
        case .connecting: return Theme.warning
        case .offline: return Theme.failure
        }
    }

    private var connectionText: String {
        switch state.connection {
        case .ready: return "Online"
        case .connecting: return "Connecting"
        case .offline: return "Offline"
        }
    }

    private var connectionHelp: String {
        switch state.connection {
        case .ready: return "Backend ready on 127.0.0.1:17802"
        case .connecting: return "Connecting to the backend"
        case .offline(let message): return message
        }
    }
}

// MARK: - Command palette

struct CommandPalette: View {
    @EnvironmentObject private var state: AppState
    @Binding var isPresented: Bool
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private func matches(_ workspace: Workspace) -> Bool {
        query.isEmpty || workspace.title.localizedCaseInsensitiveContains(query)
    }

    private var modelHits: [StudioModel] {
        guard !query.isEmpty else { return [] }
        return state.models.filter {
            $0.id.localizedCaseInsensitiveContains(query) ||
            ($0.publisher ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                TextField("Search workspaces and models", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
                    .accessibilityLabel("Search workspaces and models")
                Button("Close") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderless)
                    .help("Close the command palette")
            }
            .padding(12)

            Rectangle().fill(Theme.separator).frame(height: 0.5)

            List {
                ForEach(SidebarGroup.allCases) { group in
                    let hits = group.workspaces.filter(matches)
                    if !hits.isEmpty {
                        Section(group.title) {
                            ForEach(hits) { workspace in
                                Button {
                                    state.workspace = workspace
                                    isPresented = false
                                } label: {
                                    Label(workspace.title, systemImage: workspace.symbol)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if matches(.help) {
                    Section("Help") {
                        Button {
                            state.workspace = .help
                            isPresented = false
                        } label: {
                            Label(Workspace.help.title, systemImage: Workspace.help.symbol)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !modelHits.isEmpty {
                    Section("Models") {
                        ForEach(modelHits) { model in
                            let isReady = model.isLoaded || state.isModelOptimized(model.id)
                            Button {
                                if isReady {
                                    state.openInChat(model.id)
                                } else {
                                    Task { await state.quickLoad(model.id) }
                                    state.toast = "Loading \(model.id)…"
                                }
                                isPresented = false
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(state.isModelOptimized(model.id) ? Theme.vizAmber : (model.isLoaded ? Theme.success : Theme.textTertiary))
                                        .frame(width: 6, height: 6)
                                    Text(model.id).font(.system(size: 13)).lineLimit(1)
                                    Spacer()
                                    if let quant = model.quantization, !quant.isEmpty {
                                        Text(quant)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    Text(isReady ? "Chat" : "Load")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(isReady ? Theme.success : Theme.accent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background((isReady ? Theme.success : Theme.accent).opacity(0.12), in: Capsule())
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(Theme.content)
        }
        .frame(width: 480, height: 400)
        .background(Theme.content)
        .onAppear { searchFocused = true }
    }
}

// MARK: - Smooth Workspace Fade Container

/// Isolates workspace swaps from parent layout transactions so new tabs lay out
/// immediately in their exact final frame (zero flying/morphing cards) while
/// fading in cleanly like Apple System Settings.
private struct WorkspaceFadeContainer<Content: View>: View {
    let workspace: Workspace
    let reduceMotion: Bool
    @ViewBuilder let content: () -> Content
    @State private var opacity: Double = 1.0

    var body: some View {
        content()
            .opacity(opacity)
            .onChange(of: workspace) { _, _ in
                guard !reduceMotion else {
                    opacity = 1.0
                    return
                }
                opacity = 0.86
                withAnimation(.easeOut(duration: 0.14)) {
                    opacity = 1.0
                }
            }
    }
}

// MARK: - Live Model Loading / Unloading HUD

private struct ModelOperationHUD: View {
    let operation: AppState.ModelOperationStatus

    private var accentColor: Color {
        operation.action == .loading ? Theme.accent : Theme.warning
    }

    var body: some View {
        TimelineView(.periodic(from: operation.startedAt, by: 0.25)) { context in
            let elapsed = max(0.0, context.date.timeIntervalSince(operation.startedAt))
            let remaining = max(0, operation.estimatedSeconds - Int(elapsed.rounded(.down)))
            let progress = min(0.92, elapsed / max(1.0, Double(operation.estimatedSeconds)))
            let countdownText = remaining > 0
                ? "~\(remaining)s remaining"
                : "Almost ready… (\(Int(elapsed))s)"

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.16))
                            .frame(width: 28, height: 28)
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.75)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text("\(operation.action.verb) \(operation.modelName)")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        HStack(spacing: 6) {
                            Text(operation.phase)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                            Text("·")
                                .foregroundStyle(Theme.textTertiary)
                            Text(countdownText)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accentColor)
                        }
                    }

                    Spacer(minLength: 10)

                    Text("\(Int(elapsed))s")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.separator.opacity(0.55))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [accentColor, accentColor.opacity(0.72)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(18, geo.size.width * progress))
                            .animation(.linear(duration: 0.25), value: progress)
                    }
                }
                .frame(height: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minWidth: 320, maxWidth: 440)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accentColor.opacity(0.35), lineWidth: 0.9)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 14, y: 5)
        }
    }
}

private struct StatusBarModelOpBadge: View {
    let operation: AppState.ModelOperationStatus

    private var color: Color {
        operation.action == .loading ? Theme.accent : Theme.warning
    }

    var body: some View {
        TimelineView(.periodic(from: operation.startedAt, by: 0.5)) { context in
            let elapsed = max(0, Int(context.date.timeIntervalSince(operation.startedAt)))
            let remaining = max(0, operation.estimatedSeconds - elapsed)
            let label = remaining > 0
                ? "\(operation.action.verb)… ~\(remaining)s"
                : "\(operation.action.verb)… \(elapsed)s"
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.65)
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
    }
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Intelligence profiles

enum ChatProfile: String, CaseIterable, Identifiable {
    case fast, freedom, expert

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "Fast"
        case .freedom: return "Freedom"
        case .expert: return "Expert"
        }
    }

    var model: String {
        switch self {
        case .fast: return "qwen3.8-9b-distill"
        case .freedom: return "qwen3.5-9b-heretic"
        case .expert: return "ternary-bonsai-2.5-27b"
        }
    }

    var reasoning: String {
        switch self {
        case .fast, .freedom: return "none"
        case .expert: return "low"
        }
    }

    var maxTokens: Int { baseTokens }

    var baseTokens: Int {
        switch self {
        case .fast: return 512
        case .freedom: return 768
        case .expert: return 1024
        }
    }

    var maxBudget: Int {
        switch self {
        case .fast: return 2048
        case .freedom: return 4096
        case .expert: return 4096
        }
    }

    var contextLimit: Int {
        switch self {
        case .fast, .freedom: return 8192
        case .expert: return 4096
        }
    }

    static func forModel(_ model: String) -> ChatProfile {
        switch model {
        case ChatProfile.fast.model: return .fast
        case ChatProfile.freedom.model: return .freedom
        default: return .expert
        }
    }

    func outputBudget(text: String, planTokens: Int, toolSchemaTokens: Int,
                      modelContext: Int) -> Int {
        let effectiveContext = min(contextLimit, modelContext)
        let available = max(256, effectiveContext - planTokens - toolSchemaTokens - 384)
        let upper = min(maxBudget, available)
        let lower = baseTokens
        let lowerText = text.lowercased()
        let complex = text.count > 500 || ["write", "explain", "analy", "detail", "essay",
                                           "refactor", "debug", "step-by-step", "compare"]
            .contains(where: { lowerText.contains($0) })
        let desired: Int
        if complex {
            desired = maxBudget
        } else if text.count > 180 {
            desired = (baseTokens + maxBudget) / 2
        } else {
            desired = baseTokens
        }
        return max(128, min(upper, max(lower, desired)))
    }
}

// MARK: - Storage

/// A message in a local conversation. Every property added after the first
/// release is optional so the existing `conversations.json` (which has only
/// role/id/content/createdAt, plus two user messages with no assistant reply)
/// still decodes. No history is invented on launch.
struct StoredMessage: Codable, Identifiable, Hashable {
    var id = UUID()
    var role: String
    var content: String
    var imagePath: String?
    var jobID: String?
    var createdAt = Date()

    // Lifecycle + diagnostics (all optional for backward compatibility).
    var status: String?
    var detail: String?
    var error: String?
    var model: String?
    var routeNote: String?
    var reasoning: String?
    var finishReason: String?
    var promptTokens: Int?
    var completionTokens: Int?
    var reasoningTokens: Int?
    var durationMs: Int?
    var toolCalls: [String]?
    var contextTokens: Int?
    var contextDropped: Int?
    var contextSource: String?
    var inferenceCalls: Int?
    var toolRounds: Int?
    var toolName: String?
    var toolStatus: String?
    var toolResult: String?
    var toolDurationMs: Int?
    var toolCitations: [String]?
    var artifactPath: String?
    var artifactType: String?
    var artifactID: String?
    var updatedAt: Date?

    var hasVisibleText: Bool {
        !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var phase: ChatPhase? {
        status.flatMap(ChatPhase.init(persistedStatus:))
    }
}

struct Conversation: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var model: String
    var messages: [StoredMessage] = []
    var updatedAt = Date()
}

@MainActor
final class ChatStore: ObservableObject {
    /// One store for the app. Background sends keep writing to the same object
    /// when the user leaves and re-enters Chat, so a later save cannot wipe a
    /// result produced while the view was gone.
    static let shared = ChatStore()

    @Published var conversations: [Conversation] = []
    @Published var selectedID: UUID?
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("conversations.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = decoded
            selectedID = decoded.first?.id
        }
    }

    var storageURL: URL { url }

    var selected: Conversation? {
        get { conversations.first { $0.id == selectedID } }
        set {
            guard let newValue, let idx = conversations.firstIndex(where: { $0.id == newValue.id }) else { return }
            conversations[idx] = newValue
            save()
        }
    }

    func newConversation(model: String) -> UUID {
        let c = Conversation(title: "New chat", model: model)
        conversations.insert(c, at: 0)
        selectedID = c.id
        save()
        return c.id
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if selectedID == id { selectedID = conversations.first?.id }
        save()
    }

    func rename(_ id: UUID, to title: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].title = title.isEmpty ? "Untitled" : title
        save()
    }

    func setModel(_ model: String, for id: UUID) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }),
              conversations[idx].model != model else { return }
        var conversation = conversations[idx]
        conversation.model = model
        conversation.updatedAt = Date()
        conversations[idx] = conversation
        save()
    }

    func append(_ message: StoredMessage, to id: UUID) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].messages.append(message)
        conversations[idx].updatedAt = Date()
        if conversations[idx].title == "New chat", message.role == "user" {
            let title = String(message.content.prefix(42))
            conversations[idx].title = title.isEmpty ? "New chat" : title
        }
        save()
    }

    /// Appends the single assistant placeholder for a send. Returns its stable
    /// UUID so the runtime can update exactly that message, in exactly that
    /// conversation, regardless of the current selection.
    @discardableResult
    func beginAssistant(conversationID: UUID, model: String) -> UUID? {
        guard let idx = conversations.firstIndex(where: { $0.id == conversationID }) else { return nil }
        let message = StoredMessage(
            role: "assistant",
            content: "",
            status: ChatPhase.preparing.persistedStatus,
            model: model
        )
        var conversation = conversations[idx]
        conversation.messages.append(message)
        conversation.updatedAt = Date()
        conversations[idx] = conversation
        save()
        return message.id
    }

    /// Mutates one message by stable IDs. `persist` lets streaming update the
    /// visible text frequently without writing the file on every token.
    func updateMessage(conversationID: UUID, messageID: UUID, persist: Bool = true,
                       _ mutate: (inout StoredMessage) -> Void) {
        guard let cIdx = conversations.firstIndex(where: { $0.id == conversationID }),
              let mIdx = conversations[cIdx].messages.firstIndex(where: { $0.id == messageID })
        else { return }

        var conversation = conversations[cIdx]
        var message = conversation.messages[mIdx]
        mutate(&message)
        message.updatedAt = Date()
        conversation.messages[mIdx] = message
        conversation.updatedAt = Date()
        conversations[cIdx] = conversation
        if persist { save() }
    }

    /// On launch, a persisted in-flight placeholder has no runtime behind it.
    /// Mark it interrupted instead of showing an endless spinner.
    @discardableResult
    func reconcileStaleActive(activeMessageIDs: Set<UUID>) -> Int {
        var changed = 0
        for cIdx in conversations.indices {
            var conversation = conversations[cIdx]
            for mIdx in conversation.messages.indices {
                var message = conversation.messages[mIdx]
                guard message.role == "assistant",
                      let phase = message.phase, phase.isActive,
                      !activeMessageIDs.contains(message.id) else { continue }
                message.status = ChatPhase.interrupted.persistedStatus
                message.error = "The app closed before this reply completed. The job may still be visible in Jobs."
                message.detail = "No assistant text was received into this window."
                message.updatedAt = Date()
                conversation.messages[mIdx] = message
                changed += 1
            }
            if changed > 0 { conversations[cIdx] = conversation }
        }
        if changed > 0 { save() }
        return changed
    }

    func hasAssistant(jobID: String, in conversationID: UUID) -> Bool {
        guard let conversation = conversations.first(where: { $0.id == conversationID }) else { return false }
        return conversation.messages.contains { $0.role == "assistant" && $0.jobID == jobID }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Chat

struct ChatView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var store = ChatStore.shared
    @StateObject private var prefs = PreferencesStore.shared
    @StateObject private var runtime = ChatRuntime.shared

    @AppStorage("ai.studio.chat.sidebar") private var showSidebar = true
    @AppStorage("ai.studio.chat.sidebarWidth") private var sidebarWidth = 236.0
    @AppStorage("ai.studio.chat.inspector") private var showInspector = false
    @AppStorage("ai.studio.chat.sendOnEnter") private var sendOnEnter = false

    @AppStorage("ai.studio.chat.profile") private var profileRaw = ChatProfile.fast.rawValue
    @State private var draft = ""
    @State private var model = "qwen3.8-9b-distill"
    @State private var reasoning = "none"
    @State private var maxTokens = 512
    @State private var adaptiveBudget = true
    @State private var autoRoute = false
    @State private var attachedImage: URL?
    @State private var showSearch = false
    @State private var search = ""
    @State private var showAdvanced = false
    @State private var showHostedChat = false
    @State private var deleting: Conversation?
    @State private var composerWidth: CGFloat = 640
    @State private var viewportHeight: CGFloat = 0
    @State private var contentBottom: CGFloat = 0
    @State private var dragStartWidth: Double?
    @State private var acceptanceStarted = false
    @FocusState private var composerFocused: Bool

    private let bottomAnchor = "chat-bottom-anchor"

    private var profile: ChatProfile {
        ChatProfile(rawValue: profileRaw) ?? .fast
    }

    private var profileBinding: Binding<String> {
        Binding(
            get: { profileRaw },
            set: { raw in
                guard let next = ChatProfile(rawValue: raw) else { return }
                profileRaw = raw
                model = next.model
                reasoning = next.reasoning
                maxTokens = next.maxTokens
                if let id = store.selectedID {
                    store.setModel(next.model, for: id)
                }
            }
        )
    }

    private func applyProfile(_ next: ChatProfile) {
        profileRaw = next.rawValue
        model = next.model
        reasoning = next.reasoning
        maxTokens = next.baseTokens
    }

    private func adaptiveOutputBudget(text: String, plan: ChatContextPlan,
                                      toolSchemaTokens: Int) -> Int {
        let modelContext = state.models.first(where: { $0.id == model })?.maxContext ?? 8192
        return profile.outputBudget(text: text, planTokens: plan.estimatedTokens,
                                    toolSchemaTokens: toolSchemaTokens,
                                    modelContext: modelContext)
    }

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                conversationSidebar
                    .frame(width: CGFloat(min(340, max(190, sidebarWidth))))
                sidebarDivider
            }
            chatColumn
            if showInspector {
                inspectorDivider
                modelInspector
                    .frame(width: 252)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear(perform: prepare)
        .onChange(of: state.pendingChatModel) { _, requested in
            guard let requested else { return }
            model = requested
            _ = store.newConversation(model: requested)
            state.pendingChatModel = nil
        }
        .onChange(of: store.selectedID) { _, _ in
            if let conversation = store.selected, !conversation.model.isEmpty {
                model = conversation.model
                let selected = ChatProfile.forModel(model)
                profileRaw = selected.rawValue
                reasoning = selected.reasoning
                maxTokens = selected.maxTokens
            }
        }
        .onChange(of: model) { _, newValue in
            guard let id = store.selectedID, let conversation = store.selected,
                  conversation.model != newValue else { return }
            store.setModel(newValue, for: id)
        }
        .alert("Delete conversation?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let conversation = deleting { deleteConversation(conversation) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("This removes the local transcript from this Mac. A running job is cancelled first.")
        }
        .sheet(isPresented: $showHostedChat) { HostedChatView() }
    }

    private func prepare() {
        if let conversation = store.selected, !conversation.model.isEmpty {
            model = conversation.model
            let selected = ChatProfile.forModel(model)
            profileRaw = selected.rawValue
            reasoning = selected.reasoning
            maxTokens = selected.maxTokens
        } else {
            applyProfile(profile)
        }
        if store.selectedID == nil {
            _ = store.newConversation(model: model)
        }
        let active = Set(runtime.activities.values.filter(\.isActive).map(\.assistantMessageID))
        _ = store.reconcileStaleActive(activeMessageIDs: active)
        composerFocused = true
        runAcceptanceIfRequested()
    }

    // MARK: Sidebar

    private var conversationSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Conversations")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text("\(store.conversations.count)")
                    .font(.system(size: 9.5, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    newChat()
                } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help("New chat (⌘N)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if showSearch {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                    TextField("Search chats", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 10))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator, lineWidth: 0.8))
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }

            Divider()

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(filteredConversations) { conversation in
                        conversationRow(conversation)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 7)
            }

            Divider()
            HStack(spacing: 6) {
                Button {
                    newChat()
                } label: {
                    Label("New chat", systemImage: "plus")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showSidebar = false }
                } label: {
                    Image(systemName: "sidebar.left").font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Collapse the conversation sidebar")
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
        }
        .background(Theme.sidebar)
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        let selected = store.selectedID == conversation.id
        let active = runtime.hasActiveRun(in: conversation.id)
        return HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1)
                .fill(selected ? Theme.gold : Color.clear)
                .frame(width: 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(conversation.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if active {
                        Circle().fill(Theme.gold).frame(width: 5, height: 5)
                            .help("A reply is in progress")
                    }
                    Spacer(minLength: 2)
                    Text(conversation.updatedAt, style: .relative)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(previewText(conversation))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("\(conversation.messages.count) msg")
                    Text("·")
                    Text(conversation.model.isEmpty ? "no model" : conversation.model)
                        .lineLimit(1)
                }
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(selected ? Theme.sidebarSelection : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { store.selectedID = conversation.id }
        .contextMenu {
            Button("Rename…") { rename(conversation) }
            Button("Copy transcript") { copyTranscript(conversation) }
            Divider()
            Button("Delete", role: .destructive) { deleting = conversation }
        }
    }

    private var sidebarDivider: some View {
        ZStack {
            Rectangle().fill(Theme.separator).frame(width: 1)
        }
        .frame(width: 5)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
        }
        .gesture(
            DragGesture()
                .onChanged { value in
                    if dragStartWidth == nil { dragStartWidth = sidebarWidth }
                    let proposed = (dragStartWidth ?? sidebarWidth) + Double(value.translation.width)
                    sidebarWidth = min(340, max(190, proposed))
                }
                .onEnded { _ in dragStartWidth = nil }
        )
    }

    private var inspectorDivider: some View {
        Rectangle().fill(Theme.separator).frame(width: 1)
    }

    // MARK: Central column

    private var chatColumn: some View {
        VStack(spacing: 0) {
            if let conversation = store.selected {
                header(conversation)
                Divider()
                conversationScroll(conversation)
                Divider()
                composer(conversation)
            } else {
                VStack(spacing: 16) {
                    EmptyState(symbol: "bubble.left.and.bubble.right",
                               title: "No conversation",
                               message: "Create a chat to begin. Transcripts stay on this Mac.")
                    Button("New chat") { newChat() }.buttonStyle(GoldButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    private func header(_ conversation: Conversation) -> some View {
        let readiness = readiness(for: model)
        return HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showSidebar.toggle() }
            } label: {
                Image(systemName: showSidebar ? "sidebar.left" : "sidebar.right")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help(showSidebar ? "Hide conversation sidebar" : "Show conversation sidebar")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                HStack(spacing: 7) {
                    modelMenu
                    Picker("Profile", selection: profileBinding) {
                        ForEach(ChatProfile.allCases) { item in
                            Text(item.title).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 166)
                    .help("Fast is the default; Freedom uses the reduced-refusal 9B; Expert uses the 27B model with 4096 context.")
                    StatusPill(text: readiness.text, color: readiness.tone)
                        .help(readiness.detail)
                    if state.gatewayOn {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.gold)
                            .help("Streaming through the managed gateway")
                    } else {
                        Image(systemName: "tray.full")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.textSecondary)
                            .help("Queued job mode")
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                if showSearch {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                        TextField("Search", text: $search)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .frame(width: 120)
                        if !search.isEmpty {
                            Button { search = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 9.5))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator, lineWidth: 0.8))
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            showSearch = true
                            showSidebar = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Search conversations")
                }

                Button { newChat() } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("New chat (⌘N)")

                optionsMenu(conversation)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.background)
    }

    private var modelMenu: some View {
        Menu {
            if chatModels.isEmpty {
                Text("No chat models reported")
            } else {
                ForEach(chatModels) { candidate in
                    Button {
                        model = candidate.id
                        profileRaw = ChatProfile.forModel(candidate.id).rawValue
                    } label: {
                        if candidate.id == model {
                            Label(candidate.id, systemImage: "checkmark")
                        } else {
                            Text(candidate.id)
                        }
                    }
                }
            }
            Divider()
            Button("Model settings…") { state.workspace = .settings }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "cpu").font(.system(size: 9.5))
                Text(model)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.separator, lineWidth: 0.8))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Model for this conversation")
    }

    private func optionsMenu(_ conversation: Conversation) -> some View {
        Menu {
            Button("New chat") { newChat() }
            Button("Rename…") { rename(conversation) }
            Button("Copy transcript") { copyTranscript(conversation) }
            Divider()
            Toggle("Conversation sidebar", isOn: $showSidebar)
            Toggle("Model inspector", isOn: $showInspector)
            Divider()
            Button("Advanced inference settings…") { showAdvanced = true }
            Button("Hosted ModelScope chat…") { showHostedChat = true }
            Button("Open model settings") { state.workspace = .settings }
            Button("Reveal conversation storage") {
                NSWorkspace.shared.activateFileViewerSelecting([store.storageURL])
            }
            Divider()
            Button("Delete conversation", role: .destructive) { deleting = conversation }
        } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 11.5))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Chat options")
    }

    // MARK: Messages

    private func conversationScroll(_ conversation: Conversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if conversation.messages.isEmpty {
                        welcome
                    }
                    ForEach(conversation.messages) { message in
                        messageView(message, conversation: conversation)
                            .id(message.id)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(bottomAnchor)
                        .background(
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: ChatBottomKey.self,
                                    value: geometry.frame(in: .named("chatScroll")).maxY
                                )
                            }
                        )
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 920, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .coordinateSpace(name: "chatScroll")
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(key: ChatViewportKey.self, value: geometry.size.height)
                }
            )
            .onPreferenceChange(ChatBottomKey.self) { value in contentBottom = value }
            .onPreferenceChange(ChatViewportKey.self) { value in viewportHeight = value }
            .onChange(of: conversation.messages.count) { _, _ in scrollIfNearBottom(proxy) }
            .onChange(of: conversation.messages.last?.content.count ?? 0) { _, _ in scrollIfNearBottom(proxy) }
            .overlay(alignment: .bottomTrailing) {
                if !isNearBottom {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(bottomAnchor, anchor: .bottom)
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(8)
                            .background(Theme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 0.8))
                            .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 18)
                    .padding(.bottom, 12)
                    .help("Scroll to the latest message")
                }
            }
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            }
        }
    }

    private var isNearBottom: Bool {
        guard viewportHeight > 0 else { return true }
        return contentBottom - viewportHeight < 120
    }

    private func scrollIfNearBottom(_ proxy: ScrollViewProxy) {
        guard isNearBottom else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            proxy.scrollTo(bottomAnchor, anchor: .bottom)
        }
    }

    @ViewBuilder
    private func messageView(_ message: StoredMessage, conversation: Conversation) -> some View {
        if message.role == "user" {
            userMessageView(message)
        } else {
            ChatAssistantMessageView(
                message: message,
                activity: runtime.activity(for: message.id),
                fallbackModel: model,
                onStop: { stop(message, conversation: conversation) },
                onRetry: { retry(message, conversation: conversation) },
                onViewJob: { viewJob($0) },
                onOpenSettings: { state.workspace = .settings }
            )
        }
    }

    private func userMessageView(_ message: StoredMessage) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer(minLength: 70)
            VStack(alignment: .trailing, spacing: 5) {
                if let path = message.imagePath, let image = NSImage(contentsOfFile: path) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))
                }
                Text(message.content)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.goldSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack(spacing: 5) {
                    Text("You")
                    Text("·")
                    Text(message.createdAt, style: .time)
                }
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.brandGradient)
                        .frame(width: 30, height: 30)
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Start a conversation")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Local inference through the studio scheduler")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Text("Queued jobs wait for memory and show the real wait reason. When the gateway is on, replies stream token by token. Every answer is validated before it is marked complete.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
        }
        .padding(.vertical, 26)
    }

    // MARK: Composer

    private func composer(_ conversation: Conversation) -> some View {
        let busy = runtime.isBusy(conversationID: conversation.id)
        let active = runtime.activeActivity(in: conversation.id)

        return VStack(spacing: 8) {
            if let active {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(active.phase.label)
                        .font(.system(size: 10.5, weight: .semibold))
                    if let reason = active.waitReason, !reason.isEmpty {
                        Text(reason)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let jobID = active.jobID {
                        Text("job \(jobID)")
                            .font(.system(size: 9)).monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    }
                    Button("Stop") {
                        runtime.stopAll(in: conversation.id, store: store)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5, weight: .medium))
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.horizontal, 3)
            }

            HStack(spacing: 7) {
                Button {
                    pickImage()
                } label: {
                    Image(systemName: "photo.badge.plus").font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Attach an image for a vision model")

                if let image = attachedImage {
                    HStack(spacing: 5) {
                        Image(systemName: "photo").font(.system(size: 9))
                        Text(image.lastPathComponent)
                            .font(.system(size: 10))
                            .lineLimit(1)
                        Button { attachedImage = nil } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 9.5))
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Theme.goldSoft, in: Capsule())
                    .foregroundStyle(Theme.textPrimary)
                }

                Spacer()

                Text(adaptiveBudget ? "adaptive output" : "\(maxTokens) max tokens")
                    .font(.system(size: 9.5)).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Text(reasoning == "none" ? "reasoning off" : "reasoning \(reasoning)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textSecondary)

                Button {
                    showAdvanced.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help("Advanced inference settings")
                .popover(isPresented: $showAdvanced, arrowEdge: .bottom) {
                    advancedSettings
                }
            }

            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("Message \(model)…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft)
                    .font(.system(size: 13.5))
                    .scrollContentBackground(.hidden)
                    .focused($composerFocused)
                    .frame(height: composerHeight)
                    .padding(6)
                    .onKeyPress(.return, phases: .down) { press in
                        guard !press.modifiers.contains(.shift), sendOnEnter else { return .ignored }
                        send(conversation)
                        return .handled
                    }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(composerFocused ? Theme.gold.opacity(0.55) : Theme.separator,
                                  lineWidth: 1)
            )
            .background(
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { composerWidth = geometry.size.width }
                        .onChange(of: geometry.size.width) { _, width in composerWidth = width }
                }
            )

            HStack(spacing: 8) {
                Text(sendOnEnter ? "↩ send · ⇧↩ newline · ⌘↩ send · esc stop" : "⌘↩ send · ⇧↩ newline · esc stop")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if busy || active != nil {
                    Button("Stop") {
                        runtime.stopAll(in: conversation.id, store: store)
                    }
                    .buttonStyle(QuietButtonStyle())
                } else {
                    Button {
                        send(conversation)
                    } label: {
                        Label("Send", systemImage: "arrow.up")
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }

            HStack(spacing: 5) {
                Image(systemName: state.gatewayOn ? "bolt.horizontal.fill" : "tray.full")
                    .font(.system(size: 8.5))
                Text(state.gatewayOn
                     ? "Gateway streaming — scheduler-aware, model lease held."
                     : "Gateway off — replies run as queued jobs with visible wait reasons.")
                Spacer()
                if let status = state.status, let free = status.memory?.freePct {
                    Text("\(free)% memory free").monospacedDigit()
                }
            }
            .font(.system(size: 9))
            .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 11)
        .background(Theme.background)
    }

    private var composerHeight: CGFloat {
        let font = NSFont.systemFont(ofSize: 13.5)
        let usable = max(90, composerWidth - 34)
        let text = draft.isEmpty ? " " : draft
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: usable, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return min(180, max(52, ceil(rect.height) + 26))
    }

    private var advancedSettings: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Inference").font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text("Applies to the next send")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textSecondary)
            }

            Picker("Reasoning effort", selection: $reasoning) {
                Text("Off").tag("none")
                Text("Low").tag("low")
                Text("Medium").tag("medium")
            }
            .pickerStyle(.segmented)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Max output tokens").font(.system(size: 11.5))
                    Text("Queued jobs clamp this at 4096.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Stepper("\(maxTokens)", value: $maxTokens, in: 64...4096, step: 64)
                    .font(.system(size: 11.5)).monospacedDigit()
                    .disabled(adaptiveBudget)
            }

            Toggle("Adaptive output budget", isOn: $adaptiveBudget)
                .font(.system(size: 11.5))
                .help("Uses task complexity and remaining context. Turn off to use the manual token count.")

            Toggle("Return sends the message", isOn: $sendOnEnter)
                .font(.system(size: 11.5))
                .help("When off, use ⌘↩ to send and Return for a new line")

            Toggle("Auto-route each message", isOn: $autoRoute)
                .font(.system(size: 11.5))
                .help("Let the studio router choose the model from the task text")

            Divider()

            Picker("Vision model", selection: $prefs.prefs.defaultVisionModel) {
                ForEach(visionModels) { candidate in
                    Text(candidate.id).tag(candidate.id)
                }
            }
            .font(.system(size: 11))

            HStack(spacing: 6) {
                Image(systemName: state.gatewayOn ? "bolt.fill" : "tray.full")
                    .foregroundStyle(Theme.gold)
                Text(state.gatewayOn ? "Streaming through the gateway" : "Queued job mode")
                    .font(.system(size: 10.5))
                Spacer()
            }

            HStack {
                Button("Save as defaults") {
                    prefs.prefs.reasoning = reasoning
                    prefs.prefs.maxTokens = maxTokens
                    prefs.prefs.defaultChatModel = model
                    state.toast = "Chat defaults saved"
                }
                .buttonStyle(QuietButtonStyle())
                Spacer()
                Button("Model settings") { state.workspace = .settings }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))
            }
        }
        .padding(14)
        .frame(width: 336)
    }

    // MARK: Inspector

    private var modelInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Model").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button { withAnimation { showInspector = false } } label: {
                        Image(systemName: "xmark").font(.system(size: 9.5))
                    }
                    .buttonStyle(.borderless)
                    .help("Hide model inspector")
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(model).font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(state.gatewayOn ? "Gateway streaming" : "Queued job mode")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                }

                if let info = state.models.first(where: { $0.id == model }) {
                    VStack(alignment: .leading, spacing: 5) {
                        inspectorRow("State", info.state ?? "unknown")
                        inspectorRow("Type", info.type ?? "—")
                        inspectorRow("Arch", info.arch ?? "—")
                        inspectorRow("Quant", info.quantization ?? "—")
                        inspectorRow("Context", info.maxContext.map { "\($0)" } ?? "—")
                    }
                } else {
                    Text("This model is not in the current catalog.")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }

                Divider()

                if let memory = state.status?.memory {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Memory").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        inspectorRow("Free", "\(memory.freePct ?? 0)%")
                        inspectorRow("Headroom", memory.headroomMb.map { "\($0) MB" } ?? "—")
                        inspectorRow("Admission", memory.admissionMb.map { "\($0) MB" } ?? "—")
                        inspectorRow("Pressure", memory.pressure ?? "—")
                        if let recommendation = memory.recommendation, !recommendation.isEmpty {
                            Text(recommendation)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let activeJob = state.jobs.first(where: { $0.model == model && !$0.isTerminal }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Active job").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text(activeJob.id).font(.system(size: 10)).monospacedDigit()
                            .textSelection(.enabled)
                        Text(activeJob.state ?? "—")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.stateColor(activeJob.state))
                        if let reason = activeJob.waitReason, !reason.isEmpty {
                            Text(reason).font(.system(size: 9.5))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                HStack(spacing: 7) {
                    Button("Load") { Task { await state.quickLoad(model) } }
                        .buttonStyle(QuietButtonStyle())
                        .controlSize(.small)
                    Button("Unload") { Task { await state.unload(model) } }
                        .buttonStyle(QuietButtonStyle())
                        .controlSize(.small)
                }

                Button("Open Live Models") { state.workspace = .liveModels }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Next send").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    inspectorRow("Reasoning", reasoning)
                    inspectorRow("Max tokens", "\(maxTokens)")
                    inspectorRow("Auto-route", autoRoute ? "on" : "off")
                    inspectorRow("Waiting jobs", "\(state.waitingJobs.count)")
                }
            }
            .padding(13)
        }
        .background(Theme.surface)
    }

    private func inspectorRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 68, alignment: .leading)
            Text(value)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Actions

    /// Hidden native acceptance harness. It uses the same view, store and
    /// runtime as a user send, but can be launched without UI automation so
    /// real assistant messages are rendered and captured. Normal launches are
    /// untouched.
    private func runAcceptanceIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        let stream = args.contains("--chat-acceptance-stream")
        let queued = args.contains("--chat-acceptance")
        let memory = args.contains("--chat-memory-acceptance")
        let tool = args.contains("--chat-tool-acceptance")
        let rag = args.contains("--chat-rag-acceptance")
        let isolation = args.contains("--chat-isolation-acceptance")
        let streamHistory = args.contains("--chat-stream-history-acceptance")
        let createImage = args.contains("--chat-create-acceptance")
        guard (stream || queued || memory || tool || rag || isolation || streamHistory || createImage),
              !acceptanceStarted else { return }
        acceptanceStarted = true
        model = "qwen3.8-9b-distill"
        Task {
            if memory {
                await runFocusedAcceptance(
                    mode: "memory", title: "Acceptance 1.1.2 — context memory",
                    prompts: ["My favorite number is 47. Remember it for later.",
                              "What is my favorite number? Reply with the number only."],
                    verify: { messages in messages.last?.content.contains("47") == true })
            } else if tool {
                await runFocusedAcceptance(
                    mode: "calculator", title: "Acceptance 1.1.2 — calculator tool",
                    prompts: ["Use the calculator tool to compute 17*23+9. Reply with the number only."],
                    verify: { messages in
                        messages.last?.toolName == "calculator" && messages.last?.content.contains("400") == true
                    })
            } else if rag {
                await runFocusedAcceptance(
                    mode: "rag", title: "Acceptance 1.1.2 — knowledge tool 3",
                    prompts: ["According to my local knowledge notes, what port does the dashboard run on? Cite the source."],
                    verify: { messages in
                        messages.last?.toolName == "knowledge_search"
                            && !(messages.last?.toolCitations?.isEmpty ?? true)
                    })
            } else if isolation {
                await runFocusedAcceptance(
                    mode: "isolation", title: "Acceptance 1.1.2 — isolation",
                    prompts: ["What is my favorite number? If you do not know, reply exactly UNKNOWN."],
                    verify: { messages in
                        messages.last?.content.lowercased().contains("47") == false
                    })
            } else if createImage {
                await runFocusedAcceptance(
                    mode: "create_image", title: "Acceptance 1.2.0 — creative image",
                    prompts: ["Generate an image of a single brass key on white paper, 512x512."],
                    verify: { messages in
                        messages.last?.artifactType?.hasPrefix("image/") == true
                            && !(messages.last?.artifactPath ?? "").isEmpty
                    })
            } else if streamHistory {
                await runFocusedAcceptance(
                    mode: "stream_history", title: "Acceptance 1.1.2 — streaming history",
                    prompts: ["My favorite number is 47. Remember it for later.",
                              "What is my favorite number? Reply with the number only."],
                    requireGateway: true,
                    verify: { messages in messages.last?.content.contains("47") == true })
            } else {
                await runChatAcceptance(stream: stream)
            }
        }
    }

    private func runFocusedAcceptance(mode: String, title: String, prompts: [String],
                                      requireGateway: Bool = false,
                                      verify: ([StoredMessage]) -> Bool) async {
        var marker: [String: Any] = [
            "mode": mode,
            "started_at": ISO8601DateFormatter().string(from: Date()),
        ]
        if requireGateway {
            for _ in 0..<30 where !state.gatewayOn {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        if requireGateway && !state.gatewayOn {
            marker["status"] = "deferred"
            marker["reason"] = "gateway is not running"
            writeAcceptance(marker, name: mode)
            return
        }
        if let existing = store.conversations.first(where: { $0.title == title }) {
            let assistants = existing.messages.filter { $0.role == "assistant" }
            if assistants.count >= prompts.count {
                store.selectedID = existing.id
                marker["status"] = "already_present"
                marker["conversation"] = existing.id.uuidString
                marker["messages"] = assistants.map(acceptanceMessage)
                marker["verified"] = verify(assistants)
                writeAcceptance(marker, name: mode)
                return
            }
        }
        let conversationID: UUID
        if let existing = store.conversations.first(where: { $0.title == title }) {
            conversationID = existing.id
        } else {
            conversationID = store.newConversation(model: model)
            store.rename(conversationID, to: title)
        }
        var results: [StoredMessage] = []
        for prompt in prompts {
            guard let message = await acceptanceSend(prompt, to: conversationID) else {
                marker["status"] = "failed"
                marker["reason"] = "send did not create an assistant message"
                writeAcceptance(marker, name: mode)
                return
            }
            results.append(message)
            if message.phase != .completed || !message.hasVisibleText {
                marker["status"] = "not_completed"
                marker["messages"] = results.map(acceptanceMessage)
                writeAcceptance(marker, name: mode)
                return
            }
        }
        marker["status"] = verify(results) ? "passed" : "verification_failed"
        marker["conversation"] = conversationID.uuidString
        marker["messages"] = results.map(acceptanceMessage)
        writeAcceptance(marker, name: mode)
    }

    private func writeAcceptance(_ marker: [String: Any], name: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: marker,
                                                     options: [.prettyPrinted, .sortedKeys]) else { return }
        let url = URL(fileURLWithPath: "/tmp/ai-studio-chat-acceptance-\(name).json")
        try? data.write(to: url, options: .atomic)
    }

    private func runChatAcceptance(stream: Bool) async {
        let started = Date()
        let title = stream ? "Acceptance 1.1.1 — streaming" : "Acceptance 1.1.1 — queued"
        var marker: [String: Any] = [
            "mode": stream ? "gateway_stream" : "queued_job",
            "started_at": ISO8601DateFormatter().string(from: started),
        ]
        if stream {
            for _ in 0..<30 where !state.gatewayOn {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        guard stream ? state.gatewayOn : true else {
            marker["status"] = "deferred"
            marker["reason"] = "gateway is not running"
            writeAcceptance(marker)
            return
        }

        if let existing = store.conversations.first(where: { $0.title == title }) {
            let completed = existing.messages.filter {
                $0.role == "assistant" && $0.phase == .completed && $0.hasVisibleText
            }.count
            if completed >= (stream ? 1 : 2) {
                store.selectedID = existing.id
                marker["status"] = "already_present"
                marker["conversation"] = existing.id.uuidString
                marker["messages"] = existing.messages.map(acceptanceMessage)
                writeAcceptance(marker)
                return
            }
        }

        let conversationID: UUID
        if let existing = store.conversations.first(where: { $0.title == title }) {
            conversationID = existing.id
        } else {
            conversationID = store.newConversation(model: model)
            store.rename(conversationID, to: title)
        }

        let prompts = stream
            ? ["Reply with exactly: STREAM_OK"]
            : ["Hi. Reply with a short greeting.", "What is your name?"]
        var results: [[String: Any]] = []

        for prompt in prompts {
            guard let message = await acceptanceSend(prompt, to: conversationID) else {
                marker["status"] = "failed"
                marker["reason"] = "send did not create an assistant message"
                marker["messages"] = results
                writeAcceptance(marker)
                return
            }
            results.append(acceptanceMessage(message))
            if message.phase != .completed || !message.hasVisibleText {
                marker["status"] = message.phase == .completed ? "empty" : "not_completed"
                marker["conversation"] = conversationID.uuidString
                marker["messages"] = results
                marker["elapsed_s"] = Int(Date().timeIntervalSince(started))
                writeAcceptance(marker)
                return
            }
        }

        marker["status"] = "passed"
        marker["conversation"] = conversationID.uuidString
        marker["messages"] = results
        marker["elapsed_s"] = Int(Date().timeIntervalSince(started))
        writeAcceptance(marker)
    }

    private func acceptanceSend(_ text: String, to conversationID: UUID) async -> StoredMessage? {
        guard let conversation = store.conversations.first(where: { $0.id == conversationID }) else {
            return nil
        }
        draft = text
        send(conversation)
        guard let assistantID = store.conversations
            .first(where: { $0.id == conversationID })?
            .messages.last(where: { $0.role == "assistant" })?.id else { return nil }

        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            if let message = store.conversations
                .first(where: { $0.id == conversationID })?
                .messages.first(where: { $0.id == assistantID }),
               let phase = message.phase, !phase.isActive {
                return message
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        return store.conversations
            .first(where: { $0.id == conversationID })?
            .messages.first(where: { $0.id == assistantID })
    }

    private func acceptanceMessage(_ message: StoredMessage) -> [String: Any] {
        [
            "role": message.role,
            "status": message.status ?? "none",
            "content": String(message.content.prefix(400)),
            "job_id": message.jobID ?? "",
            "model": message.model ?? "",
            "prompt_tokens": message.promptTokens ?? 0,
            "completion_tokens": message.completionTokens ?? 0,
            "duration_ms": message.durationMs ?? 0,
            "error": message.error ?? "",
        ]
    }

    private func writeAcceptance(_ marker: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: marker,
                                                     options: [.prettyPrinted, .sortedKeys]) else { return }
        let url = URL(fileURLWithPath: "/tmp/ai-studio-chat-acceptance.json")
        try? data.write(to: url, options: .atomic)
    }

    private func send(_ conversation: Conversation) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !runtime.isBusy(conversationID: conversation.id) else { return }

        let image = attachedImage
        let userMessage = StoredMessage(role: "user", content: text, imagePath: image?.path)
        store.append(userMessage, to: conversation.id)
        guard let assistantID = store.beginAssistant(conversationID: conversation.id, model: model) else { return }

        draft = ""
        attachedImage = nil

        runtime.reserve(conversationID: conversation.id, assistantMessageID: assistantID,
                        userMessageID: userMessage.id, model: model)

        Task {
            await dispatch(
                text: text,
                imagePath: image?.path,
                initialModel: model,
                conversationID: conversation.id,
                assistantMessageID: assistantID,
                userMessageID: userMessage.id
            )
        }
    }

    private func dispatch(text: String, imagePath: String?, initialModel: String,
                          conversationID: UUID, assistantMessageID: UUID,
                          userMessageID: UUID) async {
        var chosen = initialModel.isEmpty ? prefs.prefs.defaultChatModel : initialModel

        if autoRoute {
            do {
                let decision = try await APIClient.shared.route(task: text)
                if let routed = decision.model {
                    chosen = routed
                    let fallback = (decision.fallback ?? false) ? " (fallback)" : ""
                    let reason = decision.reason ?? "no reason provided"
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
                        message.routeNote = "Routed to \(routed)\(fallback): \(reason)"
                        message.model = routed
                    }
                }
            } catch {
                store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
                    message.routeNote = "Auto-route unavailable: \(error.localizedDescription)"
                }
            }
        } else {
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
                message.model = chosen
            }
        }

        if let imagePath {
            guard FileManager.default.fileExists(atPath: imagePath) else {
                runtime.failLocally(store: store, conversationID: conversationID,
                                    assistantMessageID: assistantMessageID,
                                    message: "The attached image is no longer available on disk.")
                return
            }
            let staged = (try? copyToAttachments(URL(fileURLWithPath: imagePath))) ?? imagePath
            let visionModel = prefs.prefs.defaultVisionModel
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
                message.model = visionModel
            }
            runtime.startQueued(
                store: store,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                spec: .vision(VisionPayload(image: staged, prompt: text)),
                model: visionModel
            )
            return
        }

        let calcExpression = Self.arithmeticExpression(in: text)
        let toolSelection = ChatToolRegistry.select(for: text)
        let useTools = !toolSelection.specs.isEmpty
        // Explicit tool requests must reach the tool loop; ordinary arithmetic
        // still uses the deterministic pre-computation path with no extra round.
        let deterministicCalc = useTools ? nil : calcExpression
        let modelContext = min(profile.contextLimit,
                               state.models.first(where: { $0.id == chosen })?.maxContext ?? 8192)
        let conversation = store.conversations.first(where: { $0.id == conversationID })
        let basePlan = ChatContextAssembler.plan(
            conversation: conversation ?? Conversation(title: "", model: chosen),
            currentUserMessageID: userMessageID,
            modelContext: modelContext,
            maxOutputTokens: maxTokens,
            toolSchemaTokens: toolSelection.schemaTokenEstimate)
        let effectiveMaxTokens = adaptiveBudget
            ? adaptiveOutputBudget(text: text, plan: basePlan,
                                   toolSchemaTokens: toolSelection.schemaTokenEstimate)
            : maxTokens
        let plan = effectiveMaxTokens == maxTokens ? basePlan : ChatContextAssembler.plan(
            conversation: conversation ?? Conversation(title: "", model: chosen),
            currentUserMessageID: userMessageID,
            modelContext: modelContext,
            maxOutputTokens: effectiveMaxTokens,
            toolSchemaTokens: toolSelection.schemaTokenEstimate)
        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
            message.contextTokens = plan.estimatedTokens
            message.contextDropped = plan.droppedMessages
            message.contextSource = plan.measurement
            message.detail = "Output budget \(effectiveMaxTokens) tokens"
        }

        if state.gatewayOn, !useTools {
            runtime.startStream(
                store: store,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                text: text,
                messages: plan.messages,
                model: chosen,
                maxTokens: effectiveMaxTokens,
                reasoning: reasoning
            )
        } else {
            let payload = ChatPayload(
                messages: plan.messages,
                max_tokens: effectiveMaxTokens,
                reasoning_effort: reasoning,
                calc_expr: deterministicCalc,
                tools: useTools ? toolSelection.specs : nil,
                tool_choice: useTools ? "auto" : nil,
                context_tokens: plan.estimatedTokens,
                context_dropped: plan.droppedMessages,
                context_source: plan.measurement
            )
            runtime.startQueued(
                store: store,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                spec: .chat(payload),
                model: chosen
            )
        }
    }

    private func retry(_ message: StoredMessage, conversation: Conversation) {
        guard !runtime.isBusy(conversationID: conversation.id),
              let index = conversation.messages.firstIndex(where: { $0.id == message.id }),
              let userMessage = conversation.messages[..<index].last(where: { $0.role == "user" })
        else { return }

        store.updateMessage(conversationID: conversation.id, messageID: message.id) { stored in
            stored.content = ""
            stored.status = ChatPhase.preparing.persistedStatus
            stored.detail = nil
            stored.error = nil
            stored.jobID = nil
            stored.routeNote = nil
            stored.reasoning = nil
            stored.finishReason = nil
            stored.promptTokens = nil
            stored.completionTokens = nil
            stored.reasoningTokens = nil
            stored.durationMs = nil
            stored.toolCalls = nil
        }

        let chosenModel = message.model ?? conversation.model
        runtime.reserve(conversationID: conversation.id, assistantMessageID: message.id,
                        userMessageID: userMessage.id, model: chosenModel)
        Task {
            await dispatch(
                text: userMessage.content,
                imagePath: userMessage.imagePath,
                initialModel: chosenModel,
                conversationID: conversation.id,
                assistantMessageID: message.id,
                userMessageID: userMessage.id
            )
        }
    }

    private func stop(_ message: StoredMessage, conversation: Conversation) {
        runtime.stop(assistantMessageID: message.id, store: store, conversationID: conversation.id)
    }

    private func newChat() {
        _ = store.newConversation(model: model)
        draft = ""
        attachedImage = nil
        composerFocused = true
    }

    private func viewJob(_ id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
        state.workspace = .jobs
        state.toast = "Job \(id) copied — select it in Jobs"
    }

    private func deleteConversation(_ conversation: Conversation) {
        runtime.stopAll(in: conversation.id, store: store)
        store.delete(conversation.id)
    }

    private func copyTranscript(_ conversation: Conversation) {
        let transcript = conversation.messages.map { message in
            let role = message.role == "user" ? "You" : "Assistant"
            return "\(role)\n\(message.content)"
        }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(transcript, forType: .string)
        state.toast = "Transcript copied"
    }

    private func rename(_ conversation: Conversation) {
        let alert = NSAlert()
        alert.messageText = "Rename conversation"
        let field = NSTextField(string: conversation.title)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            store.rename(conversation.id, to: field.stringValue)
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { attachedImage = panel.url }
    }

    private func copyToAttachments(_ url: URL) throws -> String {
        let dir = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/candidate/outputs/attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination.path
    }

    /// Detects a bare arithmetic expression so the verified calculator can run first.
    static func arithmeticExpression(in text: String) -> String? {
        guard let range = text.range(of: #"-?\d[\d\s.+\-*/^%()]*[\d)]"#, options: .regularExpression) else {
            return nil
        }
        let candidate = String(text[range])
        guard candidate.range(of: #"[+\-*/^%]"#, options: .regularExpression) != nil else { return nil }
        return candidate.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Derived data

    private var chatModels: [StudioModel] {
        state.models.filter { $0.type == nil || $0.type == "llm" || $0.type == "vlm" }
    }

    private var visionModels: [StudioModel] {
        let models = state.models.filter { $0.type == "vlm" }
        return models.isEmpty ? state.models : models
    }

    private var filteredConversations: [Conversation] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches: [Conversation]
        if query.isEmpty {
            matches = store.conversations
        } else {
            matches = store.conversations.filter { conversation in
                if conversation.title.localizedCaseInsensitiveContains(query) { return true }
                return conversation.messages.contains {
                    $0.content.localizedCaseInsensitiveContains(query)
                }
            }
        }
        return matches.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func previewText(_ conversation: Conversation) -> String {
        guard let message = conversation.messages.last(where: { !$0.content.isEmpty }) else {
            return "No messages yet"
        }
        let prefix = message.role == "user" ? "You: " : ""
        let content = message.content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + String(content.prefix(64))
    }

    private func readiness(for modelID: String) -> (text: String, tone: Color, detail: String) {
        if case .offline(let message) = state.connection {
            return ("Backend offline", Theme.failure, message)
        }
        if case .connecting = state.connection {
            return ("Connecting", Theme.warning, "Contacting the studio backend")
        }
        if let job = state.jobs.first(where: { $0.model == modelID && !$0.isTerminal }) {
            let phase = ChatPhase.live(for: job)
            let reason = job.waitReason?.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = (reason?.isEmpty == false) ? " · \(reason!)" : ""
            return (phase.label + suffix, Theme.stateColor(job.state), reason ?? "Job \(job.id)")
        }
        if let loaded = state.status?.modelsLoaded?.first(where: { $0.id == modelID }) {
            return ("Model loaded", Theme.success, loaded.state ?? "Resident in memory")
        }
        if let info = state.models.first(where: { $0.id == modelID }), info.state == "loading" {
            return ("Loading model", Theme.warning, "The scheduler is loading \(modelID)")
        }
        let free = state.status?.memory?.freePct
        let detail = free.map { "\($0)% memory free; the scheduler admits on demand" }
            ?? "The scheduler admits the model on demand"
        return ("Loads on demand", Theme.textSecondary, detail)
    }
}

// MARK: - Assistant message

struct ChatAssistantMessageView: View {
    let message: StoredMessage
    let activity: ChatActivity?
    let fallbackModel: String
    var onStop: () -> Void
    var onRetry: () -> Void
    var onViewJob: (String) -> Void
    var onOpenSettings: () -> Void

    @State private var showDetails = false
    @State private var copied = false

    private var phase: ChatPhase? {
        activity?.phase ?? message.phase
    }

    private var isActive: Bool {
        activity?.isActive == true
    }

    private var hasText: Bool {
        message.hasVisibleText
    }

    private var detailText: String? {
        if let reason = activity?.waitReason, !reason.isEmpty { return reason }
        if let detail = message.detail, !detail.isEmpty { return detail }
        return nil
    }

    private var failureText: String? {
        if let error = message.error, !error.isEmpty { return error }
        if let detail = message.detail, !detail.isEmpty { return detail }
        return nil
    }

    private var isFailurePhase: Bool {
        switch phase {
        case .cancelled, .failed, .noVisibleResponse, .incomplete, .interrupted, .timedOut:
            return true
        default:
            return false
        }
    }

    private var isStaleActivePhase: Bool {
        phase?.isActive == true && !isActive
    }

    private var tone: Color {
        switch phase {
        case .cancelled, .incomplete, .interrupted, .noVisibleResponse, .timedOut:
            return Theme.warning
        default:
            return Theme.failure
        }
    }

    private var failureSymbol: String {
        switch phase {
        case .cancelled: return "stop.circle.fill"
        case .incomplete: return "text.badge.exclamationmark"
        case .interrupted: return "bolt.slash.fill"
        case .noVisibleResponse: return "questionmark.bubble.fill"
        case .timedOut: return "clock.badge.exclamationmark"
        default: return "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.brandGradient)
                    .frame(width: 26, height: 26)
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Text("Assistant")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(message.model ?? fallbackModel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if phase == .completed && hasText && message.finishReason?.lowercased() != "length" {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.success)
                            .help("Validated assistant text received")
                    }
                    Spacer(minLength: 4)
                    if hasText {
                        Button {
                            copyToPasteboard(message.content)
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(copied ? Theme.success : Theme.textSecondary)
                        .help("Copy the reply")
                    }
                }

                if let tool = message.toolName, !tool.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "wrench.and.screwdriver")
                        Text(tool)
                        if let status = message.toolStatus {
                            Text("· \(status)")
                        }
                        if let count = message.toolCitations?.count, count > 0 {
                            Text("· \(count) citation\(count == 1 ? "" : "s")")
                        }
                    }
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(message.toolStatus == "completed" ? Theme.success : Theme.textSecondary)
                }

                if let route = message.routeNote, !route.isEmpty {
                    Label(route, systemImage: "arrow.triangle.branch")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }

                if isActive {
                    activeStatusRow
                }

                if hasText {
                    if isActive {
                        Text(message.content)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ChatMarkdownView(text: message.content)
                    }
                }

                if let reasoning = message.reasoning, !reasoning.isEmpty {
                    DisclosureGroup {
                        Text(reasoning)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    } label: {
                        Label("Reasoning", systemImage: "brain")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .disclosureGroupStyle(.automatic)
                }

                if isFailurePhase, let phase {
                    failureCard(phase)
                } else if isStaleActivePhase, let phase {
                    staleCard(phase)
                }

                if !isActive && hasText {
                    footer
                }

                if let path = message.artifactPath, !path.isEmpty {
                    if message.artifactType?.hasPrefix("image/") == true {
                        AsyncImageFile(url: URL(fileURLWithPath: path), maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else if message.artifactType?.hasPrefix("audio/") == true {
                        AudioPlayerView(url: URL(fileURLWithPath: path))
                    }
                    HStack(spacing: 7) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                        Text(path).font(.system(size: 9.5))
                            .foregroundStyle(Theme.textSecondary).lineLimit(1)
                        Spacer(minLength: 6)
                        Button("Open") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: path))
                        }.buttonStyle(.borderless).font(.system(size: 10.5))
                    }
                }

                if hasDetails {
                    detailsDisclosure
                }
            }

            Spacer(minLength: 26)
        }
    }

    private var activeStatusRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 1) {
                Text(phase?.label ?? "Working")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if let detailText {
                    Text(detailText)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if let jobID = message.jobID, !jobID.isEmpty {
                Text("job \(jobID)")
                    .font(.system(size: 9)).monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
            }
            Button("Stop", action: onStop)
                .buttonStyle(QuietButtonStyle())
                .controlSize(.small)
        }
        .padding(9)
        .background(Theme.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.separator, lineWidth: 0.8))
    }

    private func failureCard(_ phase: ChatPhase) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: failureSymbol)
                .font(.system(size: 12))
                .foregroundStyle(tone)
            VStack(alignment: .leading, spacing: 6) {
                Text(phase.label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if let failureText {
                    Text(failureText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 9) {
                    Button("Retry", action: onRetry)
                        .buttonStyle(QuietButtonStyle()).controlSize(.small)
                    if let jobID = message.jobID, !jobID.isEmpty {
                        Button("View job") { onViewJob(jobID) }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10.5))
                    }
                    if failureText != nil {
                        Button("Copy error") { copyToPasteboard(failureText ?? "") }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10.5))
                    }
                    Button("Model settings", action: onOpenSettings)
                        .buttonStyle(.borderless)
                        .font(.system(size: 10.5))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(tone.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tone.opacity(0.26), lineWidth: 0.8))
    }

    private func staleCard(_ phase: ChatPhase) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 12))
                .foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 5) {
                Text("Not tracking this reply")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("The app stopped tracking this run (it was last in \(phase.label)). Use Retry to send it again, or inspect the job in Jobs.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 9) {
                    Button("Retry", action: onRetry)
                        .buttonStyle(QuietButtonStyle()).controlSize(.small)
                    if let jobID = message.jobID, !jobID.isEmpty {
                        Button("View job") { onViewJob(jobID) }
                            .buttonStyle(.borderless).font(.system(size: 10.5))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Theme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.warning.opacity(0.26), lineWidth: 0.8))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let model = message.model, !model.isEmpty {
                Text(model)
            }
            if let completion = message.completionTokens {
                Text("\(completion) out").monospacedDigit()
            } else if hasText {
                Text("\(message.content.count) chars").monospacedDigit()
            }
            if let duration = message.durationMs {
                Text(durationLabel(duration)).monospacedDigit()
            }
            if let finish = message.finishReason, !finish.isEmpty {
                Text(finish)
            }
            Spacer(minLength: 4)
            Button("Regenerate", action: onRetry)
                .buttonStyle(.borderless)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.textSecondary)
    }

    private var hasDetails: Bool {
        message.jobID != nil
            || message.promptTokens != nil
            || message.completionTokens != nil
            || message.reasoningTokens != nil
            || message.durationMs != nil
            || message.finishReason != nil
            || message.detail != nil
            || message.error != nil
            || (message.toolCalls?.isEmpty == false)
            || message.contextTokens != nil
            || message.inferenceCalls != nil
            || message.toolRounds != nil
            || message.toolName != nil
            || message.toolResult != nil
    }

    private var detailsDisclosure: some View {
        DisclosureGroup(isExpanded: $showDetails) {
            VStack(alignment: .leading, spacing: 4) {
                if let jobID = message.jobID, !jobID.isEmpty {
                    detailRow("Job", jobID)
                }
                if let phase {
                    detailRow("Phase", phase.label)
                }
                detailRow("Model", message.model ?? fallbackModel)
                if let finish = message.finishReason, !finish.isEmpty {
                    detailRow("Finish", finish)
                }
                if let prompt = message.promptTokens {
                    let usage = ["\(prompt) prompt",
                                 message.completionTokens.map { "\($0) completion" },
                                 (message.reasoningTokens ?? 0) > 0 ? "\(message.reasoningTokens ?? 0) reasoning" : nil]
                        .compactMap { $0 }.joined(separator: " · ")
                    detailRow("Tokens", usage)
                }
                if let duration = message.durationMs {
                    detailRow("Duration", durationLabel(duration))
                }
                if let tokens = message.contextTokens {
                    let dropped = message.contextDropped ?? 0
                    detailRow("Context", "\(tokens) estimated tokens" + (dropped > 0 ? " · \(dropped) older messages omitted" : ""))
                }
                if let calls = message.inferenceCalls {
                    detailRow("Inference calls", "\(calls)")
                }
                if let rounds = message.toolRounds, rounds > 0 {
                    detailRow("Tool rounds", "\(rounds)")
                }
                if let tool = message.toolName, !tool.isEmpty {
                    detailRow("Tool", tool)
                }
                if let status = message.toolStatus, !status.isEmpty {
                    detailRow("Tool status", status)
                }
                if let toolMs = message.toolDurationMs {
                    detailRow("Tool time", durationLabel(toolMs))
                }
                if let result = message.toolResult, !result.isEmpty {
                    detailRow("Tool result", String(result.prefix(700)))
                }
                if let cites = message.toolCitations, !cites.isEmpty {
                    detailRow("Citations", cites.joined(separator: "\n"))
                }
                if let detail = message.detail, !detail.isEmpty {
                    detailRow("Detail", detail)
                }
                if let calls = message.toolCalls, !calls.isEmpty {
                    detailRow("Tool calls", calls.joined(separator: "\n"))
                }
                detailRow("Chars", "\(message.content.count)")
                detailRow("Message", message.id.uuidString)
            }
            .padding(.top, 5)
        } label: {
            Text("Details")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textPrimary.opacity(0.78))
        }
        .disclosureGroupStyle(.automatic)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func durationLabel(_ milliseconds: Int) -> String {
        if milliseconds < 1_000 { return "\(milliseconds) ms" }
        return String(format: "%.1f s", Double(milliseconds) / 1_000)
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            copied = false
        }
    }
}

// MARK: - Markdown

struct ChatMarkdownView: View {
    let text: String

    private enum Block {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullet(String)
        case ordered(Int, String)
        case code(language: String?, code: String)
        case quote(String)
        case rule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block {
        case .heading(let level, let content):
            inline(content)
                .font(.system(size: level <= 2 ? 17 : 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let content):
            inline(content)
                .font(.system(size: 14))
                .lineSpacing(4)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let content):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•").font(.system(size: 14)).foregroundStyle(Theme.gold)
                inline(content)
                    .font(.system(size: 14))
                    .lineSpacing(2)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)
        case .ordered(let number, let content):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(number).")
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Theme.gold)
                inline(content)
                    .font(.system(size: 14))
                    .lineSpacing(2)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)
        case .code(let language, let code):
            ChatCodeBlockView(language: language, code: code)
        case .quote(let content):
            HStack(alignment: .top, spacing: 8) {
                Rectangle().fill(Theme.gold.opacity(0.55)).frame(width: 2)
                inline(content)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 1)
        case .rule:
            Divider()
        }
    }

    private func inline(_ string: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: string,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(string)
    }

    private static func parse(_ raw: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        var index = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: " ")))
            paragraph.removeAll()
        }

        while index < lines.count {
            let rawLine = lines[index]
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                flushParagraph()
                let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        index += 1
                        break
                    }
                    code.append(candidate)
                    index += 1
                }
                blocks.append(.code(language: language.isEmpty ? nil : language,
                                    code: code.joined(separator: "\n")))
                continue
            }

            if line.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if let heading = headingParts(line) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if ["---", "***", "___"].contains(line) {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            if line.hasPrefix("> ") || line == ">" {
                flushParagraph()
                let content = line == ">" ? "" : String(line.dropFirst(2))
                blocks.append(.quote(content.trimmingCharacters(in: .whitespaces)))
                index += 1
                continue
            }

            if let bullet = bulletContent(line) {
                flushParagraph()
                blocks.append(.bullet(bullet))
                index += 1
                continue
            }

            if let ordered = orderedContent(line) {
                flushParagraph()
                blocks.append(.ordered(ordered.number, ordered.text))
                index += 1
                continue
            }

            paragraph.append(rawLine)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func headingParts(_ line: String) -> (level: Int, text: String)? {
        var level = 0
        var index = line.startIndex
        while index < line.endIndex, line[index] == "#" {
            level += 1
            index = line.index(after: index)
        }
        guard (1...6).contains(level), index < line.endIndex, line[index] == " " else { return nil }
        let title = line[line.index(after: index)...].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (level, title)
    }

    private static func bulletContent(_ line: String) -> String? {
        for prefix in ["- ", "* ", "+ "] where line.hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func orderedContent(_ line: String) -> (number: Int, text: String)? {
        var digits = ""
        var index = line.startIndex
        while index < line.endIndex, line[index].isNumber {
            digits.append(line[index])
            index = line.index(after: index)
        }
        guard !digits.isEmpty, let number = Int(digits), index < line.endIndex else { return nil }
        let separator = line[index]
        guard separator == "." || separator == ")" else { return nil }
        let after = line.index(after: index)
        guard after < line.endIndex, line[after].isWhitespace else { return nil }
        let content = line[after...].trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : (number, content)
    }
}

struct ChatCodeBlockView: View {
    let language: String?
    let code: String

    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(language?.uppercased() ?? "CODE")
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 9))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(copied ? Theme.success : Theme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code.isEmpty ? " " : code)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.separator, lineWidth: 0.8))
    }
}

// MARK: - Scroll preferences

private struct ChatBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ChatViewportKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

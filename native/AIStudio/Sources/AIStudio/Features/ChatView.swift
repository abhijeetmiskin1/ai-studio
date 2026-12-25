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
        case .fast: return 16_384
        case .freedom: return 24_576
        case .expert: return 32_768
        }
    }

    var maxBudget: Int {
        switch self {
        case .fast: return 65_536
        case .freedom: return 98_304
        case .expert: return 131_072
        }
    }

    var contextLimit: Int {
        switch self {
        case .fast, .freedom: return 262_144
        case .expert: return 262_144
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
        let available = max(512, effectiveContext - planTokens - toolSchemaTokens - 384)
        let upper = min(maxBudget, available)
        let lower = min(baseTokens, upper)
        let lowerText = text.lowercased()
        let complex = text.count > 300 || ["write", "explain", "analy", "detail", "essay",
                                           "refactor", "debug", "step-by-step", "compare",
                                           "design", "architect", "plan", "list", "guide",
                                           "implement", "code", "complete", "full"]
            .contains(where: { lowerText.contains($0) })
        let desired: Int
        if complex {
            desired = maxBudget
        } else if text.count > 120 {
            desired = (baseTokens + maxBudget) / 2
        } else {
            desired = baseTokens
        }
        return max(256, min(upper, max(lower, desired)))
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

    /// Updates a user message in place and removes all subsequent messages so
    /// the conversation cleanly branches from the edited prompt.
    func editUserMessage(conversationID: UUID, messageID: UUID, newContent: String) {
        guard let cIdx = conversations.firstIndex(where: { $0.id == conversationID }),
              let mIdx = conversations[cIdx].messages.firstIndex(where: { $0.id == messageID }),
              conversations[cIdx].messages[mIdx].role == "user"
        else { return }
        var conversation = conversations[cIdx]
        conversation.messages[mIdx].content = newContent
        conversation.messages[mIdx].updatedAt = Date()
        conversation.messages = Array(conversation.messages.prefix(mIdx + 1))
        if mIdx == 0 {
            let title = String(newContent.prefix(42))
            if !title.isEmpty { conversation.title = title }
        }
        conversation.updatedAt = Date()
        conversations[cIdx] = conversation
        save()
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
    @AppStorage("ai.studio.chat.sendOnEnter") private var sendOnEnter = true
    @AppStorage("ai.studio.chat.forceWebSearch") private var forceWebSearch = false

    @AppStorage("ai.studio.chat.profile") private var profileRaw = ChatProfile.fast.rawValue
    @State private var draft = ""
    @State private var model = "qwen3.8-9b-distill"
    @State private var reasoning = "none"
    @State private var maxTokens = 32_768
    @State private var adaptiveBudget = true
    @State private var autoRoute = false
    @State private var attachedImage: URL?
    @State private var showSearch = false
    @State private var search = ""
    @State private var showAdvanced = false
    @State private var showHostedChat = false
    @State private var showModelDownloads = false
    @State private var deleting: Conversation?
    @State private var composerWidth: CGFloat = 640
    @State private var scrollMetrics = ChatScrollMetrics()
    @State private var showScrollToBottom = false
    @State private var dragStartWidth: Double?
    @State private var acceptanceStarted = false
    @FocusState private var composerFocused: Bool
    @FocusState private var searchFocused: Bool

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
                                      toolSchemaTokens: Int, forModel targetModel: String? = nil) -> Int {
        let activeModel = targetModel ?? model
        let modelContext = chatModels.first(where: { $0.id == activeModel })?.maxContext
            ?? (state.isModelOptimized(activeModel) ? 262_144 : 131_072)
        return profile.outputBudget(text: text, planTokens: plan.estimatedTokens,
                                    toolSchemaTokens: toolSchemaTokens,
                                    modelContext: modelContext)
    }

    var body: some View {
        GeometryReader { geo in
            let maxAllowedSidebar = max(168.0, Double(geo.size.width) * 0.30)
            let effectiveSidebarWidth = min(maxAllowedSidebar, min(340.0, max(168.0, sidebarWidth)))
            let inspectorW: CGFloat = showInspector ? min(252, max(190, geo.size.width * 0.28)) : 0
            let chatWidth = max(240, geo.size.width - (showSidebar ? CGFloat(effectiveSidebarWidth) + 5 : 0) - (showInspector ? inspectorW + 1 : 0))
            HStack(spacing: 0) {
                if showSidebar {
                    conversationSidebar
                        .frame(width: CGFloat(effectiveSidebarWidth))
                        .clipped()
                    sidebarDivider
                }
                chatColumn(availableWidth: chatWidth)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                if showInspector {
                    inspectorDivider
                    modelInspector
                        .frame(width: inspectorW)
                        .clipped()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .background(Color.clear)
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
        .sheet(isPresented: $showModelDownloads) {
            VStack(spacing: 0) {
                HStack {
                    Label("Download Text & Chat Models", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button("Open Full Downloads Hub") {
                        showModelDownloads = false
                        state.workspace = .downloads
                    }
                    .buttonStyle(QuietButtonStyle())
                    Button("Done") { showModelDownloads = false }
                        .buttonStyle(GoldButtonStyle())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                Divider()
                ScrollView {
                    SectionModelDownloadCard(category: .llm, startExpanded: true) {
                        Task { await state.refresh(full: true) }
                    }
                    .padding(18)
                }
            }
            .frame(minWidth: 740, minHeight: 540)
            .background(Theme.background)
        }
    }

    private func prepare() {
        if let requested = state.pendingChatModel {
            model = requested
            let selected = ChatProfile.forModel(requested)
            profileRaw = selected.rawValue
            reasoning = selected.reasoning
            maxTokens = selected.maxTokens
            _ = store.newConversation(model: requested)
            state.pendingChatModel = nil
        } else if let conversation = store.selected, !conversation.model.isEmpty {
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

            Divider().opacity(0.6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groupedConversations, id: \.title) { section in
                        Text(section.title)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary.opacity(0.8))
                            .padding(.horizontal, 10)
                            .padding(.top, 10)
                            .padding(.bottom, 3)
                        ForEach(section.items) { conversation in
                            conversationRow(conversation)
                        }
                    }
                }
                .padding(.horizontal, 7)
                .padding(.bottom, 10)
            }

            Divider().opacity(0.6)
            HStack(spacing: 6) {
                Button {
                    newChat()
                } label: {
                    Label("New chat", systemImage: "square.and.pencil")
                        .font(.system(size: 11.5, weight: .medium))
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

    private var groupedConversations: [(title: String, items: [Conversation])] {
        let calendar = Calendar.current
        let now = Date()
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        var today: [Conversation] = []
        var yesterday: [Conversation] = []
        var week: [Conversation] = []
        var older: [Conversation] = []
        for conversation in filteredConversations {
            if calendar.isDateInToday(conversation.updatedAt) {
                today.append(conversation)
            } else if calendar.isDateInYesterday(conversation.updatedAt) {
                yesterday.append(conversation)
            } else if conversation.updatedAt >= weekAgo {
                week.append(conversation)
            } else {
                older.append(conversation)
            }
        }
        return [
            ("Today", today),
            ("Yesterday", yesterday),
            ("Previous 7 Days", week),
            ("Older", older),
        ].filter { !$0.items.isEmpty }
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        let selected = store.selectedID == conversation.id
        let active = runtime.hasActiveRun(in: conversation.id)
        return HStack(spacing: 7) {
            Text(conversation.title)
                .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Theme.textPrimary : Theme.textPrimary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if active {
                Circle().fill(Theme.gold).frame(width: 6, height: 6)
                    .help("A reply is in progress")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(selected ? Theme.sidebarSelection : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .help("\(conversation.messages.count) messages · \(conversation.model.isEmpty ? "no model" : conversation.model)")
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

    private func chatColumn(availableWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            if let conversation = store.selected {
                header(conversation, availableWidth: availableWidth)
                    .frame(height: 38)
                Divider().opacity(0.5)
                conversationScroll(conversation)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                composer(conversation, availableWidth: availableWidth)
            } else {
                VStack(spacing: 16) {
                    EmptyState(symbol: "bubble.left.and.bubble.right",
                               title: "No conversation",
                               message: "Create a chat to begin. Transcripts stay on this Mac.")
                    Button("New chat") { newChat() }.buttonStyle(GoldButtonStyle())
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private func header(_ conversation: Conversation, availableWidth: CGFloat) -> some View {
        let readiness = readiness(for: model)
        let compactHeader = availableWidth < 620
        let veryCompactHeader = availableWidth < 460
        return HStack(spacing: compactHeader ? 6 : 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showSidebar.toggle() }
            } label: {
                Image(systemName: showSidebar ? "sidebar.left" : "sidebar.right")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .help(showSidebar ? "Hide conversation sidebar" : "Show conversation sidebar")

            modelMenu(maxLabelWidth: veryCompactHeader ? 120 : (compactHeader ? 180 : 280))
                .layoutPriority(0)

            if !veryCompactHeader {
                Picker("Profile", selection: profileBinding) {
                    ForEach(ChatProfile.allCases) { item in
                        Text(item.title).tag(item.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: compactHeader ? 142 : 158)
                .fixedSize()
                .layoutPriority(1)
                .help("Fast (up to 65536 tok) · Freedom (up to 98304 tok) · Expert (up to 131072 tok)")
            }

            Spacer(minLength: 4)

            HStack(spacing: compactHeader ? 6 : 8) {
                if !compactHeader {
                    StatusPill(text: readiness.text, color: readiness.tone)
                        .lineLimit(1)
                        .fixedSize()
                        .help(readiness.detail)
                }

                if showSearch {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                        TextField("Search", text: $search)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .focused($searchFocused)
                            .frame(width: compactHeader ? 84 : 118)
                        Button {
                            if search.isEmpty {
                                withAnimation(.easeInOut(duration: 0.14)) { showSearch = false }
                                searchFocused = false
                            } else {
                                search = ""
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 9.5))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3.5)
                    .background(Theme.surfaceRaised, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.8))
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            showSearch = true
                            showSidebar = true
                        }
                        searchFocused = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("f", modifiers: .command)
                    .help("Search conversations (⌘F)")
                }

                Button { showModelDownloads = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                        if !compactHeader {
                            Text("Download Models")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                    }
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, compactHeader ? 5 : 8)
                    .padding(.vertical, 3.5)
                    .background(Theme.surfaceRaised, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.gold.opacity(0.45), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("Browse & download Text / Chat models by size range")

                Button { newChat() } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("n", modifiers: .command)
                .help("New chat (⌘N)")

                optionsMenu(conversation)
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
        }
        .padding(.horizontal, compactHeader ? 10 : 14)
        .padding(.vertical, 4)
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(Color.clear)
        .clipped()
    }

    private func modelMenu(maxLabelWidth: CGFloat) -> some View {
        let sortedModels = chatModels.sorted { lhs, rhs in
            let lOpt = state.isModelOptimized(lhs.id)
            let rOpt = state.isModelOptimized(rhs.id)
            if lOpt != rOpt { return lOpt }
            if lhs.isLoaded != rhs.isLoaded { return lhs.isLoaded }
            return lhs.id < rhs.id
        }
        return Menu {
            if sortedModels.isEmpty {
                Text("No chat models reported")
            } else {
                ForEach(sortedModels) { candidate in
                    Button {
                        model = candidate.id
                        let next = ChatProfile.forModel(candidate.id)
                        profileRaw = next.rawValue
                        reasoning = next.reasoning
                        maxTokens = next.maxTokens
                    } label: {
                        let isOpt = state.isModelOptimized(candidate.id)
                        let title = isOpt
                            ? "\(candidate.id) · optimized"
                            : (candidate.isLoaded ? "\(candidate.id) · loaded" : candidate.id)
                        if candidate.id == model {
                            Label(title, systemImage: "checkmark")
                        } else if isOpt {
                            Label(title, systemImage: "square.stack.3d.up.fill")
                        } else if candidate.isLoaded {
                            Label(title, systemImage: "bolt.fill")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
            Divider()
            Button("Download Text & Chat Models…") { showModelDownloads = true }
            Button("All Model Downloads Hub…") { state.workspace = .downloads }
            Button("Model Optimization…") { state.workspace = .magnitude }
            Button("Model settings…") { state.workspace = .settings }
        } label: {
            HStack(spacing: 5) {
                Text(model)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 48, maxWidth: maxLabelWidth, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(minWidth: 64, maxWidth: maxLabelWidth + 24, alignment: .leading)
        .help("Model: \(model)")
    }

    private func optionsMenu(_ conversation: Conversation) -> some View {
        Menu {
            Button("New chat") { newChat() }
            Button("Rename…") { rename(conversation) }
            Button("Copy transcript") { copyTranscript(conversation) }
            Menu("Export Conversation") {
                Button("Export Markdown (.md)…") { exportConversation(conversation, format: .markdown) }
                Button("Export Plain Text (.txt)…") { exportConversation(conversation, format: .plainText) }
                Button("Export JSON (.json)…") { exportConversation(conversation, format: .json) }
                Button("Export HTML (.html)…") { exportConversation(conversation, format: .html) }
            }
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
            Image(systemName: "ellipsis")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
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
                .padding(.top, 16)
                .padding(.bottom, 20)
                .frame(maxWidth: 880, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .coordinateSpace(name: "chatScroll")
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(key: ChatViewportKey.self, value: geometry.size.height)
                }
            )
            .onPreferenceChange(ChatBottomKey.self) { value in
                scrollMetrics.contentBottom = value
                updateScrollToBottomVisibility()
            }
            .onPreferenceChange(ChatViewportKey.self) { value in
                scrollMetrics.viewportHeight = value
                updateScrollToBottomVisibility()
            }
            .onChange(of: conversation.messages.count) { _, _ in
                showScrollToBottom = false
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(bottomAnchor, anchor: .bottom)
                    }
                }
            }
            .onChange(of: conversation.messages.last?.content.count ?? 0) { _, _ in scrollIfNearBottom(proxy) }
            .overlay(alignment: .bottom) {
                if showScrollToBottom {
                    Button {
                        showScrollToBottom = false
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(bottomAnchor, anchor: .bottom)
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(Theme.surfaceRaised, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 10)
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

    private func updateScrollToBottomVisibility() {
        guard scrollMetrics.viewportHeight > 0 else { return }
        let distance = scrollMetrics.contentBottom - scrollMetrics.viewportHeight
        if !showScrollToBottom && distance > 160 {
            showScrollToBottom = true
        } else if showScrollToBottom && distance < 80 {
            showScrollToBottom = false
        }
    }

    private func scrollIfNearBottom(_ proxy: ScrollViewProxy) {
        guard !showScrollToBottom else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            proxy.scrollTo(bottomAnchor, anchor: .bottom)
        }
    }

    @ViewBuilder
    private func messageView(_ message: StoredMessage, conversation: Conversation) -> some View {
        if message.role == "user" {
            ChatUserMessageView(
                message: message,
                isBusy: runtime.isBusy(conversationID: conversation.id),
                onEdit: { newText in editAndResend(message, newContent: newText, conversation: conversation) }
            )
        } else {
            ChatAssistantMessageView(
                message: message,
                activity: runtime.activity(for: message.id),
                fallbackModel: model,
                isBusy: runtime.isBusy(conversationID: conversation.id),
                onStop: { stop(message, conversation: conversation) },
                onRetry: { retry(message, conversation: conversation) },
                onContinue: { continueGenerating(conversation) },
                onViewJob: { viewJob($0) },
                onOpenSettings: { state.workspace = .settings }
            )
        }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.brandGradient)
                        .frame(width: 42, height: 42)
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("What can I help with?")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Local models · live web search · URL & PDF reader · studio tools")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }

            HStack(spacing: 10) {
                starterChip(icon: "globe", title: "Live Web", subtitle: "Summarize today's top tech news", prompt: "Check the latest tech news today and summarize the top 3 stories.")
                starterChip(icon: "doc.text.magnifyingglass", title: "Read URL", subtitle: "Fetch and distill a web page or PDF", prompt: "Fetch and summarize https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf")
                starterChip(icon: "wrench.and.screwdriver", title: "Studio Status", subtitle: "Inspect loaded models & capabilities", prompt: "Check my loaded models and available AI Studio capabilities.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 72)
        .padding(.bottom, 24)
    }

    private func starterChip(icon: String, title: String, subtitle: String, prompt: String) -> some View {
        Button {
            draft = prompt
            composerFocused = true
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.gold)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: 210, alignment: .leading)
            .padding(12)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    // MARK: Composer

    private func composer(_ conversation: Conversation, availableWidth: CGFloat) -> some View {
        let busy = runtime.isBusy(conversationID: conversation.id)
        let active = runtime.activeActivity(in: conversation.id)
        let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let compactComposer = availableWidth < 520

        return VStack(spacing: 6) {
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
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Theme.surfaceRaised, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.8))
            }

            VStack(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Ask anything…")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.top, 9)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $draft)
                        .font(.system(size: 14))
                        .scrollContentBackground(.hidden)
                        .focused($composerFocused)
                        .frame(height: composerHeight)
                        .padding(.horizontal, 9)
                        .padding(.top, 9)
                        .padding(.bottom, 2)
                        .onKeyPress(.return, phases: .down) { press in
                            guard !press.modifiers.contains(.shift), sendOnEnter else { return .ignored }
                            send(conversation)
                            return .handled
                        }
                }
                .background(
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { composerWidth = geometry.size.width }
                            .onChange(of: geometry.size.width) { _, width in composerWidth = width }
                    }
                )

                HStack(spacing: 8) {
                    Button {
                        pickImage()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 26, height: 26)
                            .background(Theme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .help("Attach an image for a vision model")

                    Button {
                        forceWebSearch.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe").font(.system(size: 10.5))
                            Text(forceWebSearch ? "Web: On" : "Web")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(forceWebSearch ? Theme.goldSoft : Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(forceWebSearch ? Theme.gold.opacity(0.6) : Theme.separator, lineWidth: 0.8))
                        .foregroundStyle(forceWebSearch ? Theme.textPrimary : Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle always-on live web search vs. automatic detection")

                    if let image = attachedImage {
                        HStack(spacing: 5) {
                            Image(systemName: "photo").font(.system(size: 9.5))
                            Text(image.lastPathComponent)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                            Button { attachedImage = nil } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 10))
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.goldSoft, in: Capsule())
                        .foregroundStyle(Theme.textPrimary)
                    }

                    Button {
                        showAdvanced.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help("Advanced inference settings")
                    .popover(isPresented: $showAdvanced, arrowEdge: .top) {
                        advancedSettings
                    }

                    Spacer(minLength: 4)

                    if !compactComposer {
                        Text(adaptiveBudget ? "adaptive" : "\(maxTokens) tok")
                            .font(.system(size: 10)).monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        if reasoning != "none" {
                            Text("· \(reasoning)")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    if busy || active != nil {
                        Button {
                            runtime.stopAll(in: conversation.id, store: store)
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Theme.failure.opacity(0.9), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Stop generating (Esc)")
                    } else {
                        Button {
                            send(conversation)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(canSend ? Color.black : Theme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(canSend ? Theme.gold : Theme.separator.opacity(0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Send message")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .padding(.top, 2)
            }
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(composerFocused ? Theme.gold.opacity(0.6) : Theme.separator,
                                  lineWidth: 1)
            )

            HStack(spacing: 6) {
                Text(state.isModelOptimized(model)
                     ? "Optimized streaming"
                     : (state.gatewayOn ? "Gateway streaming" : "Queued mode"))
                Text("·")
                Text(sendOnEnter ? "↩ send · ⇧↩ newline" : "⌘↩ send · ⇧↩ newline")
                if !compactComposer, let status = state.status, let free = status.memory?.freePct {
                    Text("·")
                    Text("\(free)% free").monospacedDigit()
                }
            }
            .font(.system(size: 9.5))
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(Theme.textSecondary.opacity(0.85))
        }
        .frame(minWidth: 0, maxWidth: 880)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, compactComposer ? 12 : 20)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(Color.clear)
    }

    private var composerHeight: CGFloat {
        let font = NSFont.systemFont(ofSize: 14)
        let usable = max(90, composerWidth - 36)
        let text = draft.isEmpty ? " " : draft
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: usable, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return min(160, max(38, ceil(rect.height) + 18))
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
                    Text("Streaming up to 131072 (+ auto-continue); queued up to 65536.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Stepper("\(maxTokens)", value: $maxTokens, in: 64...131072, step: 2048)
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
                Image(systemName: state.isModelOptimized(model)
                      ? "square.stack.3d.up.fill"
                      : (state.gatewayOn ? "bolt.fill" : "tray.full"))
                    .foregroundStyle(state.isModelOptimized(model) ? Theme.vizAmber : Theme.gold)
                Text(state.isModelOptimized(model)
                     ? "Streaming through the Model Optimization engine"
                     : (state.gatewayOn ? "Streaming through the gateway" : "Queued job mode"))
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
                    Text(state.isModelOptimized(model)
                         ? "Optimized Engine streaming"
                         : (state.gatewayOn ? "Gateway streaming" : "Queued job mode"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(state.isModelOptimized(model) ? Theme.vizAmber : Theme.textSecondary)
                }

                if let info = state.models.first(where: { $0.id == model }) {
                    VStack(alignment: .leading, spacing: 5) {
                        inspectorRow("State", state.isModelOptimized(model) ? "optimized" : (info.state ?? "unknown"))
                        inspectorRow("Type", info.type ?? "—")
                        inspectorRow("Arch", info.arch ?? "—")
                        inspectorRow("Quant", info.quantization ?? "—")
                        inspectorRow("Context", info.maxContext.map { "\($0)" } ?? "—")
                    }
                } else if state.isModelOptimized(model) {
                    VStack(alignment: .leading, spacing: 5) {
                        inspectorRow("State", "optimized (active)")
                        inspectorRow("Engine", "Tiered VRAM / RAM / NVMe")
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
                    Button(state.optimizationEnabled ? "Load Optimized" : "Load") { Task { await state.quickLoad(model) } }
                        .buttonStyle(QuietButtonStyle())
                        .controlSize(.small)
                    Button("Unload") {
                        Task {
                            if state.isModelOptimized(model) {
                                await state.unloadOptimizedModel(model)
                            } else {
                                await state.unload(model)
                            }
                        }
                    }
                        .buttonStyle(QuietButtonStyle())
                        .controlSize(.small)
                        .disabled(state.isModelOptimized(model)
                                  && (state.busyLabels.contains("magnitude:unload")
                                      || state.busyLabels.contains("magnitude:unload:\(model)")))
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
        let toolSelection = ChatToolRegistry.select(for: text, forceWebSearch: forceWebSearch)
        let useTools = !toolSelection.specs.isEmpty
        // Explicit tool requests must reach the tool loop; ordinary arithmetic
        // still uses the deterministic pre-computation path with no extra round.
        let deterministicCalc = useTools ? nil : calcExpression
        let reportedContext = chatModels.first(where: { $0.id == chosen })?.maxContext
            ?? (state.isModelOptimized(chosen) ? 262_144 : 131_072)
        let modelContext = min(262_144, max(32_768, reportedContext))
        let conversation = store.conversations.first(where: { $0.id == conversationID })
        let basePlan = ChatContextAssembler.plan(
            conversation: conversation ?? Conversation(title: "", model: chosen),
            currentUserMessageID: userMessageID,
            modelContext: modelContext,
            maxOutputTokens: maxTokens,
            toolSchemaTokens: toolSelection.schemaTokenEstimate)
        let effectiveMaxTokens = adaptiveBudget
            ? adaptiveOutputBudget(text: text, plan: basePlan,
                                   toolSchemaTokens: toolSelection.schemaTokenEstimate,
                                   forModel: chosen)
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

        if let optimizedID = state.resolvedOptimizedModelID(for: chosen), !useTools {
            runtime.startStream(
                store: store,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                text: text,
                messages: plan.messages,
                model: optimizedID,
                maxTokens: effectiveMaxTokens,
                reasoning: reasoning,
                useOptimizedEngine: true
            )
        } else if state.gatewayOn, !useTools {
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

    private func editAndResend(_ message: StoredMessage, newContent: String, conversation: Conversation) {
        let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !runtime.isBusy(conversationID: conversation.id) else { return }
        store.editUserMessage(conversationID: conversation.id, messageID: message.id, newContent: trimmed)
        guard let assistantID = store.beginAssistant(conversationID: conversation.id, model: model) else { return }
        runtime.reserve(conversationID: conversation.id, assistantMessageID: assistantID,
                        userMessageID: message.id, model: model)
        Task {
            await dispatch(
                text: trimmed,
                imagePath: message.imagePath,
                initialModel: model,
                conversationID: conversation.id,
                assistantMessageID: assistantID,
                userMessageID: message.id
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

    private func continueGenerating(_ conversation: Conversation) {
        guard !runtime.isBusy(conversationID: conversation.id) else { return }
        draft = "Continue from where you stopped in full detail without repeating earlier text."
        send(conversation)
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

    private func exportConversation(_ conversation: Conversation, format: UniversalExporter.ChatFormat) {
        let content: String
        switch format {
        case .markdown:
            content = "# \(conversation.title)\n\n" + conversation.messages.map { message in
                let role = message.role == "user" ? "## You" : "## Assistant (\(message.model ?? conversation.model))"
                return "\(role)\n\n\(message.content)"
            }.joined(separator: "\n\n---\n\n")
        case .plainText:
            content = "\(conversation.title)\n\n" + conversation.messages.map { message in
                let role = message.role == "user" ? "You" : "Assistant (\(message.model ?? conversation.model))"
                return "[\(role)]\n\(message.content)"
            }.joined(separator: "\n\n")
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(conversation), let str = String(data: data, encoding: .utf8) {
                content = str
            } else {
                content = "{}"
            }
        case .html:
            let body = conversation.messages.map { message in
                let role = message.role == "user" ? "You" : "Assistant (\(message.model ?? conversation.model))"
                let escaped = message.content
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: ">", with: "&gt;")
                    .replacingOccurrences(of: "\n", with: "<br/>")
                return "<section><h3>\(role)</h3><p>\(escaped)</p></section>"
            }.joined(separator: "\n")
            content = "<!doctype html><html><head><meta charset=\"utf-8\"><title>\(conversation.title)</title><style>body{font-family:-apple-system,sans-serif;max-width:780px;margin:2rem auto;line-height:1.6}section{margin-bottom:1.5rem;padding-bottom:1rem;border-bottom:1px solid #ddd}</style></head><body><h1>\(conversation.title)</h1>\(body)</body></html>"
        }
        let safeName = conversation.title.isEmpty ? "chat-transcript" : String(conversation.title.prefix(48))
        let res = UniversalExporter.exportText(content, defaultName: safeName, format: format)
        state.toast = res.message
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
        let standard = state.models.filter { $0.type == nil || $0.type == "llm" || $0.type == "vlm" }
        let optimizedOnly = state.magnitudeModels
            .filter { optID in
                !standard.contains(where: { ServiceManager.matchedOptimizedModelID($0.id, available: [optID]) != nil })
            }
            .map {
                StudioModel(id: $0, state: "loaded", type: "llm", arch: "MoE / GGUF",
                            quantization: "Optimized", maxContext: 262_144, publisher: "AI Studio Optimized")
            }
        return optimizedOnly + standard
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
        if state.isModelOptimized(modelID) {
            return ("Optimized · Active", Theme.vizAmber, "Running on AI Studio's tiered VRAM / RAM / NVMe optimization engine")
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
    var isBusy: Bool = false
    var onStop: () -> Void
    var onRetry: () -> Void
    var onContinue: () -> Void = {}
    var onViewJob: (String) -> Void
    var onOpenSettings: () -> Void

    @State private var showDetails = false
    @State private var showReasoning = false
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
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.brandGradient)
                    .frame(width: 26, height: 26)
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(message.model ?? fallbackModel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if phase == .completed && hasText && message.finishReason?.lowercased() != "length" {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.success)
                            .help("Validated assistant text received")
                    }
                    Spacer(minLength: 4)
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
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(message.toolStatus == "completed" ? Theme.success : Theme.textSecondary)
                }

                if let route = message.routeNote, !route.isEmpty {
                    Label(route, systemImage: "arrow.triangle.branch")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }

                if let reasoning = message.reasoning, !reasoning.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) { showReasoning.toggle() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "brain")
                                    .font(.system(size: 10))
                                Text(showReasoning ? "Hide thought process" : "Thought process")
                                    .font(.system(size: 11, weight: .medium))
                                Image(systemName: showReasoning ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.surfaceRaised, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.separator.opacity(0.75), lineWidth: 0.7))
                            .foregroundStyle(Theme.textSecondary)
                        }
                        .buttonStyle(.plain)

                        if showReasoning {
                            Text(reasoning)
                                .font(.system(size: 12))
                                .lineSpacing(4)
                                .foregroundStyle(Theme.textSecondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator.opacity(0.75), lineWidth: 0.7))
                        }
                    }
                }

                if isActive && !hasText {
                    activeStatusRow
                }

                if hasText {
                    ChatMarkdownView(text: message.content)
                }

                if isActive && hasText {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(phase?.label ?? "Streaming…")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if isFailurePhase, let phase {
                    failureCard(phase)
                } else if isStaleActivePhase, let phase {
                    staleCard(phase)
                }

                if !isActive && hasText {
                    webSourceChips
                    footer
                }

                if let path = message.artifactPath, !path.isEmpty {
                    if message.artifactType?.hasPrefix("image/") == true {
                        AsyncImageFile(url: URL(fileURLWithPath: path), maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else if message.artifactType?.hasPrefix("audio/") == true {
                        AudioPlayerView(url: URL(fileURLWithPath: path))
                    }
                    HStack(spacing: 7) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                        Text(path).font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary).lineLimit(1)
                        Spacer(minLength: 6)
                        Button("Open") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: path))
                        }.buttonStyle(.borderless).font(.system(size: 10.5))
                    }
                }

            }
            .frame(maxWidth: .infinity, alignment: .leading)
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

    @ViewBuilder
    private var webSourceChips: some View {
        let links: [(title: String, url: URL)] = (message.toolCitations ?? []).compactMap { raw in
            let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let url = URL(string: parts[1]),
                  url.scheme == "http" || url.scheme == "https" else { return nil }
            let title = parts[0].isEmpty ? (url.host ?? parts[1]) : parts[0]
            return (title, url)
        }
        if !links.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(links.prefix(5).enumerated()), id: \.offset) { _, item in
                        Button {
                            NSWorkspace.shared.open(item.url)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "link").font(.system(size: 8.5))
                                    .foregroundStyle(Theme.gold)
                                Text(item.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                if let host = item.url.host {
                                    Text(host.replacingOccurrences(of: "www.", with: ""))
                                        .font(.system(size: 9))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.surface.opacity(0.85), in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .help(item.url.absoluteString)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                copyToPasteboard(message.content)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11))
                    Text(copied ? "Copied" : "Copy")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(copied ? Theme.success.opacity(0.14) : Theme.surfaceRaised, in: Capsule())
                .overlay(Capsule().strokeBorder(copied ? Theme.success.opacity(0.45) : Theme.separator.opacity(0.75), lineWidth: 0.7))
                .foregroundStyle(copied ? Theme.success : Theme.textPrimary)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Copy the full result")

            Button(action: onRetry) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                    Text("Regenerate")
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .disabled(isBusy)
            .help("Regenerate this reply")

            if !isBusy {
                let hitLimit = message.finishReason?.lowercased() == "length"
                Button(action: onContinue) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.forward.circle")
                            .font(.system(size: 10.5))
                        Text(hitLimit ? "Continue generating" : "Continue")
                            .font(.system(size: 11.5, weight: hitLimit ? .semibold : .regular))
                    }
                    .foregroundStyle(hitLimit ? Theme.gold : Theme.textSecondary)
                }
                .buttonStyle(.borderless)
                .fixedSize()
                .help("Continue generating more detail from where this reply stopped")
            }

            if hasDetails {
                Button {
                    showDetails.toggle()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 10.5))
                        Text("Details")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(showDetails ? Theme.gold : Theme.textSecondary)
                }
                .buttonStyle(.borderless)
                .fixedSize()
                .help("Inspect token usage, timing, and diagnostics")
                .popover(isPresented: $showDetails, arrowEdge: .top) {
                    ScrollView {
                        detailsPanel
                    }
                    .frame(width: 360)
                    .frame(maxHeight: 320)
                    .padding(10)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if hasText {
                    let words = message.content.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
                    Text("\(words) words").monospacedDigit()
                    Text("·")
                }
                if let completion = message.completionTokens {
                    Text("\(completion) tok").monospacedDigit()
                } else if hasText {
                    Text("\(message.content.count) chars").monospacedDigit()
                }
                if let duration = message.durationMs {
                    Text("·")
                    Text(durationLabel(duration)).monospacedDigit()
                }
                if let finish = message.finishReason, !finish.isEmpty {
                    Text("·")
                    Text(finish)
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Theme.textSecondary.opacity(0.85))
        }
        .padding(.top, 4)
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

    private var detailsPanel: some View {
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
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator.opacity(0.75), lineWidth: 0.7))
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
        case bullet(indent: Int, text: String)
        case ordered(indent: Int, number: Int, text: String)
        case code(language: String?, code: String)
        case quote(String)
        case table(headers: [String], rows: [[String]])
        case rule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                .font(.system(size: level == 1 ? 19 : (level == 2 ? 17 : 15), weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let content):
            inline(content)
                .font(.system(size: 14.5))
                .lineSpacing(5)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let indent, let content):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(indent > 0 ? "◦" : "•")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(indent > 0 ? Theme.textSecondary : Theme.gold)
                inline(content)
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(4 + min(indent, 3) * 18))
        case .ordered(let indent, let number, let content):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number).")
                    .font(.system(size: 13.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.gold)
                inline(content)
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(4 + min(indent, 3) * 18))
        case .code(let language, let code):
            ChatCodeBlockView(language: language, code: code)
        case .quote(let content):
            inline(content)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 12)
                .padding(.vertical, 2)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Theme.gold.opacity(0.6))
                        .frame(width: 2.5)
                }
        case .table(let headers, let rows):
            ChatMarkdownTableView(headers: headers, rows: rows)
        case .rule:
            Divider().padding(.vertical, 2)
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
                let leadingSpaces = rawLine.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.bullet(indent: leadingSpaces / 2, text: bullet))
                index += 1
                continue
            }

            if let ordered = orderedContent(line) {
                flushParagraph()
                let leadingSpaces = rawLine.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.ordered(indent: leadingSpaces / 2, number: ordered.number, text: ordered.text))
                index += 1
                continue
            }

            if index + 1 < lines.count,
               line.contains("|"),
               isTableSeparator(lines[index + 1].trimmingCharacters(in: .whitespaces)) {
                flushParagraph()
                let headers = splitTableRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
                    if rowLine.isEmpty || !rowLine.contains("|") { break }
                    rows.append(splitTableRow(rowLine))
                    index += 1
                }
                if !headers.isEmpty {
                    blocks.append(.table(headers: headers, rows: rows))
                    continue
                }
            }

            paragraph.append(rawLine)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("-") else { return false }
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.contains("|") || stripped.allSatisfy({ $0 == "-" || $0 == ":" }) else { return false }
        return stripped.allSatisfy { $0 == "|" || $0 == "-" || $0 == ":" }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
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

struct ChatUserMessageView: View {
    let message: StoredMessage
    let isBusy: Bool
    var onEdit: (String) -> Void

    @State private var editing = false
    @State private var editDraft = ""
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer(minLength: 88)
            VStack(alignment: .trailing, spacing: 6) {
                if let path = message.imagePath, let image = NSImage(contentsOfFile: path) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.separator))
                }
                if editing {
                    VStack(alignment: .trailing, spacing: 8) {
                        TextEditor(text: $editDraft)
                            .font(.system(size: 14))
                            .scrollContentBackground(.hidden)
                            .frame(minWidth: 320, maxWidth: 620, minHeight: 54, maxHeight: 160)
                            .padding(10)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.gold.opacity(0.6), lineWidth: 1))
                        HStack(spacing: 8) {
                            Button("Cancel") { editing = false }
                                .buttonStyle(QuietButtonStyle())
                                .controlSize(.small)
                            Button("Save & Send") {
                                let text = editDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                editing = false
                                if !text.isEmpty { onEdit(text) }
                            }
                            .buttonStyle(GoldButtonStyle())
                            .controlSize(.small)
                            .disabled(isBusy || editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else {
                    Text(message.content)
                        .font(.system(size: 14))
                        .lineSpacing(3.5)
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Theme.separator.opacity(0.65), lineWidth: 0.8)
                        )
                    HStack(spacing: 10) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(message.content, forType: .string)
                            copied = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_400_000_000)
                                copied = false
                            }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(copied ? Theme.success : Theme.textSecondary.opacity(0.8))

                        if !isBusy {
                            Button {
                                editDraft = message.content
                                editing = true
                            } label: {
                                Label("Edit", systemImage: "pencil")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.textSecondary.opacity(0.8))
                        }
                    }
                    .padding(.trailing, 4)
                }
            }
        }
    }
}

struct ChatMarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    @State private var copied = false

    private var markdownTable: String {
        let headerLine = "| " + headers.joined(separator: " | ") + " |"
        let sepLine = "| " + headers.map { _ in "---" }.joined(separator: " | ") + " |"
        let bodyLines = rows.map { row in
            let padded = (0..<headers.count).map { $0 < row.count ? row[$0] : "" }
            return "| " + padded.joined(separator: " | ") + " |"
        }
        return ([headerLine, sepLine] + bodyLines).joined(separator: "\n")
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

    @ViewBuilder
    private var tableGrid: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                    inline(header)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .background(Theme.surfaceRaised)
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                Divider()
                GridRow {
                    ForEach(0..<headers.count, id: \.self) { col in
                        let cell = col < row.count ? row[col] : ""
                        inline(cell)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .background(rowIdx.isMultiple(of: 2) ? Theme.surface : Theme.surfaceRaised.opacity(0.45))
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Table · \(rows.count) \(rows.count == 1 ? "row" : "rows")")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(markdownTable, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy table",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(copied ? Theme.success : Theme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.surfaceRaised.opacity(0.85))

            Divider()

            if headers.count <= 5 {
                tableGrid
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    tableGrid
                }
            }
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.8))
    }
}

struct ChatCodeBlockView: View {
    let language: String?
    let code: String

    @State private var copied = false
    @State private var wrapLines = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text((language ?? "code").lowercased())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    wrapLines.toggle()
                } label: {
                    Label(wrapLines ? "Scroll" : "Wrap",
                          systemImage: wrapLines ? "arrow.left.and.right" : "text.word.spacing")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(wrapLines ? Theme.gold : Theme.textSecondary)
                .help(wrapLines ? "Switch to horizontal scrolling" : "Wrap long code lines")

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy code",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(copied ? Theme.success : Theme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.surfaceRaised)

            Divider()

            if wrapLines {
                Text(ChatSyntaxHighlighter.highlight(code.isEmpty ? " " : code, language: language))
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(3)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(ChatSyntaxHighlighter.highlight(code.isEmpty ? " " : code, language: language))
                        .font(.system(size: 12.5, design: .monospaced))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.8))
    }
}

private enum ChatSyntaxHighlighter {
    private static let keywordColor = Color(red: 0.78, green: 0.56, blue: 0.96)
    private static let stringColor = Color(red: 0.56, green: 0.82, blue: 0.52)
    private static let commentColor = Color.secondary.opacity(0.75)
    private static let numberColor = Color(red: 0.88, green: 0.70, blue: 0.42)
    private static let typeColor = Color(red: 0.46, green: 0.78, blue: 0.94)

    private static let keywordsPattern: String = {
        let words = [
            "func", "let", "var", "struct", "class", "enum", "protocol", "extension",
            "return", "if", "else", "guard", "switch", "case", "default", "for", "while",
            "in", "break", "continue", "import", "private", "public", "internal", "static",
            "async", "await", "try", "catch", "throw", "throws", "nil", "true", "false",
            "self", "super", "init", "def", "from", "as", "with", "yield", "lambda",
            "pass", "raise", "except", "finally", "None", "True", "False", "and", "or", "not",
            "const", "function", "export", "new", "this", "typeof", "interface", "type",
            "fn", "pub", "mut", "impl", "match", "use", "mod", "SELECT", "FROM", "WHERE",
            "JOIN", "GROUP", "ORDER", "BY", "INSERT", "INTO", "UPDATE", "DELETE", "CREATE",
            "TABLE", "LIMIT", "AND", "OR", "NOT", "NULL", "AS"
        ]
        return "\\b(?:" + words.joined(separator: "|") + ")\\b"
    }()

    private static let rules: [(NSRegularExpression, Color)] = {
        let specs: [(String, Color)] = [
            ("\\b\\d+(?:\\.\\d+)?\\b", numberColor),
            ("\\b[A-Z][A-Za-z0-9_]*\\b|@[A-Za-z_][A-Za-z0-9_]*", typeColor),
            (keywordsPattern, keywordColor),
            ("\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'", stringColor),
            ("//[^\\n]*|#[^\\n]*|--[^\\n]*", commentColor),
        ]
        return specs.compactMap { pattern, color in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex, color)
        }
    }()

    static func highlight(_ code: String, language: String?) -> AttributedString {
        var attributed = AttributedString(code)
        attributed.foregroundColor = Theme.textPrimary
        guard code.count <= 40_000 else { return attributed }
        let nsRange = NSRange(code.startIndex..<code.endIndex, in: code)
        for (regex, color) in rules {
            for match in regex.matches(in: code, options: [], range: nsRange) {
                guard let swiftRange = Range(match.range, in: code),
                      let attrRange = Range(swiftRange, in: attributed) else { continue }
                attributed[attrRange].foregroundColor = color
            }
        }
        return attributed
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

private final class ChatScrollMetrics {
    var viewportHeight: CGFloat = 0
    var contentBottom: CGFloat = 0
}

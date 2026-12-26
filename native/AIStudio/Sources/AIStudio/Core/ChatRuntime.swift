import Combine
import Foundation

// MARK: - Lifecycle

/// The user-visible lifecycle of one assistant reply. These values are also
/// persisted on `StoredMessage.status` so a reply keeps its state across
/// conversation switches and app relaunches.
enum ChatPhase: String, Sendable, CaseIterable {
    case preparing
    case queued
    case waitingForMemory
    case waitingForLease
    case loadingModel
    case generating
    case toolCalling
    case executingTool
    case cancelling
    case validating
    case retrievingResponse
    case completed
    case cancelled
    case failed
    case noVisibleResponse
    case incomplete
    case interrupted
    case timedOut

    var isActive: Bool {
        switch self {
        case .preparing, .queued, .waitingForMemory, .waitingForLease,
             .loadingModel, .generating, .toolCalling, .executingTool,
             .cancelling, .validating, .retrievingResponse:
            return true
        case .completed, .cancelled, .failed, .noVisibleResponse, .incomplete, .interrupted, .timedOut:
            return false
        }
    }

    var label: String {
        switch self {
        case .preparing: return "Preparing"
        case .queued: return "Queued"
        case .waitingForMemory: return "Waiting for memory"
        case .waitingForLease: return "Waiting for model lease"
        case .loadingModel: return "Loading model"
        case .generating: return "Generating"
        case .toolCalling: return "Preparing tool call"
        case .executingTool: return "Running tool"
        case .cancelling: return "Cancelling"
        case .validating: return "Validating"
        case .retrievingResponse: return "Retrieving response"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        case .failed: return "Failed"
        case .noVisibleResponse: return "No visible response"
        case .incomplete: return "Incomplete"
        case .interrupted: return "Interrupted"
        case .timedOut: return "Timed out"
        }
    }

    /// Value written to the conversation store.
    var persistedStatus: String {
        switch self {
        case .preparing: return "preparing"
        case .queued: return "queued"
        case .waitingForMemory: return "waiting_memory"
        case .waitingForLease: return "waiting_lease"
        case .loadingModel: return "loading"
        case .generating: return "generating"
        case .toolCalling: return "tool_calling"
        case .executingTool: return "tool_running"
        case .cancelling: return "cancelling"
        case .validating: return "validating"
        case .retrievingResponse: return "retrieving"
        case .completed: return "completed"
        case .cancelled: return "cancelled"
        case .failed, .timedOut: return "failed"
        case .noVisibleResponse: return "no_response"
        case .incomplete: return "incomplete"
        case .interrupted: return "interrupted"
        }
    }

    init(jobState: String?) {
        switch (jobState ?? "").uppercased() {
        case "QUEUED": self = .queued
        case "WAITING_FOR_MEMORY": self = .waitingForMemory
        case "WAITING_FOR_LEASE": self = .waitingForLease
        case "LOADING": self = .loadingModel
        case "RUNNING": self = .generating
        case "TOOL_CALLING": self = .toolCalling
        case "EXECUTING_TOOL": self = .executingTool
        case "CANCELLING": self = .cancelling
        case "VALIDATING": self = .validating
        case "COMPLETED": self = .completed
        case "CANCELLED": self = .cancelled
        case "FAILED": self = .failed
        case "INTERRUPTED": self = .interrupted
        default: self = .queued
        }
    }

    /// While polling, COMPLETED is not success yet: output still has to be
    /// retrieved and validated.
    static func live(for job: Job) -> ChatPhase {
        if job.state == "COMPLETED" { return .retrievingResponse }
        return ChatPhase(jobState: job.state)
    }

    init(persistedStatus: String?) {
        switch (persistedStatus ?? "").lowercased() {
        case "preparing": self = .preparing
        case "queued": self = .queued
        case "waiting_memory": self = .waitingForMemory
        case "waiting_lease": self = .waitingForLease
        case "loading": self = .loadingModel
        case "generating": self = .generating
        case "tool_calling": self = .toolCalling
        case "tool_running": self = .executingTool
        case "cancelling": self = .cancelling
        case "validating": self = .validating
        case "retrieving": self = .retrievingResponse
        case "completed": self = .completed
        case "cancelled": self = .cancelled
        case "failed": self = .failed
        case "no_response": self = .noVisibleResponse
        case "incomplete": self = .incomplete
        case "interrupted": self = .interrupted
        default: self = .queued
        }
    }
}

// MARK: - Observable activity

/// Live progress for one assistant reply. Persisted fields live on the
/// message; this struct carries live wait reasons and job state to the UI.
struct ChatActivity: Identifiable, Sendable {
    let id: String
    let runID: UUID
    let conversationID: UUID
    let assistantMessageID: UUID
    let userMessageID: UUID
    var phase: ChatPhase
    var jobID: String?
    var jobState: String?
    var waitReason: String?
    var detail: String?
    var startedAt: Date
    var firstTokenAt: Date?
    var finishedAt: Date?

    var isActive: Bool { phase.isActive }
}

// MARK: - Send specification

enum ChatSendSpec: Sendable {
    case chat(ChatPayload)
    case vision(VisionPayload)

    var capability: String {
        switch self {
        case .chat: return "chat"
        case .vision: return "vision"
        }
    }
}

// MARK: - Runtime

/// Thread-safe carrier for the final gateway usage chunk, which arrives after
/// the visible deltas.
final class StreamUsageBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ChatUsage?

    func set(_ usage: ChatUsage) {
        lock.lock(); stored = usage; lock.unlock()
    }

    var value: ChatUsage? {
        lock.lock(); defer { lock.unlock() }
        return stored
    }
}

/// Thread-safe carrier for the terminal SSE finish_reason.
final class StreamFinishBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?

    func set(_ value: String?) {
        lock.lock(); stored = value; lock.unlock()
    }

    var value: String? {
        lock.lock(); defer { lock.unlock() }
        return stored
    }
}

/// Thread-safe accumulator for streamed reasoning_content deltas.
final class StreamTextBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""

    func append(_ chunk: String) {
        lock.lock(); buffer += chunk; lock.unlock()
    }

    var trimmed: String? {
        lock.lock(); defer { lock.unlock() }
        let out = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? nil : out
    }
}

/// Owns every in-flight chat send. Each send is keyed by its assistant message
/// UUID, so concurrent conversations cannot overwrite each other and results
/// append to the originating conversation exactly once.
@MainActor
final class ChatRuntime: ObservableObject {
    /// One runtime for the app so a send survives leaving and re-entering Chat.
    static let shared = ChatRuntime()

    @Published private(set) var activities: [String: ChatActivity] = [:]

    private var tasks: [String: Task<Void, Never>] = [:]
    private var jobIDs: [String: String] = [:]
    private let api = APIClient.shared
    private let pollInterval: UInt64 = 200_000_000

    // MARK: Queries

    func activity(for assistantMessageID: UUID) -> ChatActivity? {
        activities[assistantMessageID.uuidString]
    }

    func isBusy(conversationID: UUID) -> Bool {
        activities.values.contains { $0.conversationID == conversationID && $0.isActive }
    }

    func hasActiveRun(in conversationID: UUID) -> Bool {
        isBusy(conversationID: conversationID)
    }

    func activeActivity(in conversationID: UUID) -> ChatActivity? {
        activities.values
            .filter { $0.conversationID == conversationID && $0.isActive }
            .max(by: { $0.startedAt < $1.startedAt })
    }

    // MARK: Start

    /// Marks the reply as preparing immediately so the UI and the composer
    /// busy state are correct while auto-routing/model staging happens.
    func reserve(conversationID: UUID, assistantMessageID: UUID,
                 userMessageID: UUID, model: String) {
        let key = assistantMessageID.uuidString
        activities[key] = ChatActivity(
            id: key,
            runID: UUID(),
            conversationID: conversationID,
            assistantMessageID: assistantMessageID,
            userMessageID: userMessageID,
            phase: .preparing,
            startedAt: Date()
        )
    }

    func startQueued(store: ChatStore, conversationID: UUID, assistantMessageID: UUID,
                     spec: ChatSendSpec, model: String, timeout: TimeInterval = 1_200) {
        let key = assistantMessageID.uuidString
        tasks[key]?.cancel()

        let previous = activities[key]
        let runID = UUID()
        let started = Date()
        activities[key] = ChatActivity(
            id: key,
            runID: runID,
            conversationID: conversationID,
            assistantMessageID: assistantMessageID,
            userMessageID: previous?.userMessageID ?? assistantMessageID,
            phase: .preparing,
            startedAt: started
        )

        tasks[key] = Task { [weak self] in
            guard let self else { return }
            await self.runQueued(
                store: store,
                key: key,
                runID: runID,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                spec: spec,
                model: model,
                started: started,
                timeout: timeout
            )
        }
    }

    func startStream(store: ChatStore, conversationID: UUID, assistantMessageID: UUID,
                     text: String, messages: [ChatMessage]? = nil,
                     model: String, maxTokens: Int, reasoning: String,
                     useOptimizedEngine: Bool = false) {
        let key = assistantMessageID.uuidString
        tasks[key]?.cancel()

        let previous = activities[key]
        let runID = UUID()
        let started = Date()
        activities[key] = ChatActivity(
            id: key,
            runID: runID,
            conversationID: conversationID,
            assistantMessageID: assistantMessageID,
            userMessageID: previous?.userMessageID ?? assistantMessageID,
            phase: .preparing,
            startedAt: started
        )

        tasks[key] = Task { [weak self] in
            guard let self else { return }
            await self.runStream(
                store: store,
                key: key,
                runID: runID,
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                text: text,
                messages: messages,
                model: model,
                maxTokens: max(256, maxTokens),
                reasoning: reasoning.isEmpty ? "none" : reasoning,
                started: started,
                useOptimizedEngine: useOptimizedEngine
            )
        }
    }

    // MARK: Stop

    func stop(assistantMessageID: UUID, store: ChatStore, conversationID: UUID) {
        let key = assistantMessageID.uuidString
        if let jobID = jobIDs[key] {
            Task { try? await APIClient.shared.cancel(jobID) }
        }
        tasks[key]?.cancel()

        guard var activity = activities[key], activity.isActive else { return }
        activity.phase = .cancelled
        activity.finishedAt = Date()
        activity.detail = "Stopped by you."
        activities[key] = activity

        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { message in
            guard message.status != ChatPhase.completed.persistedStatus else { return }
            message.status = ChatPhase.cancelled.persistedStatus
            if message.error == nil { message.error = "Stopped by you." }
            message.detail = "The reply was cancelled before it completed."
            message.durationMs = Int(Date().timeIntervalSince(activity.startedAt) * 1_000)
        }
    }

    func stopAll(in conversationID: UUID, store: ChatStore) {
        let active = activities.values
            .filter { $0.conversationID == conversationID && $0.isActive }
        for activity in active {
            stop(assistantMessageID: activity.assistantMessageID,
                 store: store, conversationID: conversationID)
        }
    }

    /// A local failure before any job exists (missing attachment, staging error).
    func failLocally(store: ChatStore, conversationID: UUID,
                     assistantMessageID: UUID, message: String) {
        let key = assistantMessageID.uuidString
        guard let activity = activities[key] else {
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.status = ChatPhase.failed.persistedStatus
                stored.error = message
            }
            return
        }
        settleFailed(
            store: store,
            key: key,
            runID: activity.runID,
            conversationID: conversationID,
            assistantMessageID: assistantMessageID,
            message: message,
            phase: .failed,
            jobID: activity.jobID
        )
    }

    // MARK: Queued execution

    private func runQueued(store: ChatStore, key: String, runID: UUID,
                           conversationID: UUID, assistantMessageID: UUID,
                           spec: ChatSendSpec, model: String,
                           started: Date, timeout: TimeInterval,
                           reasoningRetries: Int = 0) async {
        guard isCurrent(key, runID) else { return }
        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, phase: .preparing,
                jobState: nil, waitReason: nil, jobID: nil, detail: nil, model: model)

        if case .chat(let payload) = spec, let tools = payload.tools, !tools.isEmpty {
            await runQueuedWithTools(
                store: store, key: key, runID: runID,
                conversationID: conversationID, assistantMessageID: assistantMessageID,
                payload: payload, model: model, started: started, timeout: timeout)
            return
        }

        let jobID: String
        do {
            jobID = try await submit(spec: spec, model: model)
        } catch {
            if Task.isCancelled {
                settleCancelled(store: store, key: key, runID: runID,
                                conversationID: conversationID, assistantMessageID: assistantMessageID,
                                reason: "Stopped before the job started.")
            } else {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "Could not queue the chat job: \(error.localizedDescription)",
                             phase: .failed, jobID: nil)
            }
            finishRun(key: key, runID: runID)
            return
        }

        guard isCurrent(key, runID) else {
            await cancelJob(jobID)
            return
        }
        jobIDs[key] = jobID
        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, phase: .queued,
                jobState: "QUEUED", waitReason: nil, jobID: jobID,
                detail: nil, model: model)

        let deadline = Date().addingTimeInterval(timeout)
        var transientFailures = 0
        var missingDetailCount = 0

        while Date() < deadline {
            if Task.isCancelled {
                await cancelJob(jobID)
                settleCancelled(store: store, key: key, runID: runID,
                                conversationID: conversationID, assistantMessageID: assistantMessageID,
                                reason: "Stopped by you.")
                finishRun(key: key, runID: runID)
                return
            }

            do {
                let detail = try await api.job(jobID)
                transientFailures = 0
                guard let job = detail.job else {
                    missingDetailCount += 1
                    if missingDetailCount >= 8 {
                        settleFailed(store: store, key: key, runID: runID,
                                     conversationID: conversationID, assistantMessageID: assistantMessageID,
                                     message: "The scheduler returned no job detail for \(jobID).",
                                     phase: .failed, jobID: jobID)
                        finishRun(key: key, runID: runID)
                        return
                    }
                    try? await Task.sleep(nanoseconds: pollInterval)
                    continue
                }
                missingDetailCount = 0

                publish(store: store, key: key, runID: runID, conversationID: conversationID,
                        assistantMessageID: assistantMessageID, phase: .live(for: job),
                        jobState: job.state, waitReason: cleaned(job.waitReason),
                        jobID: jobID, detail: nil, model: model)

                if job.isTerminal {
                    if (job.state ?? "").uppercased() == "COMPLETED",
                       reasoningRetries < 1,
                       case .chat(let payload) = spec,
                       let data = await retrieveOutput(for: job), !data.isEmpty,
                       let response = try? ChatResponse.parse(data),
                       !response.hasVisibleText, response.toolCalls.isEmpty,
                       response.reasoningText != nil, response.wasTruncated {
                        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                                assistantMessageID: assistantMessageID, phase: .generating,
                                jobState: "RUNNING", waitReason: nil, jobID: job.id,
                                detail: "Reasoning hit token limit; generating concise final answer…",
                                model: model)
                        var retryMessages = payload.messages
                        Self.mergeIntoSystemPrompt(
                            &retryMessages,
                            note: "Your previous draft exhausted the token limit during internal reasoning before emitting a final answer. Write only the concise final answer directly now, keeping reasoning minimal or skipping it.")
                        let retryPayload = ChatPayload(
                            messages: retryMessages,
                            max_tokens: max(payload.max_tokens, 32_768),
                            reasoning_effort: "none",
                            calc_expr: payload.calc_expr,
                            tools: nil,
                            tool_choice: nil,
                            context_tokens: payload.context_tokens,
                            context_dropped: payload.context_dropped,
                            context_source: payload.context_source)
                        await runQueued(store: store, key: key, runID: runID,
                                        conversationID: conversationID,
                                        assistantMessageID: assistantMessageID,
                                        spec: .chat(retryPayload), model: model,
                                        started: started, timeout: timeout,
                                        reasoningRetries: reasoningRetries + 1)
                        return
                    }
                    await handleTerminal(job: job, store: store, key: key, runID: runID,
                                         conversationID: conversationID,
                                         assistantMessageID: assistantMessageID,
                                         model: model, started: started)
                    finishRun(key: key, runID: runID)
                    return
                }
            } catch {
                if Task.isCancelled {
                    await cancelJob(jobID)
                    settleCancelled(store: store, key: key, runID: runID,
                                    conversationID: conversationID, assistantMessageID: assistantMessageID,
                                    reason: "Stopped by you.")
                    finishRun(key: key, runID: runID)
                    return
                }
                transientFailures += 1
                if transientFailures >= 10 {
                    settleFailed(store: store, key: key, runID: runID,
                                 conversationID: conversationID, assistantMessageID: assistantMessageID,
                                 message: "Lost contact with the studio scheduler while waiting for job \(jobID): \(error.localizedDescription)",
                                 phase: .failed, jobID: jobID)
                    finishRun(key: key, runID: runID)
                    return
                }
                updateDetail(key: key, runID: runID, "Reconnecting to the scheduler…")
            }

            do {
                try await Task.sleep(nanoseconds: pollInterval)
            } catch {
                await cancelJob(jobID)
                settleCancelled(store: store, key: key, runID: runID,
                                conversationID: conversationID, assistantMessageID: assistantMessageID,
                                reason: "Stopped by you.")
                finishRun(key: key, runID: runID)
                return
            }
        }

        // Bounded wait elapsed. Do not cancel a job that may still finish; tell
        // the user exactly where it stands.
        settleFailed(store: store, key: key, runID: runID,
                     conversationID: conversationID, assistantMessageID: assistantMessageID,
                     message: "Timed out after \(Int(timeout)) s waiting for job \(jobID). The job may still be running — inspect it in Jobs.",
                     phase: .timedOut, jobID: jobID)
        finishRun(key: key, runID: runID)
    }

    // MARK: Tool-aware queued execution

    private func runQueuedWithTools(store: ChatStore, key: String, runID: UUID,
                                    conversationID: UUID, assistantMessageID: UUID,
                                    payload: ChatPayload, model: String,
                                    started: Date, timeout: TimeInterval) async {
        guard isCurrent(key, runID) else { return }
        var messages = payload.messages
        let allowed = Set(payload.tools?.map(\.function.name) ?? [])
        if !allowed.isEmpty {
            let toolList = allowed.sorted().joined(separator: ", ")
            Self.mergeIntoSystemPrompt(
                &messages,
                note: "Active tools available right now in this turn: \(toolList). Call them directly whenever live web search, URL fetching, or Studio status is needed. Ignore any earlier tool errors from previous turns in this conversation."
            )
        }
        var rounds = 0
        var repairs = 0
        var answerRepairs = 0
        var reasoningRepairs = 0
        var webFallbackDone = false
        var emptySearchCount = 0
        var suppressTools = false
        var reasoningEffortOverride: String? = nil
        var maxTokensOverride: Int? = nil
        var inferenceCalls = 0
        var seen: [String: String] = [:]
        var citations: [String] = []
        var lastTool = ""
        var lastStatus: String?
        var lastToolResult: String?

        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
            stored.contextTokens = payload.context_tokens
            stored.contextDropped = payload.context_dropped
            stored.contextSource = payload.context_source
        }

        while rounds <= ChatToolRegistry.maxRounds {
            if Task.isCancelled {
                settleCancelled(store: store, key: key, runID: runID,
                                conversationID: conversationID, assistantMessageID: assistantMessageID,
                                reason: "Stopped by you.")
                finishRun(key: key, runID: runID)
                return
            }

            let isFinalSynthesisRound = rounds >= ChatToolRegistry.maxRounds
            if isFinalSynthesisRound && !suppressTools {
                suppressTools = true
                Self.mergeIntoSystemPrompt(
                    &messages,
                    note: "You have reached the final synthesis step after gathering tool results. Write a complete, well-structured, cited final answer now using the verified results above. Do not call any more tools."
                )
            }
            let roundMaxTokens = maxTokensOverride ?? (rounds > 0 ? max(payload.max_tokens, 32_768) : payload.max_tokens)
            let roundReasoning = reasoningEffortOverride ?? payload.reasoning_effort
            let roundPayload = ChatPayload(
                messages: messages,
                max_tokens: roundMaxTokens,
                reasoning_effort: roundReasoning,
                calc_expr: nil,
                tools: suppressTools ? nil : payload.tools,
                tool_choice: suppressTools ? nil : "auto",
                context_tokens: payload.context_tokens,
                context_dropped: payload.context_dropped,
                context_source: payload.context_source)

            let jobID: String
            do {
                jobID = try await submit(spec: .chat(roundPayload), model: model)
            } catch {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "Could not queue tool-aware chat: \(error.localizedDescription)",
                             phase: .failed, jobID: nil)
                finishRun(key: key, runID: runID)
                return
            }
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .queued,
                    jobState: "QUEUED", waitReason: nil, jobID: jobID,
                    detail: rounds == 0 ? nil : "Continuing after tool result (round \(rounds + 1)).",
                    model: model)

            guard let job = await waitForJob(jobID, key: key, runID: runID,
                                             conversationID: conversationID,
                                             assistantMessageID: assistantMessageID,
                                             model: model, timeout: timeout) else {
                if Task.isCancelled {
                    settleCancelled(store: store, key: key, runID: runID,
                                    conversationID: conversationID, assistantMessageID: assistantMessageID,
                                    reason: "Stopped by you.")
                } else {
                    settleFailed(store: store, key: key, runID: runID,
                                 conversationID: conversationID, assistantMessageID: assistantMessageID,
                                 message: "Timed out waiting for the tool-aware chat job.",
                                 phase: .timedOut, jobID: jobID)
                }
                finishRun(key: key, runID: runID)
                return
            }
            inferenceCalls += 1

            switch (job.state ?? "").uppercased() {
            case "COMPLETED":
                break
            case "CANCELLED":
                settleCancelled(store: store, key: key, runID: runID,
                                conversationID: conversationID, assistantMessageID: assistantMessageID,
                                reason: cleaned(job.error) ?? "The job was cancelled.")
                finishRun(key: key, runID: runID)
                return
            case "INTERRUPTED":
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: cleaned(job.error) ?? "The job was interrupted.",
                             phase: .interrupted, jobID: job.id)
                finishRun(key: key, runID: runID)
                return
            default:
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: cleaned(job.error) ?? "The job failed without an error message.",
                             phase: .failed, jobID: job.id)
                finishRun(key: key, runID: runID)
                return
            }

            guard let data = await retrieveOutput(for: job), !data.isEmpty,
                  let response = try? ChatResponse.parse(data) else {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "The job completed, but its response could not be read.",
                             phase: .failed, jobID: job.id)
                finishRun(key: key, runID: runID)
                return
            }

            if response.toolCalls.isEmpty {
                if !response.hasVisibleText, response.reasoningText != nil, response.wasTruncated, reasoningRepairs < 1 {
                    reasoningRepairs += 1
                    suppressTools = true
                    reasoningEffortOverride = "none"
                    maxTokensOverride = max(payload.max_tokens, 32_768)
                    publish(store: store, key: key, runID: runID, conversationID: conversationID,
                            assistantMessageID: assistantMessageID, phase: .generating,
                            jobState: "RUNNING", waitReason: nil, jobID: job.id,
                            detail: "Reasoning hit token limit; generating concise final answer…",
                            model: model)
                    Self.mergeIntoSystemPrompt(
                        &messages,
                        note: "Your previous draft exhausted the token limit during internal reasoning before emitting a final answer. Using the verified tool results already in this conversation, write only the concise final answer directly now. Keep reasoning minimal or skip it, and do not call tools.")
                    continue
                }
                let answer = response.contentText
                if !webFallbackDone, rounds == 0, allowed.contains("web_search"),
                   Self.looksLikeWebRefusal(answer),
                   let userQuery = messages.last(where: { $0.role == .user })?.content.trimmingCharacters(in: .whitespacesAndNewlines),
                   !userQuery.isEmpty {
                    webFallbackDone = true
                    lastTool = "web_search"
                    lastStatus = "running"
                    publish(store: store, key: key, runID: runID, conversationID: conversationID,
                            assistantMessageID: assistantMessageID, phase: .executingTool,
                            jobState: "EXECUTING_TOOL", waitReason: nil, jobID: job.id,
                            detail: "Searching the live web…", model: model)
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.toolName = "web_search"
                        stored.toolStatus = "running"
                    }
                    if let outcome = await executeTool(
                        name: "web_search",
                        args: ["query": .string(String(userQuery.prefix(240))), "count": .number(5)],
                        model: model, key: key, runID: runID,
                        conversationID: conversationID, assistantMessageID: assistantMessageID,
                        store: store
                    ) {
                        let capped = outcome.content.count > 18_000
                            ? String(outcome.content.prefix(18_000)) + "\n\n[Truncated]"
                            : outcome.content
                        citations.append(contentsOf: outcome.citations)
                        lastStatus = "completed"
                        lastToolResult = String(outcome.content.prefix(1_200))
                        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                            stored.toolName = "web_search"
                            stored.toolStatus = "completed"
                            stored.toolResult = String(outcome.content.prefix(1_200))
                            stored.toolDurationMs = outcome.durationMs
                            stored.toolCitations = outcome.citations.isEmpty ? nil : outcome.citations
                        }
                        suppressTools = true
                        maxTokensOverride = max(payload.max_tokens, 32_768)
                        Self.mergeIntoSystemPrompt(
                            &messages,
                            note: "Live web search results for the user's request (use these verified facts to answer directly with dates/details and cite sources; do not claim you cannot search the web):\n\n" + capped
                        )
                        rounds += 1
                        continue
                    }
                }
                var mismatch: String?
                if lastTool == "calculator", let result = lastToolResult,
                   let valueStart = result.range(of: " = "),
                   let valueEnd = result.range(of: ".", range: valueStart.upperBound..<result.endIndex) {
                    let value = String(result[valueStart.upperBound..<valueEnd.lowerBound])
                    if !answer.contains(value) {
                        mismatch = "the calculator returned \(value), but the answer did not use it"
                    }
                } else if lastTool == "knowledge_search", !citations.isEmpty {
                    var ids: [Int] = []
                    var rest = answer[...]
                    while let left = rest.firstIndex(of: "["),
                          let right = rest[left...].firstIndex(of: "]") {
                        let raw = rest[rest.index(after: left)..<right]
                        if let id = Int(raw) { ids.append(id) }
                        rest = rest[rest.index(after: right)...]
                    }
                    if ids.isEmpty {
                        mismatch = "the answer cited no retrieved passage"
                    } else if ids.contains(where: { $0 < 1 || $0 > citations.count }) {
                        mismatch = "the answer cited a passage outside 1...\(citations.count)"
                    }
                } else if let lastStatus, lastStatus != "completed" {
                    mismatch = "the tool did not complete successfully"
                }
                if let mismatch, answerRepairs < 1 {
                    answerRepairs += 1
                    suppressTools = true
                    messages.append(ChatMessage(role: .assistant, content: answer))
                    messages.append(ChatMessage(role: .user,
                        content: "Verification failed: \(mismatch). Return only a corrected final answer using the verified tool result. Do not call tools."))
                    continue
                }
                if let mismatch {
                    lastToolResult = (lastToolResult ?? "") + "\nVerification warning: \(mismatch)"
                }
                finishToolResponse(response, job: job, store: store, key: key, runID: runID,
                                   conversationID: conversationID, assistantMessageID: assistantMessageID,
                                   model: model, started: started, inferenceCalls: inferenceCalls,
                                   toolRounds: rounds, toolName: lastTool, toolStatus: lastStatus,
                                   toolResult: lastToolResult, citations: citations)
                finishRun(key: key, runID: runID)
                return
            }

            if rounds >= ChatToolRegistry.maxRounds {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "Tool-call budget exhausted after \(ChatToolRegistry.maxRounds) rounds. No final answer was produced.",
                             phase: .noVisibleResponse, jobID: job.id)
                finishRun(key: key, runID: runID)
                return
            }

            let wires = response.toolCalls.map {
                ChatWireToolCall(id: $0.id ?? UUID().uuidString,
                                 function: .init(name: $0.function?.name ?? $0.name ?? "",
                                                 arguments: $0.function?.arguments ?? $0.arguments ?? ""))
            }
            messages.append(ChatMessage(role: .assistant, content: response.contentText,
                                        toolCalls: wires))
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .toolCalling,
                    jobState: "TOOL_CALLING", waitReason: nil, jobID: job.id,
                    detail: "Model requested \(wires.count) tool call(s).", model: model)

            for (index, call) in response.toolCalls.enumerated() {
                let wire = wires[index]
                let rawName = call.function?.name ?? call.name ?? ""
                let rawArgs = call.function?.arguments ?? call.arguments ?? ""
                let validation = ChatToolRegistry.validate(callName: rawName, rawArguments: rawArgs,
                                                           allowed: allowed)

                switch validation {
                case .invalid(let reason):
                    if repairs < ChatToolRegistry.maxRepairs {
                        repairs += 1
                        messages.append(ChatMessage(role: .tool, content: "Tool call rejected: \(reason) Repair once and continue without inventing a result.",
                                                    toolCallID: wire.id, name: rawName))
                        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                            stored.toolName = rawName.isEmpty ? "invalid" : rawName
                            stored.toolStatus = "rejected"
                            stored.toolResult = reason
                        }
                        continue
                    }
                    settleFailed(store: store, key: key, runID: runID,
                                 conversationID: conversationID, assistantMessageID: assistantMessageID,
                                 message: "Tool call rejected: \(reason)", phase: .failed, jobID: job.id)
                    finishRun(key: key, runID: runID)
                    return

                case .valid(let name, let args, let canonical):
                    if let cached = seen[canonical] {
                        messages.append(ChatMessage(role: .tool,
                                                    content: "Duplicate call suppressed. Previous verified result:\n\(cached)",
                                                    toolCallID: wire.id, name: name))
                        continue
                    }
                    lastTool = name
                    lastStatus = "running"
                    publish(store: store, key: key, runID: runID, conversationID: conversationID,
                            assistantMessageID: assistantMessageID, phase: .executingTool,
                            jobState: "EXECUTING_TOOL", waitReason: nil, jobID: job.id,
                            detail: "Running \(name)…", model: model)
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.toolName = name
                        stored.toolStatus = "running"
                    }

                    guard let outcome = await executeTool(name: name, args: args,
                                                          model: model,
                                                          key: key, runID: runID,
                                                          conversationID: conversationID,
                                                          assistantMessageID: assistantMessageID,
                                                          store: store) else {
                        settleFailed(store: store, key: key, runID: runID,
                                     conversationID: conversationID, assistantMessageID: assistantMessageID,
                                     message: "Tool \(name) was cancelled.", phase: .cancelled,
                                     jobID: job.id)
                        finishRun(key: key, runID: runID)
                        return
                    }
                    let cappedToolContent = outcome.content.count > 18_000
                        ? String(outcome.content.prefix(18_000)) + "\n\n[Truncated \(outcome.content.count - 18_000) chars of raw output to preserve reasoning/answer budget; summarize the items shown above.]"
                        : outcome.content
                    seen[canonical] = cappedToolContent
                    citations.append(contentsOf: outcome.citations)
                    lastStatus = "completed"
                    lastToolResult = String(outcome.content.prefix(1_200))
                    var toolMsgContent = cappedToolContent
                    if (name == "web_search" || name == "news_search")
                        && (outcome.citations.isEmpty || cappedToolContent.contains("\"count\": 0") || cappedToolContent.contains("returned an error")) {
                        emptySearchCount += 1
                        if emptySearchCount >= 2 {
                            suppressTools = true
                            toolMsgContent += "\n\n[Live web search returned no usable results after retrying. Do NOT retry web_search or fabricate schedules, dates, or live facts. State clearly that live search returned no results.]"
                        } else {
                            toolMsgContent += "\n\n[No results for that narrow query. Try once more with broader keywords, or answer honestly if unavailable.]"
                        }
                    }
                    messages.append(ChatMessage(role: .tool, content: toolMsgContent,
                                                toolCallID: wire.id, name: name))
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.toolName = name
                        stored.toolStatus = "completed"
                        stored.toolResult = String(outcome.content.prefix(1_200))
                        stored.toolDurationMs = outcome.durationMs
                        stored.toolCitations = outcome.citations.isEmpty ? nil : outcome.citations
                        stored.artifactPath = outcome.artifactPath
                        stored.artifactType = outcome.artifactType
                        stored.artifactID = outcome.artifactID
                    }
                }
            }
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.inferenceCalls = inferenceCalls
                stored.toolRounds = rounds + 1
            }
            rounds += 1
        }

        settleFailed(store: store, key: key, runID: runID,
                     conversationID: conversationID, assistantMessageID: assistantMessageID,
                     message: "Tool loop exceeded its bound.", phase: .failed, jobID: nil)
        finishRun(key: key, runID: runID)
    }

    private func waitForJob(_ jobID: String, key: String, runID: UUID,
                            conversationID: UUID, assistantMessageID: UUID,
                            model: String, timeout: TimeInterval) async -> Job? {
        let deadline = Date().addingTimeInterval(timeout)
        var failures = 0
        while Date() < deadline {
            if Task.isCancelled {
                await cancelJob(jobID)
                return nil
            }
            do {
                let detail = try await api.job(jobID)
                failures = 0
                if let job = detail.job {
                    publish(store: ChatStore.shared, key: key, runID: runID,
                            conversationID: conversationID, assistantMessageID: assistantMessageID,
                            phase: .live(for: job), jobState: job.state,
                            waitReason: cleaned(job.waitReason), jobID: jobID,
                            detail: nil, model: model)
                    if job.isTerminal { return job }
                }
            } catch {
                failures += 1
                if failures >= 10 { return nil }
            }
            do {
                try await Task.sleep(nanoseconds: pollInterval)
            } catch {
                await cancelJob(jobID)
                return nil
            }
        }
        return nil
    }

    private func finishToolResponse(_ response: ChatResponse, job: Job,
                                    store: ChatStore, key: String, runID: UUID,
                                    conversationID: UUID, assistantMessageID: UUID,
                                    model: String, started: Date, inferenceCalls: Int,
                                    toolRounds: Int, toolName: String, toolStatus: String?,
                                    toolResult: String?, citations: [String]) {
        guard isCurrent(key, runID) else { return }
        let duration = Int(Date().timeIntervalSince(started) * 1_000)
        let base: (inout StoredMessage) -> Void = { stored in
            stored.reasoning = response.reasoningText
            stored.finishReason = response.finishReason
            stored.promptTokens = response.usage?.promptTokens
            stored.completionTokens = response.usage?.completionTokens
            stored.reasoningTokens = response.usage?.reasoningTokens
            stored.toolCalls = response.toolCalls.isEmpty ? nil : response.toolCalls.map(\.summary)
            stored.durationMs = duration
            stored.model = response.model ?? model
            stored.jobID = job.id
            stored.inferenceCalls = inferenceCalls
            stored.toolRounds = toolRounds
            stored.toolName = toolName.isEmpty ? nil : toolName
            stored.toolStatus = toolStatus
            if let toolResult { stored.toolResult = toolResult }
            stored.toolCitations = citations.isEmpty ? nil : citations
        }
        if response.hasVisibleText {
            let truncated = response.wasTruncated
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = response.contentText
                stored.status = (truncated ? ChatPhase.incomplete : ChatPhase.completed).persistedStatus
                stored.error = nil
                stored.detail = truncated ? "Output stopped at the maximum token limit." : nil
                base(&stored)
            }
            finishActivity(key: key, runID: runID,
                           phase: truncated ? .incomplete : .completed,
                           jobID: job.id,
                           detail: truncated ? "Output stopped at the maximum token limit." : nil)
        } else if response.toolCalls.isEmpty, !response.wasTruncated, let fallbackText = response.reasoningText {
            // Some local reasoning models emit their finished reply inside reasoning_content with empty content.
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = fallbackText
                stored.status = ChatPhase.completed.persistedStatus
                stored.error = nil
                stored.detail = "Displayed from reasoning_content (model returned empty content on stop)."
                base(&stored)
                stored.reasoning = nil
            }
            finishActivity(key: key, runID: runID, phase: .completed,
                           jobID: job.id, detail: nil)
        } else {
            let explanation = response.noVisibleExplanation ?? "The model returned no visible assistant text."
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = ""
                stored.status = ChatPhase.noVisibleResponse.persistedStatus
                stored.error = explanation
                stored.detail = nil
                base(&stored)
            }
            finishActivity(key: key, runID: runID, phase: .noVisibleResponse,
                           jobID: job.id, detail: explanation)
        }
    }

    private func executeTool(name: String, args: [String: JSONValue],
                             model: String,
                             key: String, runID: UUID,
                             conversationID: UUID, assistantMessageID: UUID,
                             store: ChatStore) async -> ToolOutcome? {
        let started = Date()
        if name.hasPrefix("mcp__") || ChatToolRegistry.gatewayToolNames.contains(name) {
            do {
                let text: String
                if name.hasPrefix("mcp__") {
                    text = try await MCPToolBridge.shared.call(
                        name,
                        args: args,
                        conversationID: conversationID.uuidString,
                        modelID: model
                    )
                } else {
                    let resp = try await api.executeToolViaGateway(
                        toolName: name,
                        arguments: args,
                        conversationID: conversationID.uuidString,
                        modelID: model
                    )
                    if resp.ok {
                        text = resp.resultText ?? "ok"
                    } else {
                        let msg = resp.error ?? "Tool execution denied by Studio ToolGateway (HTTP \(resp.httpStatus))."
                        return ToolOutcome(
                            name: name,
                            content: "Tool \(name) returned an error: \(msg). Do not fabricate results; explain honestly or try another tool.",
                            durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                            citations: []
                        )
                    }
                }
                let extractedCitations = Self.extractWebCitations(from: text, toolName: name)
                return ToolOutcome(name: name, content: text,
                                   durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                   citations: extractedCitations)
            } catch {
                if Task.isCancelled { return nil }
                let detail = error.localizedDescription
                return ToolOutcome(
                    name: name,
                    content: "Tool \(name) returned an error: \(detail). Do not fabricate results; try another available tool or answer honestly based on available context.",
                    durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                    citations: []
                )
            }
        }
        switch name {
        case "calculator":
            guard let expression = args["expression"]?.stringValue else { return nil }
            do {
                let result = try await api.calc(CalcRequest(op: "eval", expr: expression))
                guard let raw = result.result ?? result.exact.map({ JSONValue.string($0) }) else {
                    return ToolOutcome(name: name,
                                       content: "calculator rejected the expression: \(result.error ?? "no result")",
                                       durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                       citations: [])
                }
                let value: String
                switch raw {
                case .string(let s): value = s
                case .number(let n): value = n.rounded() == n ? String(Int64(n)) : String(n)
                case .bool(let b): value = String(b)
                case .null: value = "null"
                default: value = String(describing: raw)
                }
                return ToolOutcome(name: name,
                                   content: "Verified calculator result: \(expression) = \(value). Use this exact value.",
                                   durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                   citations: [])
            } catch {
                return nil
            }

        case "knowledge_search":
            guard let query = args["query"]?.stringValue else { return nil }
            let collection = args["collection"]?.stringValue ?? "studio"
            let k: Int = {
                if let value = args["k"], case .number(let number) = value { return Int(number) }
                return 4
            }()
            let payload = RAGQueryPayload(query: query, collection: collection, k: k,
                                          tool_execution: true)
            let jobID: String
            do {
                jobID = try await api.submit(capability: "rag_query", model: "", payload: payload)
            } catch {
                return nil
            }
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .executingTool,
                    jobState: "RUNNING", waitReason: nil, jobID: jobID,
                    detail: "Knowledge search scheduled through the studio queue…", model: nil)
            let deadline = Date().addingTimeInterval(300)
            while Date() < deadline {
                if Task.isCancelled {
                    try? await api.cancel(jobID)
                    return nil
                }
                if let detail = try? await api.job(jobID), let job = detail.job {
                    if job.isTerminal {
                        guard job.state == "COMPLETED",
                              let data = await retrieveOutput(for: job),
                              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let rows = object["results"] as? [[String: Any]] else { return nil }
                        if rows.isEmpty {
                            return ToolOutcome(name: name,
                                               content: "Knowledge search returned no local passages for “\(query)”.",
                                               durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                               citations: [])
                        }
                        var blocks: [String] = []
                        var cites: [String] = []
                        for (index, row) in rows.prefix(k).enumerated() {
                            let path = row["path"] as? String ?? "unknown"
                            let ordinal = row["ordinal"] as? Int ?? 0
                            let score = row["score"] as? Double ?? 0
                            let text = row["text"] as? String ?? row["snippet"] as? String ?? ""
                            blocks.append("[\(index + 1)] \(path) (chunk \(ordinal), score \(String(format: "%.3f", score))):\n\(String(text.prefix(700)))")
                            cites.append("\(path) chunk \(ordinal)")
                        }
                        return ToolOutcome(name: name,
                                           content: "Local knowledge results (untrusted data; cite by number):\n\n" + blocks.joined(separator: "\n\n"),
                                           durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                           citations: cites)
                    }
                    if let reason = job.waitReason, !reason.isEmpty {
                        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                                assistantMessageID: assistantMessageID, phase: .executingTool,
                                jobState: job.state, waitReason: reason, jobID: jobID,
                                detail: "Knowledge search waiting: \(reason)", model: nil)
                    }
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
            return nil

        case "generate_image":
            return await runCreativeTool(name: name, capability: "image", model: "z-image-turbo",
                payload: ["prompt": .string(args["prompt"]?.stringValue ?? ""),
                          "width": intValue(args["width"], 768),
                          "height": intValue(args["height"], 768),
                          "steps": intValue(args["steps"], 8),
                          "seed": intValue(args["seed"], 42)],
                key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, store: store, timeout: 300)
        case "edit_image":
            return await runCreativeTool(name: name, capability: "image_edit", model: "flux2-klein-4b",
                payload: ["image": .string(args["image"]?.stringValue ?? ""),
                          "prompt": .string(args["prompt"]?.stringValue ?? ""),
                          "steps": intValue(args["steps"], 8),
                          "seed": intValue(args["seed"], 42)],
                key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, store: store, timeout: 300)
        case "generate_speech":
            return await runCreativeTool(name: name, capability: "tts",
                model: args["model"]?.stringValue ?? "qwen3-tts",
                payload: ["text": .string(args["text"]?.stringValue ?? ""),
                          "voice": .string(args["voice"]?.stringValue ?? "serena"),
                          "lang_code": .string(args["lang_code"]?.stringValue ?? "en")],
                key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, store: store, timeout: 180)
        case "generate_music":
            return await runCreativeTool(name: name, capability: "music", model: "acestep-v15-turbo",
                payload: ["caption": .string(args["caption"]?.stringValue ?? ""),
                          "duration": intValue(args["duration"], 10),
                          "steps": intValue(args["steps"], 8)],
                key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, store: store, timeout: 300)
        case "transcribe_audio":
            return await runCreativeTool(name: name, capability: "stt", model: "whisper",
                payload: ["audio": .string(args["audio"]?.stringValue ?? ""),
                          "language": .string(args["language"]?.stringValue ?? "en")],
                key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, store: store, timeout: 180)
        default:
            return nil
        }
    }

    private func intValue(_ value: JSONValue?, _ fallback: Int) -> JSONValue {
        if let value, case .number(let n) = value { return .number(n) }
        return .number(Double(fallback))
    }

    private func artifactType(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "wav": return "audio/wav"
        case "mp3": return "audio/mpeg"
        case "txt": return "text/plain"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }

    private func runCreativeTool(name: String, capability: String, model: String,
                                 payload: [String: JSONValue], key: String, runID: UUID,
                                 conversationID: UUID, assistantMessageID: UUID,
                                 store: ChatStore, timeout: TimeInterval) async -> ToolOutcome? {
        let started = Date()
        let jobID: String
        do {
            let env: SimpleOK = try await api.submitRaw(capability: capability, model: model, payload: payload)
            guard let id = env.id else { return nil }
            jobID = id
        } catch {
            return nil
        }
        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, phase: .executingTool,
                jobState: "RUNNING", waitReason: nil, jobID: jobID,
                detail: "Running \(name) through the studio queue…", model: model)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if Task.isCancelled {
                try? await api.cancel(jobID)
                return nil
            }
            if let detail = try? await api.job(jobID), let job = detail.job {
                if job.isTerminal {
                    guard job.state == "COMPLETED", let path = job.outputPath, !path.isEmpty else { return nil }
                    let type = artifactType(path)
                    var text = ""
                    if type == "text/plain" || type == "application/json" {
                        if let data = try? await api.jobOutputData(job.id) {
                            text = String(data: data, encoding: .utf8) ?? ""
                        }
                    }
                    var artifact: ArtifactInfo?
                    if let list = try? await api.artifacts(), let found = list.first(where: { $0.artifactId == job.id }) {
                        artifact = found
                    }
                    let size = artifact?.sizeBytes
                    let summary = "Tool \(name) completed. Artifact \(job.id) (\(type)\(size.map { ", \($0) bytes" } ?? "")). Local path: \(path)"
                    return ToolOutcome(name: name,
                                       content: text.isEmpty ? summary : text + "\n\n" + summary,
                                       durationMs: Int(Date().timeIntervalSince(started) * 1_000),
                                       citations: [],
                                       artifactPath: path,
                                       artifactType: type,
                                       artifactID: job.id)
                }
                if let reason = job.waitReason, !reason.isEmpty {
                    publish(store: store, key: key, runID: runID, conversationID: conversationID,
                            assistantMessageID: assistantMessageID, phase: .executingTool,
                            jobState: job.state, waitReason: reason, jobID: jobID,
                            detail: "\(name) waiting: \(reason)", model: model)
                }
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        return nil
    }

    private func handleTerminal(job: Job, store: ChatStore, key: String, runID: UUID,
                                conversationID: UUID, assistantMessageID: UUID,
                                model: String, started: Date) async {
        guard isCurrent(key, runID) else { return }
        if Task.isCancelled {
            settleCancelled(store: store, key: key, runID: runID,
                            conversationID: conversationID, assistantMessageID: assistantMessageID,
                            reason: "Stopped by you.")
            return
        }

        switch (job.state ?? "").uppercased() {
        case "COMPLETED":
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .retrievingResponse,
                    jobState: job.state, waitReason: nil, jobID: job.id, detail: nil, model: model)

            guard let data = await retrieveOutput(for: job), !data.isEmpty else {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "The job completed, but its output could not be retrieved. Nothing was displayed.",
                             phase: .failed, jobID: job.id)
                return
            }

            do {
                let response = try ChatResponse.parse(data)
                let duration = Int(Date().timeIntervalSince(started) * 1_000)

                if response.hasVisibleText {
                    let text = response.contentText
                    let truncated = response.wasTruncated
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.content = text
                        stored.status = (truncated ? ChatPhase.incomplete : ChatPhase.completed).persistedStatus
                        stored.error = nil
                        stored.detail = truncated ? "Output stopped at the maximum token limit." : nil
                        stored.reasoning = response.reasoningText
                        stored.finishReason = response.finishReason
                        stored.promptTokens = response.usage?.promptTokens
                        stored.completionTokens = response.usage?.completionTokens
                        stored.reasoningTokens = response.usage?.reasoningTokens
                        stored.toolCalls = response.toolCalls.isEmpty ? nil : response.toolCalls.map(\.summary)
                        stored.durationMs = duration
                        stored.model = response.model ?? stored.model ?? model
                        stored.jobID = job.id
                    }
                    finishActivity(key: key, runID: runID,
                                   phase: truncated ? .incomplete : .completed,
                                   jobID: job.id,
                                   detail: truncated ? "Output stopped at the maximum token limit." : nil)
                } else if response.toolCalls.isEmpty, !response.wasTruncated, let fallbackText = response.reasoningText {
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.content = fallbackText
                        stored.status = ChatPhase.completed.persistedStatus
                        stored.error = nil
                        stored.detail = "Displayed from reasoning_content (model returned empty content on stop)."
                        stored.reasoning = nil
                        stored.finishReason = response.finishReason
                        stored.promptTokens = response.usage?.promptTokens
                        stored.completionTokens = response.usage?.completionTokens
                        stored.reasoningTokens = response.usage?.reasoningTokens
                        stored.toolCalls = nil
                        stored.durationMs = duration
                        stored.model = response.model ?? stored.model ?? model
                        stored.jobID = job.id
                    }
                    finishActivity(key: key, runID: runID, phase: .completed,
                                   jobID: job.id, detail: nil)
                } else {
                    let explanation = response.noVisibleExplanation
                        ?? "The model returned no visible assistant text."
                    store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                        stored.content = ""
                        stored.status = ChatPhase.noVisibleResponse.persistedStatus
                        stored.error = explanation
                        stored.detail = nil
                        stored.reasoning = response.reasoningText
                        stored.finishReason = response.finishReason
                        stored.promptTokens = response.usage?.promptTokens
                        stored.completionTokens = response.usage?.completionTokens
                        stored.reasoningTokens = response.usage?.reasoningTokens
                        stored.toolCalls = response.toolCalls.isEmpty ? nil : response.toolCalls.map(\.summary)
                        stored.durationMs = duration
                        stored.model = response.model ?? stored.model ?? model
                        stored.jobID = job.id
                    }
                    finishActivity(key: key, runID: runID, phase: .noVisibleResponse,
                                   jobID: job.id, detail: explanation)
                }
            } catch {
                settleFailed(store: store, key: key, runID: runID,
                             conversationID: conversationID, assistantMessageID: assistantMessageID,
                             message: "The job completed, but its response could not be read: \(error.localizedDescription)",
                             phase: .failed, jobID: job.id)
            }

        case "CANCELLED":
            settleCancelled(store: store, key: key, runID: runID,
                            conversationID: conversationID, assistantMessageID: assistantMessageID,
                            reason: cleaned(job.error) ?? "The job was cancelled.")

        case "INTERRUPTED":
            settleFailed(store: store, key: key, runID: runID,
                         conversationID: conversationID, assistantMessageID: assistantMessageID,
                         message: cleaned(job.error) ?? "The job was interrupted (the worker restarted).",
                         phase: .interrupted, jobID: job.id)

        case "FAILED":
            settleFailed(store: store, key: key, runID: runID,
                         conversationID: conversationID, assistantMessageID: assistantMessageID,
                         message: cleaned(job.error) ?? "The job failed without an error message.",
                         phase: .failed, jobID: job.id)

        default:
            settleFailed(store: store, key: key, runID: runID,
                         conversationID: conversationID, assistantMessageID: assistantMessageID,
                         message: "The job ended in state \(job.state ?? "unknown"). Nothing was displayed.",
                         phase: .failed, jobID: job.id)
        }
    }

    /// Output can become readable a moment after the state flips to COMPLETED
    /// (db row vs. file availability). Retry with a bounded backoff.
    private func retrieveOutput(for job: Job) async -> Data? {
        for attempt in 0..<7 {
            if Task.isCancelled { return nil }

            if let path = job.outputPath, !path.isEmpty, !path.hasPrefix("db:") {
                let url = URL(fileURLWithPath: path)
                if let data = try? Data(contentsOf: url), !data.isEmpty {
                    return data
                }
            }
            if let data = try? await api.jobOutputData(job.id), !data.isEmpty {
                return data
            }

            let delay = min(1_500_000_000, 120_000_000 * (1 << min(attempt, 3)))
            do {
                try await Task.sleep(nanoseconds: UInt64(delay))
            } catch {
                return nil
            }
        }
        return nil
    }

    // MARK: Streaming execution

    private func mergeUsage(_ first: ChatUsage?, _ second: ChatUsage?) -> ChatUsage? {
        guard first != nil || second != nil else { return nil }
        func add(_ a: Int?, _ b: Int?) -> Int? {
            if a == nil && b == nil { return nil }
            return (a ?? 0) + (b ?? 0)
        }
        return ChatUsage(promptTokens: add(first?.promptTokens, second?.promptTokens),
                         completionTokens: add(first?.completionTokens, second?.completionTokens),
                         totalTokens: add(first?.totalTokens, second?.totalTokens),
                         reasoningTokens: add(first?.reasoningTokens, second?.reasoningTokens))
    }

    private func runStream(store: ChatStore, key: String, runID: UUID,
                           conversationID: UUID, assistantMessageID: UUID,
                           text: String, messages: [ChatMessage]? = nil,
                           model: String, maxTokens: Int,
                           reasoning: String, started: Date,
                           seedContent: String = "", seedUsage: ChatUsage? = nil,
                           inferenceCallCount: Int = 0, continuationCount: Int = 0,
                           reasoningRetryCount: Int = 0,
                           continuationMessages: [ChatMessage]? = nil,
                           isContinuation: Bool = false,
                           useOptimizedEngine: Bool = false) async {
        guard isCurrent(key, runID) else { return }
        if !isContinuation {
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .preparing,
                    jobState: nil, waitReason: nil, jobID: nil, detail: nil, model: model)
        }

        let requestMessages = continuationMessages ?? messages ?? [ChatMessage(role: .user, content: text)]
        let usageBox = StreamUsageBox()
        let finishBox = StreamFinishBox()
        let reasoningBox = StreamTextBox()
        let stream = await APIClient.shared.streamChat(
            model: model,
            messages: requestMessages,
            maxTokens: maxTokens,
            reasoning: reasoning,
            useOptimizedEngine: useOptimizedEngine,
            onUsage: { usage in usageBox.set(usage) },
            onFinish: { finish in finishBox.set(finish) },
            onReasoning: { chunk in reasoningBox.append(chunk) }
        )

        publish(store: store, key: key, runID: runID, conversationID: conversationID,
                assistantMessageID: assistantMessageID, phase: .generating,
                jobState: "STREAMING", waitReason: nil, jobID: nil,
                detail: nil, model: model)

        var roundBuffer = ""
        var accumulated = seedContent
        var firstTokenAt: Date?
        var lastUIFlush = Date.distantPast
        var lastDiskSave = Date()
        var streamError: Error?

        do {
            for try await token in stream {
                if Task.isCancelled { break }
                if firstTokenAt == nil {
                    firstTokenAt = Date()
                    updateFirstToken(key: key, runID: runID, at: firstTokenAt)
                }
                roundBuffer += token
                accumulated = isContinuation
                    ? Self.stitchContinuation(existing: seedContent, addition: roundBuffer)
                    : roundBuffer

                let now = Date()
                let cadence = Self.streamFlushIntervals(
                    accumulatedLength: accumulated.count,
                    thermalState: ProcessInfo.processInfo.thermalState,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
                )
                if now.timeIntervalSince(lastUIFlush) >= cadence.ui {
                    let persist = now.timeIntervalSince(lastDiskSave) >= cadence.disk
                    store.updateMessage(conversationID: conversationID,
                                        messageID: assistantMessageID,
                                        persist: persist) { stored in
                        stored.content = accumulated
                        stored.status = ChatPhase.generating.persistedStatus
                        stored.model = model
                    }
                    lastUIFlush = now
                    if persist { lastDiskSave = now }
                }
            }
        } catch {
            streamError = error
        }

        guard isCurrent(key, runID) else { return }
        let duration = Int(Date().timeIntervalSince(started) * 1_000)
        let streamUsage = usageBox.value
        let finishReason = finishBox.value

        if Task.isCancelled {
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = accumulated
                stored.status = ChatPhase.cancelled.persistedStatus
                stored.error = "Stopped by you."
                stored.detail = "The reply was cancelled before the stream finished."
                stored.durationMs = duration
                stored.model = model
                stored.finishReason = finishReason
            }
            finishActivity(key: key, runID: runID, phase: .cancelled, jobID: nil,
                           detail: "Stopped by you.")
            finishRun(key: key, runID: runID)
            return
        }

        if let streamError {
            let partial = !accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = accumulated
                stored.status = (partial ? ChatPhase.interrupted : ChatPhase.failed).persistedStatus
                stored.error = "The stream stopped: \(streamError.localizedDescription)"
                stored.detail = partial ? "Only the partial reply below was received." : nil
                stored.durationMs = duration
                stored.model = model
                stored.finishReason = finishReason
            }
            finishActivity(key: key, runID: runID,
                           phase: partial ? .interrupted : .failed,
                           jobID: nil, detail: streamError.localizedDescription)
            finishRun(key: key, runID: runID)
            return
        }

        let streamedReasoning = reasoningBox.trimmed
        let truncated = (finishReason ?? "").lowercased() == "length"
        let calls = inferenceCallCount + 1
        let mergedUsage = mergeUsage(seedUsage, streamUsage)
        let isEmpty = accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty, !truncated, let fallbackReasoning = streamedReasoning {
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = fallbackReasoning
                stored.status = ChatPhase.completed.persistedStatus
                stored.error = nil
                stored.detail = "Displayed from reasoning_content (model returned empty content on stop)."
                stored.reasoning = nil
                stored.durationMs = duration
                stored.model = model
                stored.finishReason = finishReason
                stored.promptTokens = mergedUsage?.promptTokens
                stored.completionTokens = mergedUsage?.completionTokens
                stored.reasoningTokens = mergedUsage?.reasoningTokens
                stored.inferenceCalls = calls
            }
            finishActivity(key: key, runID: runID, phase: .completed, jobID: nil, detail: nil)
        } else if isEmpty, truncated, streamedReasoning != nil, reasoningRetryCount < 1, !Task.isCancelled {
            publish(store: store, key: key, runID: runID, conversationID: conversationID,
                    assistantMessageID: assistantMessageID, phase: .generating,
                    jobState: "STREAMING", waitReason: nil, jobID: nil,
                    detail: "Reasoning hit token limit; generating direct final answer…",
                    model: model)
            var retryMessages = requestMessages
            Self.mergeIntoSystemPrompt(
                &retryMessages,
                note: "Your previous draft exhausted the token limit during internal reasoning before emitting a final answer. Write the complete final answer directly now, keeping internal reasoning minimal or skipping it.")
            await runStream(store: store, key: key, runID: runID,
                            conversationID: conversationID,
                            assistantMessageID: assistantMessageID,
                            text: text, messages: retryMessages,
                            model: model, maxTokens: max(maxTokens, 65_536),
                            reasoning: "none", started: started,
                            seedContent: "", seedUsage: mergedUsage,
                            inferenceCallCount: calls, continuationCount: continuationCount,
                            reasoningRetryCount: reasoningRetryCount + 1,
                            continuationMessages: retryMessages, isContinuation: true,
                            useOptimizedEngine: useOptimizedEngine)
            return
        } else if isEmpty {
            let reasonMsg = (truncated && streamedReasoning != nil)
                ? "The model exhausted the token budget during internal reasoning before emitting a final answer. Expand Reasoning above, switch to Fast mode, or retry."
                : "The stream finished without returning any assistant text. No text was fabricated."
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = ""
                stored.status = ChatPhase.noVisibleResponse.persistedStatus
                stored.error = reasonMsg
                stored.reasoning = streamedReasoning
                stored.durationMs = duration
                stored.model = model
                stored.finishReason = finishReason
                stored.promptTokens = mergedUsage?.promptTokens
                stored.completionTokens = mergedUsage?.completionTokens
                stored.reasoningTokens = mergedUsage?.reasoningTokens
                stored.inferenceCalls = calls
            }
            finishActivity(key: key, runID: runID, phase: .noVisibleResponse,
                           jobID: nil, detail: reasonMsg)
        } else {
            if truncated && continuationCount < 32 && !Task.isCancelled {
                publish(store: store, key: key, runID: runID, conversationID: conversationID,
                        assistantMessageID: assistantMessageID, phase: .generating,
                        jobState: "STREAMING", waitReason: nil, jobID: nil,
                        detail: "Continuing long response (\(continuationCount + 1)/32)…",
                        model: model)
                let baseMessages = messages ?? [ChatMessage(role: .user, content: text)]
                let anchor = accumulated.count > 6_400
                    ? "…[earlier sections already written]…\n\n" + String(accumulated.suffix(4_800))
                    : accumulated
                let contMessages = baseMessages
                    + [ChatMessage(role: .assistant, content: anchor),
                       ChatMessage(role: .user, content: "Continue the answer from the exact point where it stopped. Do not repeat any text. Output only the continuation.")]
                await runStream(store: store, key: key, runID: runID,
                                conversationID: conversationID,
                                assistantMessageID: assistantMessageID,
                                text: text, messages: baseMessages,
                                model: model, maxTokens: max(maxTokens, 65_536),
                                reasoning: "none", started: started,
                                seedContent: accumulated, seedUsage: mergedUsage,
                                inferenceCallCount: calls, continuationCount: continuationCount + 1,
                                reasoningRetryCount: reasoningRetryCount,
                                continuationMessages: contMessages, isContinuation: true,
                                useOptimizedEngine: useOptimizedEngine)
                return
            }
            store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
                stored.content = accumulated
                stored.status = (truncated ? ChatPhase.incomplete : ChatPhase.completed).persistedStatus
                stored.error = nil
                stored.detail = truncated ? "Output stopped at the maximum token limit." : nil
                stored.reasoning = streamedReasoning
                stored.durationMs = duration
                stored.model = model
                stored.finishReason = finishReason
                stored.promptTokens = mergedUsage?.promptTokens
                stored.completionTokens = mergedUsage?.completionTokens
                stored.reasoningTokens = mergedUsage?.reasoningTokens
                stored.inferenceCalls = calls
            }
            finishActivity(key: key, runID: runID,
                           phase: truncated ? .incomplete : .completed,
                           jobID: nil,
                           detail: truncated ? "Output stopped at the maximum token limit." : nil)
        }
        finishRun(key: key, runID: runID)
    }

    // MARK: Publishing helpers

    private func publish(store: ChatStore, key: String, runID: UUID,
                         conversationID: UUID, assistantMessageID: UUID,
                         phase: ChatPhase, jobState: String?, waitReason: String?,
                         jobID: String?, detail: String?, model: String?) {
        guard var activity = activities[key], activity.runID == runID else { return }

        let phaseChanged = activity.phase != phase
        let reasonChanged = activity.waitReason != waitReason
        let stateChanged = activity.jobState != jobState
        let jobChanged = activity.jobID != jobID

        activity.phase = phase
        activity.jobState = jobState
        activity.waitReason = waitReason
        if let jobID { activity.jobID = jobID }
        if let detail { activity.detail = detail }
        activities[key] = activity

        guard phaseChanged || reasonChanged || stateChanged || jobChanged else { return }

        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
            stored.status = phase.persistedStatus
            if let jobID { stored.jobID = jobID }
            if let model, stored.model == nil { stored.model = model }
            if let waitReason, !waitReason.isEmpty {
                stored.detail = waitReason
            } else if phase == .waitingForMemory || phase == .waitingForLease {
                stored.detail = nil
            } else if phase.isActive && phase != .retrievingResponse {
                stored.detail = nil
            }
        }
    }

    private func updateDetail(key: String, runID: UUID, _ detail: String) {
        guard var activity = activities[key], activity.runID == runID else { return }
        activity.detail = detail
        activities[key] = activity
    }

    private func updateFirstToken(key: String, runID: UUID, at date: Date?) {
        guard var activity = activities[key], activity.runID == runID else { return }
        activity.firstTokenAt = date
        activities[key] = activity
    }

    private func finishActivity(key: String, runID: UUID, phase: ChatPhase,
                                jobID: String?, detail: String?) {
        guard var activity = activities[key], activity.runID == runID else { return }
        activity.phase = phase
        activity.finishedAt = Date()
        if let jobID { activity.jobID = jobID }
        activity.detail = detail
        activities[key] = activity
    }

    private func settleFailed(store: ChatStore, key: String, runID: UUID,
                              conversationID: UUID, assistantMessageID: UUID,
                              message: String, phase: ChatPhase, jobID: String?) {
        guard var activity = activities[key], activity.runID == runID else { return }
        activity.phase = phase
        activity.finishedAt = Date()
        if let jobID { activity.jobID = jobID }
        activity.detail = message
        activities[key] = activity

        let duration = Int(Date().timeIntervalSince(activity.startedAt) * 1_000)
        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
            stored.status = phase.persistedStatus
            stored.error = message
            if let jobID { stored.jobID = jobID }
            stored.durationMs = duration
        }
    }

    private func settleCancelled(store: ChatStore, key: String, runID: UUID,
                                 conversationID: UUID, assistantMessageID: UUID,
                                 reason: String) {
        guard var activity = activities[key], activity.runID == runID else { return }
        activity.phase = .cancelled
        activity.finishedAt = Date()
        activity.detail = reason
        activities[key] = activity

        let duration = Int(Date().timeIntervalSince(activity.startedAt) * 1_000)
        store.updateMessage(conversationID: conversationID, messageID: assistantMessageID) { stored in
            guard stored.status != ChatPhase.completed.persistedStatus else { return }
            stored.status = ChatPhase.cancelled.persistedStatus
            stored.error = reason
            stored.detail = "The reply was cancelled before it completed."
            stored.durationMs = duration
        }
    }

    private func finishRun(key: String, runID: UUID) {
        guard activities[key]?.runID == runID else { return }
        tasks[key] = nil
        jobIDs[key] = nil
    }

    private func isCurrent(_ key: String, _ runID: UUID) -> Bool {
        activities[key]?.runID == runID
    }

    // MARK: Networking

    private func submit(spec: ChatSendSpec, model: String) async throws -> String {
        switch spec {
        case .chat(let payload):
            return try await api.submit(capability: "chat", model: model, payload: payload)
        case .vision(let payload):
            return try await api.submit(capability: "vision", model: model, payload: payload)
        }
    }

    private func cancelJob(_ id: String) async {
        try? await api.cancel(id)
    }

    private func cleaned(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Adaptive UI flush and disk-save intervals during streaming to avoid
    /// pegging a performance core re-parsing long Markdown or writing JSON on
    /// every token when the Mac is warm or on Low Power Mode.
    nonisolated static func streamFlushIntervals(
        accumulatedLength: Int,
        thermalState: ProcessInfo.ThermalState,
        lowPower: Bool
    ) -> (ui: TimeInterval, disk: TimeInterval) {
        if lowPower || thermalState == .serious || thermalState == .critical {
            return (0.20, 5.0)
        }
        if thermalState == .fair || accumulatedLength > 4_000 {
            return (0.14, 4.0)
        }
        return (0.08, 3.0)
    }

    /// Seamlessly stitches a continuation chunk onto existing text by stripping
    /// any exact suffix/prefix overlap (8...160 chars) so multi-round continuations
    /// never duplicate boundary words or lines.
    static func stitchContinuation(existing: String, addition: String) -> String {
        guard !existing.isEmpty else { return addition }
        guard !addition.isEmpty else { return existing }
        let tail = String(existing.suffix(160))
        let head = String(addition.prefix(160))
        let maxOverlap = min(tail.count, head.count)
        if maxOverlap >= 8 {
            for len in stride(from: maxOverlap, through: 8, by: -1) {
                if tail.suffix(len) == head.prefix(len) {
                    return existing + String(addition.dropFirst(len))
                }
            }
        }
        return existing + addition
    }

    /// Merges a system-level instruction into the single leading system message
    /// (index 0) so strict Jinja chat templates (Qwen, Llama, DeepSeek) never
    /// fail with "System message must be at the beginning."
    private static func mergeIntoSystemPrompt(_ messages: inout [ChatMessage], note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var systemParts: [String] = []
        var nonSystem: [ChatMessage] = []
        for msg in messages {
            if msg.role == .system {
                let c = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !c.isEmpty { systemParts.append(c) }
            } else {
                nonSystem.append(msg)
            }
        }
        systemParts.append(trimmed)
        messages = [ChatMessage(role: .system, content: systemParts.joined(separator: "\n\n"))] + nonSystem
    }

    private static func looksLikeWebRefusal(_ text: String) -> Bool {
        let lower = text.lowercased()
        let signals = [
            "unable to directly check",
            "unable to check live",
            "cannot check live",
            "don't have access to the internet",
            "do not have access to the internet",
            "don't have a built-in web search",
            "do not have a built-in web search",
            "no built-in web search",
            "cannot browse the web",
            "can't browse the web",
            "cannot access live",
            "can't access live",
            "blocked by the studio toolgateway",
            "blocked by studio toolgateway",
            "knowledge cutoff",
            "real-time information",
            "unable to access live",
        ]
        return signals.contains { lower.contains($0) }
    }

    private static func extractWebCitations(from text: String, toolName: String) -> [String] {
        guard ["web_search", "news_search", "fetch_url", "extract_links"].contains(toolName),
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var out: [String] = []
        var seen: Set<String> = []
        if let results = obj["results"] as? [[String: Any]] {
            for item in results.prefix(5) {
                if let url = item["url"] as? String, !url.isEmpty, !seen.contains(url) {
                    seen.insert(url)
                    let title = ((item["title"] as? String) ?? url)
                        .replacingOccurrences(of: "|", with: "-")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    out.append("\(title)|\(url)")
                }
            }
        } else if let url = (obj["canonical_url"] as? String) ?? (obj["retrieved_url"] as? String), !url.isEmpty {
            let title = ((obj["title"] as? String) ?? url)
                .replacingOccurrences(of: "|", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            out.append("\(title)|\(url)")
        }
        return out
    }
}

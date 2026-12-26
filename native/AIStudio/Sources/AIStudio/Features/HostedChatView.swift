import SwiftUI

// MARK: - Hosted chat sheet

/// Native SwiftUI sheet for one short, explicitly hosted ModelScope chat.
///
/// Privacy contract
/// ----------------
/// The sheet starts in **Local Only**. In that mode the adapter is never
/// launched and no text leaves the Mac. Switching to **Explicit Hosted** is the
/// only way to enable **Connect / Test** and **Send**, and even then only the
/// current prompt is sent: earlier transcript turns are never included in the
/// request and the transcript is never persisted.
///
/// The reviewed adapter returns status, model, usage, provider errors and the
/// generated answer text when the provider supplies it; it never invents text.
struct HostedChatView: View {
    /// Reviewed ModelScope hosted inference base, kept in sync with the adapter.
    static let apiBase = "https://api-inference.modelscope.ai/v1"

    enum Privacy: String, CaseIterable, Identifiable {
        case localOnly
        case explicitHosted

        var id: String { rawValue }

        var label: String {
            switch self {
            case .localOnly: return "Local Only"
            case .explicitHosted: return "Explicit Hosted"
            }
        }
    }

    private struct Turn: Identifiable {
        enum Role: Equatable {
            case you
            case hosted
        }

        let id = UUID()
        var role: Role
        var text: String
        var detail: String?
    }

    private let client: HostedChatClient

    @Environment(\.dismiss) private var dismiss

    @State private var modelID: String = HostedChatClient.defaultModels[0]
    @State private var useManualModel = false
    @State private var manualModelID = ""
    @State private var prompt = ""
    @State private var maxTokens: Int = HostedChatClient.defaultMaxTokens
    @State private var streaming = false
    @State private var privacy: Privacy = .localOnly
    @State private var tokenConfigured = false
    @State private var busy = false
    @State private var transcript: [Turn] = []
    @State private var lastResult: HostedChatResult?
    @State private var providerError: String?
    @State private var notice: String?

    init(client: HostedChatClient = .shared) {
        self.client = client
    }

    // MARK: Derived state

    private var effectiveModelID: String {
        (useManualModel ? manualModelID : modelID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var modelIDIsValid: Bool {
        HostedChatClient.modelIDIsValid(effectiveModelID)
    }

    private var promptIsNotEmpty: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSend: Bool {
        privacy == .explicitHosted
            && tokenConfigured
            && modelIDIsValid
            && promptIsNotEmpty
            && !busy
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.separator)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let providerError {
                        ErrorBanner(message: providerError)
                    }
                    privacyCard
                    modelCard
                    promptCard
                    transcriptCard
                    resultCard
                }
                .padding(18)
            }
            Divider().overlay(Theme.separator)
            footer
        }
        .background(Theme.background)
        .frame(minWidth: 660, minHeight: 640)
        .onAppear { tokenConfigured = ComputeCredentials.configured }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Hosted Chat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("One short ModelScope request through \(Self.apiBase)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            StatusPill(text: tokenConfigured ? "token stored" : "no token",
                       color: tokenConfigured ? Theme.success : Theme.warning,
                       symbol: tokenConfigured ? "key.fill" : "key")
            Button("Close") { dismiss() }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    // MARK: Privacy

    private var privacyCard: some View {
        SectionCard(title: "Privacy",
                    subtitle: "Nothing leaves this Mac unless you explicitly choose hosted inference.") {
            Picker("Transport", selection: $privacy) {
                ForEach(Privacy.allCases) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Privacy transport")

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: privacy == .localOnly ? "lock.shield.fill" : "network")
                    .font(.system(size: 11.5))
                    .foregroundStyle(privacy == .localOnly ? Theme.success : Theme.warning)
                Text(privacy == .localOnly
                     ? "Local Only — the adapter is not launched and no prompt is sent."
                     : "Explicit Hosted — only the current prompt is sent. Earlier turns stay on this Mac.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Model

    private var modelCard: some View {
        SectionCard(title: "Model",
                    subtitle: "Pick a provider model, or enter a validated model id.") {
            Picker("Model", selection: $modelID) {
                ForEach(HostedChatClient.defaultModels, id: \.self) { id in
                    Text(id).tag(id)
                }
            }
            .labelsHidden()
            .accessibilityLabel("Provider model")

            Toggle("Enter a model id manually", isOn: $useManualModel)

            if useManualModel {
                TextField("Model id", text: $manualModelID)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Manual model id")
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: modelIDIsValid ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(modelIDIsValid ? Theme.success : Theme.failure)
                Text(modelIDIsValid
                     ? "Model id accepted."
                     : "Model id must match ^[A-Za-z0-9._/-]{1,120}$.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Prompt

    private var promptCard: some View {
        SectionCard(title: "Prompt",
                    subtitle: "Only this text is sent. Earlier turns are never included.") {
            TextEditor(text: $prompt)
                .font(.system(size: 13))
                .frame(minHeight: 88)
                .padding(8)
                .background(Theme.surfaceSunken,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.separator))
                .accessibilityLabel("Prompt")

            HStack(spacing: 10) {
                Text("\(prompt.count) / \(HostedChatClient.promptCharacterLimit)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)

                Spacer(minLength: 8)

                Stepper(value: $maxTokens,
                        in: 1...HostedChatClient.maxTokensLimit) {
                    Text("Max tokens: \(maxTokens)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityLabel("Maximum tokens")

                Toggle("Stream", isOn: $streaming)
                    .toggleStyle(.switch)
                    .accessibilityLabel("Stream the response")
            }
        }
    }

    // MARK: Transcript

    private var transcriptCard: some View {
        SectionCard(title: "Transcript",
                    subtitle: "This session only. The adapter returns status, model and usage, not generated text.") {
            if transcript.isEmpty {
                Text("No messages yet. Choose Explicit Hosted, then Send.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(transcript) { turn in
                        turnRow(turn)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func turnRow(_ turn: Turn) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: turn.role == .you ? "person.fill" : "sparkles")
                .font(.system(size: 11))
                .foregroundStyle(turn.role == .you ? Theme.textSecondary : Theme.accent)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 2) {
                Text(turn.role == .you ? "You" : "Hosted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(turn.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = turn.detail {
                    Text(detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceSunken,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Theme.separator))
        .accessibilityElement(children: .combine)
    }

    // MARK: Result / usage

    private var resultCard: some View {
        SectionCard(title: "Last result",
                    subtitle: "Reported by the reviewed adapter. The token is never shown.") {
            if let result = lastResult {
                HStack(spacing: 6) {
                    StatusPill(text: result.ok ? "ok" : "failed",
                               color: result.ok ? Theme.success : Theme.failure,
                               symbol: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    if let status = result.status {
                        Text("HTTP \(status)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if result.streaming {
                        StatusPill(text: "stream", color: Theme.info, symbol: "arrow.up.circle")
                    }
                }
                if let model = result.model {
                    infoRow("Model", model)
                }
                if let usage = result.usageSummary {
                    infoRow("Usage", usage)
                }
                if let error = result.error, !result.ok {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.failure)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("No request has run yet.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let notice {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.info)
                    Text(notice)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            HStack(spacing: 8) {
                Button(tokenConfigured ? "Test Connection" : "Connect / Test") {
                    Task { await runTest() }
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(busy || privacy != .explicitHosted)
                .help("Verify the stored token with one small provider request")

                Button("Clear") {
                    transcript = []
                    lastResult = nil
                    providerError = nil
                    notice = nil
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(busy || transcript.isEmpty)

                Spacer()

                Button(busy ? "Working…" : "Send") {
                    Task { await send() }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(!canSend)
                .help("Send only the current prompt to the hosted provider")
            }

            Text(privacy == .localOnly
                 ? "Local Only is selected. Choose Explicit Hosted to enable Connect and Send."
                 : "Only the current prompt is sent. The transcript is never included.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
    }

    // MARK: Actions

    @MainActor
    private func runTest() async {
        guard privacy == .explicitHosted else {
            notice = "Choose Explicit Hosted before testing the provider."
            return
        }
        busy = true
        defer { busy = false }
        providerError = nil
        notice = nil
        do {
            let result = try await client.test()
            lastResult = result
            tokenConfigured = ComputeCredentials.configured
            if result.ok {
                notice = "Token accepted by \(Self.apiBase)."
            } else {
                providerError = result.error ?? "The provider rejected the connection test."
            }
        } catch {
            providerError = error.localizedDescription
        }
    }

    @MainActor
    private func send() async {
        guard privacy == .explicitHosted else {
            notice = "Choose Explicit Hosted before sending. Local Only never calls the provider."
            return
        }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            notice = "Enter a prompt first."
            return
        }
        guard modelIDIsValid else {
            notice = "Enter a valid model id first."
            return
        }

        // Only the current prompt is placed on the wire.
        let request = HostedChatRequest(
            modelID: effectiveModelID,
            prompt: text,
            maxTokens: maxTokens,
            streaming: streaming
        )

        transcript.append(Turn(role: .you, text: text,
                               detail: streaming ? "stream requested" : nil))
        busy = true
        defer { busy = false }
        providerError = nil
        notice = nil

        do {
            let result = try await client.chat(request)
            lastResult = result
            tokenConfigured = ComputeCredentials.configured
            if result.ok {
                transcript.append(Turn(role: .hosted,
                                       text: replyText(result),
                                       detail: result.usageSummary))
                prompt = ""
            } else {
                providerError = result.error ?? "The provider returned an error."
                transcript.append(Turn(role: .hosted,
                                       text: "No answer — provider error.",
                                       detail: result.error))
            }
        } catch {
            providerError = error.localizedDescription
            transcript.append(Turn(role: .hosted,
                                   text: "No answer — request failed.",
                                   detail: error.localizedDescription))
        }
    }

    private func replyText(_ result: HostedChatResult) -> String {
        if let answer = result.answer, !answer.isEmpty { return answer }
        var parts = ["Provider responded without generated text"]
        if let status = result.status { parts.append("HTTP \(status)") }
        if let model = result.model { parts.append(model) }
        if result.streaming { parts.append("stream") }
        return parts.joined(separator: " · ")
    }

    // MARK: Small layout helpers

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
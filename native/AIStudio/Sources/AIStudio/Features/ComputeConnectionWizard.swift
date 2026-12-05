import AppKit
import SwiftUI

// MARK: - Probe contract

/// One ModelScope connection test, expressed as data so the preview the owner
/// sees and the request the parent actually runs cannot drift apart.
struct ComputeConnectionRequest: Sendable, Equatable {
    var modelID: String
    var prompt: String
    var maxTokens: Int
}

/// The outcome of a connection test. The dispatcher (the parent's actor or
/// closure) fills these in from the adapter's JSON; the wizard only renders
/// them. `error` carries the provider's own message, never the token.
struct ComputeConnectionTestResult: Sendable, Equatable {
    var ok: Bool
    var status: Int?
    var model: String?
    var usage: String?
    var error: String?

    init(ok: Bool, status: Int? = nil, model: String? = nil,
         usage: String? = nil, error: String? = nil) {
        self.ok = ok
        self.status = status
        self.model = model
        self.usage = usage
        self.error = error
    }
}

/// Small actor that owns the parent-supplied probe. The wizard never talks to
/// the network itself and never reads the token: it hand-waves a validated
/// request to this actor, and the parent decides how to execute it.
actor ComputeConnectionTester {
    typealias Probe = @Sendable (ComputeConnectionRequest) async throws -> ComputeConnectionTestResult

    private let probe: Probe

    init(probe: @escaping Probe) {
        self.probe = probe
    }

    func test(_ request: ComputeConnectionRequest) async throws -> ComputeConnectionTestResult {
        try await probe(request)
    }
}

// MARK: - Wizard

/// Guided, four-step connection wizard for the ModelScope hosted API.
///
/// Flow: Open Provider -> Secure Token Entry (save to Keychain) -> Select
/// API-enabled model -> Preview Request -> Connect and Test. Nothing is sent
/// over the network until the owner presses **Connect and Test**; saving the
/// token writes only to the local Keychain.
struct ComputeConnectionWizard: View {
    /// Reviewed ModelScope hosted inference base. Kept in sync with
    /// `scripts/modelscope_adapter.py` and `config/compute_providers.json`.
    static let apiBase = "https://api-inference.modelscope.ai/v1"
    static let providerHome = "https://modelscope.ai"
    static let defaultModels = [
        "deepseek-ai/DeepSeek-V4-Pro",
        "deepseek-ai/DeepSeek-V4.1-Flash-1017",
    ]

    enum Step: Int, CaseIterable, Identifiable {
        case openProvider, token, model, preview, connect

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .openProvider: return "Open Provider"
            case .token: return "Secure Token Entry"
            case .model: return "Select Model"
            case .preview: return "Preview Request"
            case .connect: return "Connect and Test"
            }
        }

        var summary: String {
            switch self {
            case .openProvider: return "Confirm the reviewed ModelScope host before entering a credential."
            case .token: return "Enter the API token in a secure field and save it to the Keychain."
            case .model: return "Pick an API-enabled model, or type a validated model id."
            case .preview: return "Inspect the exact request shape. No token is shown."
            case .connect: return "Send one small request and read the provider result."
            }
        }
    }

    private let tester: ComputeConnectionTester

    @State private var step: Step = .openProvider
    @State private var tokenInput = ""
    @State private var tokenConfigured = false
    @State private var modelID = ComputeConnectionWizard.defaultModels[0]
    @State private var previewPrompt = "Reply with the single word: ready."
    @State private var maxTokens = 64
    @State private var testing = false
    @State private var outcome: ComputeConnectionTestResult?
    @State private var error: String?
    @State private var notice: String?

    /// Parent owns execution through a small actor.
    init(tester: ComputeConnectionTester) {
        self.tester = tester
    }

    /// Parent owns execution through a closure; wrapped in the actor here.
    init(probe: @escaping ComputeConnectionTester.Probe) {
        self.tester = ComputeConnectionTester(probe: probe)
    }

    // MARK: Validation

    /// Mirrors the adapter's manual-id rule:
    /// `^[A-Za-z0-9._/-]{1,120}$`.
    private var modelIDIsValid: Bool {
        let pattern = "^[A-Za-z0-9._/-]{1,120}$"
        return modelID.range(of: pattern, options: .regularExpression) != nil
    }

    private var canAdvance: Bool {
        switch step {
        case .openProvider: return true
        case .token: return tokenConfigured
        case .model: return modelIDIsValid
        case .preview: return modelIDIsValid
        case .connect: return tokenConfigured && modelIDIsValid && !testing
        }
    }

    private var request: ComputeConnectionRequest {
        ComputeConnectionRequest(modelID: modelID, prompt: previewPrompt, maxTokens: maxTokens)
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                stepBar
                if let error {
                    ErrorBanner(message: error) { self.error = nil }
                }
                if let notice {
                    noticeBanner(notice)
                }
                currentStep
                footer
            }
            .padding(20)
        }
        .background(Theme.background)
        .onAppear { tokenConfigured = ComputeCredentials.configured }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Connect ModelScope")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Hosted inference through \(Self.apiBase)")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
            Text("No network request is made until you choose Connect and Test. Saving a token only writes to the local Keychain.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Step bar

    private var stepBar: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases) { item in
                HStack(spacing: 5) {
                    Circle()
                        .fill(item.rawValue <= step.rawValue ? Theme.accent : Theme.separator)
                        .frame(width: 7, height: 7)
                    Text(item.title)
                        .font(.system(size: 10.5, weight: item.rawValue == step.rawValue ? .semibold : .regular))
                        .foregroundStyle(item.rawValue == step.rawValue ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                }
                if item.rawValue != Step.allCases.count - 1 {
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(height: 0.75)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count): \(step.title)")
    }

    // MARK: Step content

    @ViewBuilder private var currentStep: some View {
        switch step {
        case .openProvider: openProviderStep
        case .token: tokenStep
        case .model: modelStep
        case .preview: previewStep
        case .connect: connectStep
        }
    }

    private var openProviderStep: some View {
        SectionCard(title: "Open Provider",
                    subtitle: "Confirm the reviewed host. The adapter rejects localhost, loopback, private and reserved hosts.") {
            VStack(alignment: .leading, spacing: 10) {
                infoRow("Provider", "ModelScope")
                infoRow("API base", Self.apiBase)
                infoRow("Scheme", "https only")
                infoRow("Credential", "Bearer token, stored in the Keychain")
                HStack(spacing: 8) {
                    Button("Open modelscope.ai") {
                        if let url = URL(string: Self.providerHome) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(QuietButtonStyle())
                    Text("Opens the provider portal in your browser.")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var tokenStep: some View {
        SectionCard(title: "Secure Token Entry",
                    subtitle: "The token is held in a SecureField, written to the Keychain, then cleared from the field. It is never displayed.") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: tokenConfigured ? "checkmark.shield.fill" : "shield")
                        .foregroundStyle(tokenConfigured ? Theme.success : Theme.textSecondary)
                    Text(tokenConfigured ? "A token is saved for this provider." : "No token saved yet.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }

                SecureField("ModelScope API token", text: $tokenInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit { saveToken() }

                HStack(spacing: 8) {
                    Button("Save to Keychain") { saveToken() }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if tokenConfigured {
                        Button("Remove saved token") { removeToken() }
                            .buttonStyle(QuietButtonStyle())
                    }
                    Spacer()
                }

                Text("Stored as a generic password with kSecAttrAccessibleAfterFirstUnlock. The token is never logged or placed in a request preview.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var modelStep: some View {
        SectionCard(title: "Select API-enabled model",
                    subtitle: "Choose a default candidate or enter a manual id matching ^[A-Za-z0-9._/-]{1,120}$.") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Self.defaultModels, id: \.self) { candidate in
                    Button {
                        modelID = candidate
                        notice = nil
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: modelID == candidate ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(modelID == candidate ? Theme.accent : Theme.textSecondary)
                            Text(candidate)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Divider().overlay(Theme.separator)

                Text("Manual model id")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                TextField("org/model-name", text: $modelID)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                HStack(spacing: 6) {
                    Image(systemName: modelIDIsValid ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(modelIDIsValid ? Theme.success : Theme.warning)
                    Text(modelIDIsValid
                         ? "Model id is valid."
                         : "Use only letters, digits, dot, underscore, dash and slash (max 120).")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var previewStep: some View {
        SectionCard(title: "Preview Request",
                    subtitle: "This is the request shape. The Authorization value is masked and is not read here.") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Prompt")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Short prompt", text: $previewPrompt)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))

                HStack(spacing: 8) {
                    Text("Max tokens")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Stepper(value: $maxTokens, in: 1...4096) {
                        Text("\(maxTokens)")
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    Spacer()
                }

                Text(previewText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))

                Text("Nothing is sent until Connect and Test.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var connectStep: some View {
        SectionCard(title: "Connect and Test",
                    subtitle: "Runs one small request through the parent-supplied probe. The token is read from the Keychain by the parent.") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button(testing ? "Testing…" : "Connect and Test") {
                        Task { await connectAndTest() }
                    }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(!canAdvance)

                    if tokenConfigured {
                        StatusPill(text: "token saved", color: Theme.success, symbol: "lock.fill")
                    } else {
                        StatusPill(text: "no token", color: Theme.warning, symbol: "exclamationmark.triangle.fill")
                    }
                }

                if let outcome {
                    resultView(outcome)
                } else if !testing {
                    Text("Press Connect and Test to send the previewed request.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private func resultView(_ result: ComputeConnectionTestResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StatusPill(text: result.ok ? "connected" : "failed",
                           color: result.ok ? Theme.success : Theme.failure,
                           symbol: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                if let status = result.status {
                    Text("HTTP \(status)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if let model = result.model {
                infoRow("Model", model)
            }
            if let usage = result.usage {
                infoRow("Usage", usage)
            }
            if let failure = result.error, !result.ok {
                Text(failure)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.separator))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button("Back") {
                if let previous = Step(rawValue: step.rawValue - 1) {
                    step = previous
                    notice = nil
                }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(step.rawValue == Step.openProvider.rawValue)

            if step.rawValue != Step.connect.rawValue {
                Button("Continue") {
                    advance()
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!canAdvance)
            }

            Spacer()

            Text(step.summary)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
                .frame(maxWidth: 340, alignment: .trailing)
        }
    }

    // MARK: Computed preview

    private var previewText: String {
        let prompt = previewPrompt
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        POST \(Self.apiBase)/chat/completions
        Authorization: Bearer ••••••••
        Content-Type: application/json

        {
          "model": "\(modelID)",
          "messages": [
            { "role": "user", "content": "\(prompt)" }
          ],
          "max_tokens": \(maxTokens)
        }
        """
    }

    // MARK: Actions

    private func advance() {
        guard canAdvance, let next = Step(rawValue: step.rawValue + 1) else { return }
        error = nil
        notice = nil
        step = next
    }

    private func saveToken() {
        let trimmed = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if ComputeCredentials.save(trimmed) {
            // Clear the field immediately; the token lives only in the Keychain.
            tokenInput = ""
            tokenConfigured = true
            error = nil
            notice = "Token saved to the Keychain."
        } else {
            tokenConfigured = false
            error = "Could not save the token to the Keychain."
        }
    }

    private func removeToken() {
        _ = ComputeCredentials.delete()
        tokenConfigured = ComputeCredentials.configured
        tokenInput = ""
        outcome = nil
        notice = "Saved token removed."
    }

    @MainActor private func connectAndTest() async {
        guard ComputeCredentials.configured else {
            error = "Save a token before connecting."
            return
        }
        guard modelIDIsValid else {
            error = "Fix the model id before connecting."
            return
        }
        testing = true
        outcome = nil
        error = nil
        notice = nil
        defer { testing = false }
        do {
            let result = try await tester.test(request)
            outcome = result
            if !result.ok {
                error = result.error ?? "Connection test failed."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.success)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button("Dismiss") { notice = nil }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
        .padding(10)
        .background(Theme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.success.opacity(0.24)))
        .accessibilityElement(children: .combine)
    }
}
import AppKit
import SwiftUI

struct APIServerView: View {
    @EnvironmentObject private var state: AppState
    @State private var copied: String?
    @State private var testing = false
    @State private var testResult: String?
    @State private var showToken = false
    @State private var tokenValue = ""
    @State private var clients: [APIClientInfo] = []
    @State private var newClientName = ""
    @State private var createdToken: String?
    @State private var createdName: String?
    @State private var clientError: String?
    @State private var creatingClient = false
    @State private var pendingRevoke: APIClientInfo?
    @State private var capabilities: [CapabilityInfo] = []
    @State private var capsLoading = false
    @State private var capsError: String?
    @State private var newClientScopes = "status:read,models:read,jobs:read,artifacts:read,assets:upload"
    @State private var pairDeviceName = ""
    @State private var pairPlatform = "macos"
    @State private var pairAppName = "Vantage"
    @State private var pairCode: String?
    @State private var pairExpiresAt: String?
    @State private var pairingBusy = false
    @State private var requestLogs: [RequestAttributionLog] = []
    @State private var requestStatusFilter = "all"
    @State private var requestsLoading = false
    @State private var lmStudioUp = false
    @State private var connectTool = "vantage"
    @State private var showCapabilities = false

    private struct Endpoint: Identifiable {
        let id: String
        let name: String
        let url: String
        let detail: String
        let up: Bool
    }

    private var endpoints: [Endpoint] {
        let services = state.status?.services
        return [
            Endpoint(id: "lm", name: "LM Studio", url: "http://127.0.0.1:1234/v1",
                     detail: "OpenAI-compatible; bypasses Studio scheduling", up: lmStudioUp),
            Endpoint(id: "api", name: "Studio API", url: "http://127.0.0.1:17802",
                     detail: "Management API (bearer token)", up: state.connection.isReady),
            Endpoint(id: "calc", name: "Calculator", url: "http://127.0.0.1:17809",
                     detail: "Deterministic engine (bearer token)", up: services?.calc ?? false),
            Endpoint(id: "gw", name: "Managed Gateway", url: "http://127.0.0.1:17817",
                     detail: "OpenAI (/v1/chat/completions) & Anthropic/Claude (/v1/messages)", up: (services?.gateway ?? false) || state.gatewayOn),
            Endpoint(id: "music", name: "ACE-Step", url: "http://127.0.0.1:8001",
                     detail: "Music runtime (loopback only)", up: services?.music ?? false),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "API Server & Scoped Clients",
                    subtitle: "Loopback-only REST, OpenAI streaming gateway & SHA-256 scoped keys",
                    symbol: "network",
                    colors: [Theme.vizCyan, Theme.vizPurple],
                    badge: state.gatewayOn ? "GW :17817 LIVE" : "API :17802"
                )
                VisualPipelineStrip(
                    title: "Zero-Trust Loopback Request Gate",
                    nodes: [
                        PipelineNodeItem(title: "0600 Key", subtitle: "Keychain / Scoped", symbol: "key.fill", color: Theme.accent),
                        PipelineNodeItem(title: "Host & Origin", subtitle: "127.0.0.1 + CSRF", symbol: "shield.checkered", color: Theme.vizGreen),
                        PipelineNodeItem(title: "Scope Enforcer", subtitle: "Exact Set Match", symbol: "lock.shield.fill", color: Theme.vizPurple),
                        PipelineNodeItem(title: "API / Gateway", subtitle: ":17802 & :17817", symbol: "server.rack", color: Theme.vizCyan)
                    ]
                )

                SectionCard(
                    title: "API RAM Saver, 2x Context & Power Mode",
                    subtitle: "Applies automatically to Managed Gateway (:17817) OpenAI & Anthropic requests — including cold unloaded models"
                ) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: "bolt.shield.fill").foregroundStyle(Theme.vizGreen)
                                Text(state.optimizationModeTitle)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(state.optimizationModeSubtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        if state.powerProfile == "eco" {
                            Button("Eco") { state.applyOptimizationPreset("eco") }
                                .buttonStyle(GoldButtonStyle())
                        } else {
                            Button("Eco") { state.applyOptimizationPreset("eco") }
                                .buttonStyle(QuietButtonStyle())
                        }
                        if state.powerProfile == "balanced" {
                            Button("Balanced 2x") { state.applyOptimizationPreset("balanced") }
                                .buttonStyle(GoldButtonStyle())
                        } else {
                            Button("Balanced 2x") { state.applyOptimizationPreset("balanced") }
                                .buttonStyle(QuietButtonStyle())
                        }
                        if state.powerProfile == "performance" {
                            Button("Max Speed") { state.applyOptimizationPreset("performance") }
                                .buttonStyle(GoldButtonStyle())
                        } else {
                            Button("Max Speed") { state.applyOptimizationPreset("performance") }
                                .buttonStyle(QuietButtonStyle())
                        }
                        Toggle("Low-RAM", isOn: $state.lowRamMode)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 10.5))
                            .onChange(of: state.lowRamMode) { _, _ in
                                state.syncOptimizationConfig()
                            }
                    }
                    Text("Gateway responses include X-Studio-Optimization and X-Studio-Context-Length headers. Cold API calls auto-load with Flash Attention, 2x adaptive context, and reduced eval batch.")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Endpoints") {
                    ForEach(endpoints) { endpoint in
                        HStack(spacing: 10) {
                            Circle().fill(endpoint.up ? Theme.success : Theme.textSecondary)
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(endpoint.name).font(.system(size: 12, weight: .medium))
                                Text(endpoint.detail).font(.system(size: 10))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Text(endpoint.url).font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled).foregroundStyle(Theme.textSecondary)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(endpoint.url, forType: .string)
                                state.toast = "Copied \(endpoint.name) URL"
                            } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless)
                            .help("Copy base URL")
                            StatusPill(text: endpoint.up ? "UP" : "DOWN",
                                       color: endpoint.up ? Theme.success : Theme.textSecondary)
                        }
                        .padding(.vertical, 5)
                        Divider()
                    }
                    Text("Direct port 1234 bypasses Studio admission and leases. Only the gateway applies them.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Capability APIs",
                            subtitle: "\(capabilities.count) verified contracts from /api/capabilities") {
                    HStack(spacing: 8) {
                        Text("One registry for REST, MCP and native tools. Scopes are enforced by the backend.")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if capsLoading { ProgressView().controlSize(.small) }
                        Button(showCapabilities ? "Hide APIs" : "Show \(capabilities.count) APIs") {
                            withAnimation(.easeInOut(duration: 0.16)) { showCapabilities.toggle() }
                        }
                        .buttonStyle(QuietButtonStyle())
                        Button {
                            Task { await loadCapabilities() }
                        } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                    }
                    if let capsError {
                        Text(capsError).font(.system(size: 10.5)).foregroundStyle(Theme.failure)
                    }
                    if showCapabilities {
                        ForEach(capabilities) { cap in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(cap.name).font(.system(size: 11.5, weight: .semibold))
                                    if let scope = cap.scope {
                                        StatusPill(text: scope, color: Theme.gold)
                                    }
                                    if cap.job == true {
                                        StatusPill(text: "JOB", color: Theme.textSecondary)
                                    }
                                    Spacer()
                                    Text("\(cap.method ?? "POST") \(cap.endpoint ?? "")")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                if let models = cap.models, !models.isEmpty {
                                    Text(models.joined(separator: " · "))
                                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                HStack(spacing: 8) {
                                    Button("Copy curl") { copyCapability(cap) }
                                        .buttonStyle(.borderless).font(.system(size: 10))
                                    if cap.id == "calc" {
                                        Button("Test") { Task { await testCalc() } }
                                            .buttonStyle(.borderless).font(.system(size: 10))
                                    }
                                    Spacer()
                                    if let mb = cap.estimateMb {
                                        Text("~\(mb) MB").font(.system(size: 9)).monospacedDigit()
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                }
                            }
                            .padding(.vertical, 5)
                            if cap.id != capabilities.last?.id { Divider() }
                        }
                        Text("Creative endpoints are asynchronous: submit, then poll /api/jobs/{id} or /api/jobs/{id}/wait. Artifacts: /api/artifacts/{id}. MCP command: ai-studio mcp serve.")
                            .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                    }
                }

                SectionCard(title: "Managed gateway", subtitle: "Streaming OpenAI & Anthropic/Claude API through the Studio scheduler") {
                    HStack(spacing: 8) {
                        StatusPill(text: state.gatewayOn ? "RUNNING" : "STOPPED",
                                   color: state.gatewayOn ? Theme.success : Theme.textSecondary)
                        Button(state.gatewayOn ? "Stop" : "Start") {
                            Task {
                                if state.gatewayOn { await ServiceManager.shared.stopGateway() }
                                else { _ = await ServiceManager.shared.startGateway() }
                                await state.refresh()
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Button("Test Stream") { testGateway() }
                            .buttonStyle(QuietButtonStyle()).disabled(testing)
                        Button("Verify 3-Protocol Suite") { runThreeProtocolSuite() }
                            .buttonStyle(GoldButtonStyle()).disabled(testing)
                        if testing { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    if let testResult {
                        Text(testResult).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Supports POST /v1/chat/completions, POST /v1/messages (Anthropic/Claude), POST /v1/messages/count_tokens, POST /v1/embeddings, and GET /v1/models.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Connect Vantage, Claude Code, ZCode & Agents", subtitle: "Load any model in AI Studio, then connect external apps & coding agents directly to it") {
                    let loadedModel = state.models.first(where: { $0.isLoaded })?.id
                    let claudeCmd = "ANTHROPIC_BASE_URL=http://127.0.0.1:17817 ANTHROPIC_API_KEY=$AI_STUDIO_TOKEN claude"
                    let openaiBase = "http://127.0.0.1:17817/v1"
                    let anthropicBase = "http://127.0.0.1:17817"
                    HStack(spacing: 8) {
                        StatusPill(text: loadedModel != nil ? "MODEL READY" : "NO MODEL LOADED",
                                   color: loadedModel != nil ? Theme.success : Theme.warning)
                        Text(loadedModel ?? "Load a local model in Live Models or Library first")
                            .font(.system(size: 11, design: loadedModel != nil ? .monospaced : .default))
                            .foregroundStyle(loadedModel != nil ? Theme.textPrimary : Theme.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        if !state.gatewayOn {
                            Button("Start Gateway") {
                                Task {
                                    _ = await ServiceManager.shared.startGateway()
                                    await state.refresh()
                                }
                            }.buttonStyle(GoldButtonStyle())
                        }
                    }
                    Picker("Agent", selection: $connectTool) {
                        Text("Vantage").tag("vantage")
                        Text("Claude Code").tag("claude")
                        Text("ZCode").tag("zcode")
                        Text("Cursor / OpenAI").tag("openai")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 420)

                    if connectTool == "vantage" {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Vantage → AI Providers → Command Center:")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("Provider: AI Studio (Primary)\nBase URL: \(openaiBase)\nModel: \(loadedModel ?? "local")  (or 'local' to auto-route to active model)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                        }
                        HStack(spacing: 8) {
                            Button("Copy Base URL") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(openaiBase, forType: .string)
                                state.toast = "Copied Vantage Base URL (:17817/v1)"
                            }.buttonStyle(GoldButtonStyle())
                            Button("Copy Live API Token") {
                                let tok = TokenStore.token() ?? ""
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(tok, forType: .string)
                                state.toast = tok.isEmpty ? "No API token found in Keychain" : "Copied live AI Studio API token"
                            }.buttonStyle(QuietButtonStyle())
                            Button("Copy Model ID") {
                                let mid = loadedModel ?? "local"
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(mid, forType: .string)
                                state.toast = "Copied model ID: \(mid)"
                            }.buttonStyle(QuietButtonStyle())
                            Spacer()
                        }
                    } else if connectTool == "claude" {
                        Text(claudeCmd)
                            .font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                        HStack(spacing: 8) {
                            Button("Copy Launch Command") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(claudeCmd, forType: .string)
                                copied = "claude_cmd"
                                state.toast = "Claude Code launch command copied"
                            }.buttonStyle(GoldButtonStyle())
                            Button("Copy settings.json") {
                                let modelName = loadedModel ?? "local"
                                let json = """
                                {
                                  "env": {
                                    "ANTHROPIC_BASE_URL": "http://127.0.0.1:17817",
                                    "ANTHROPIC_API_KEY": "$AI_STUDIO_TOKEN",
                                    "ANTHROPIC_MODEL": "\(modelName)"
                                  }
                                }
                                """
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(json, forType: .string)
                                copied = "claude_json"
                                state.toast = "Claude settings.json template copied"
                            }.buttonStyle(QuietButtonStyle())
                            Spacer()
                        }
                    } else if connectTool == "zcode" {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ZCode → Settings → Model settings → Add provider → Custom provider:")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("API Format: OpenAI Chat Completions   Base URL: \(openaiBase)\n(or Anthropic Messages   Base URL: \(anthropicBase))\nModel ID: local  (or \(loadedModel ?? "your loaded model"))")
                                .font(.system(size: 10, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                        }
                        HStack(spacing: 8) {
                            Button("Copy OpenAI Base URL") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(openaiBase, forType: .string)
                                copied = "zcode_oai"
                                state.toast = "Copied ZCode OpenAI Base URL"
                            }.buttonStyle(GoldButtonStyle())
                            Button("Copy Anthropic Base URL") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(anthropicBase, forType: .string)
                                copied = "zcode_anth"
                                state.toast = "Copied ZCode Anthropic Base URL"
                            }.buttonStyle(QuietButtonStyle())
                            Button("Copy Model ID (local)") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("local", forType: .string)
                                copied = "zcode_model"
                                state.toast = "Copied 'local' auto-routing model alias"
                            }.buttonStyle(QuietButtonStyle())
                            Spacer()
                        }
                    } else {
                        let oaiEnv = "OPENAI_BASE_URL=\(openaiBase) OPENAI_API_KEY=$AI_STUDIO_TOKEN"
                        Text("\(oaiEnv)\nModel: local  (auto-routes to \(loadedModel ?? "loaded model"))")
                            .font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                        HStack(spacing: 8) {
                            Button("Copy Base URL") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(openaiBase, forType: .string)
                                copied = "oai_url"
                                state.toast = "Copied OpenAI-compatible Base URL"
                            }.buttonStyle(GoldButtonStyle())
                            Button("Copy Env Export") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("export \(oaiEnv)", forType: .string)
                                copied = "oai_env"
                                state.toast = "Copied OPENAI_BASE_URL export"
                            }.buttonStyle(QuietButtonStyle())
                            Spacer()
                        }
                    }
                    Text("Model aliases (local, auto, claude-*, glm-*, gpt-*, o3-*) automatically route to whichever local model is currently loaded in AI Studio.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Authentication") {
                    HStack(spacing: 8) {
                        Image(systemName: "key.fill").foregroundStyle(Theme.gold)
                        Text("Bearer token stored in the macOS Keychain")
                            .font(.system(size: 11))
                        Spacer()
                        Button(showToken ? "Hide" : "Reveal") {
                            if !showToken {
                                tokenValue = TokenStore.token() ?? ""
                            }
                            showToken.toggle()
                            if !showToken { tokenValue = "" }
                        }.buttonStyle(QuietButtonStyle())
                        Button("Copy token") {
                            let tok = TokenStore.token() ?? ""
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(tok, forType: .string)
                            state.toast = tok.isEmpty ? "No token found" : "API token copied to clipboard"
                        }.buttonStyle(QuietButtonStyle())
                    }
                    if showToken {
                        Text(tokenValue)
                            .font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                    }
                    Text("The token is never written to logs, window titles or command-line arguments.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Named clients", subtitle: "Per-client tokens for attribution; only a SHA-256 digest is stored") {
                    HStack(spacing: 8) {
                        TextField("Client name (e.g. Vantage)", text: $newClientName)
                            .textFieldStyle(.roundedBorder).frame(width: 190)
                        TextField("Scopes (comma separated)", text: $newClientScopes)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                        Button("Create client") { createClient() }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(newClientName.trimmingCharacters(in: .whitespaces).isEmpty || creatingClient)
                        if creatingClient { ProgressView().controlSize(.small) }
                        Spacer()
                        Button("Open usage") {
                            state.workspace = .usage
                        }.buttonStyle(.borderless).font(.system(size: 10.5))
                    }
                    if let clientError {
                        Text(clientError).font(.system(size: 10.5)).foregroundStyle(Theme.failure)
                    }
                    if let token = createdToken {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("New token for \(createdName ?? "client") — copy it now; it is shown once.")
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.warning)
                            HStack(spacing: 8) {
                                Text(token).font(.system(size: 10, design: .monospaced))
                                    .textSelection(.enabled).lineLimit(1)
                                    .padding(7)
                                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                                Button("Copy") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(token, forType: .string)
                                    state.toast = "Client token copied"
                                }.buttonStyle(QuietButtonStyle())
                                Button("Dismiss") { createdToken = nil; createdName = nil }
                                    .buttonStyle(.borderless).font(.system(size: 10.5))
                            }
                        }
                        .padding(9)
                        .background(Theme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                    Divider()
                    if clients.isEmpty {
                        Text("No named clients yet. The master token is always available and is attributed as “AI Studio (master)”.")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(clients) { client in
                                HStack(spacing: 8) {
                                    Image(systemName: client.revoked == 1 ? "xmark.circle" : "person.crop.circle")
                                        .foregroundStyle(client.revoked == 1 ? Theme.failure : Theme.gold)
                                    Text(client.name).font(.system(size: 11, weight: .medium))
                                    if let scopes = client.scopes, scopes != "*" {
                                        Text(scopes).font(.system(size: 8.5, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary).lineLimit(1)
                                    }
                                    if client.revoked == 1 {
                                        StatusPill(text: "REVOKED", color: Theme.failure)
                                    }
                                    Spacer()
                                    Text("created \(UsageFormat.localTimestamp(client.createdAt))")
                                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                                    Text(client.lastUsedAt.map { "used \(UsageFormat.localTimestamp($0))" } ?? "never used")
                                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                                        .frame(width: 150, alignment: .trailing)
                                    Button("Usage") {
                                        state.usageClientFilter = client.name
                                        state.workspace = .usage
                                    }.buttonStyle(.borderless).font(.system(size: 9.5))
                                    if client.revoked != 1 {
                                        Button("Rotate") { rotate(client) }
                                            .buttonStyle(.borderless).font(.system(size: 9.5))
                                            .foregroundStyle(Theme.accent)
                                        Button("Revoke") { pendingRevoke = client }
                                            .buttonStyle(.borderless).font(.system(size: 9.5))
                                            .foregroundStyle(Theme.failure)
                                    }
                                }
                                .padding(.vertical, 5)
                                if client.id != clients.last?.id { Divider() }
                            }
                        }
                    }
                    Text("Attribution covers requests through the Studio API and managed gateway. Direct calls to port 1234 cannot be attributed because LM Studio does not expose a client identity.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Device pairing (Laptop · Vantage · Mobile)", subtitle: "One-time 10-minute pairing codes for POST /api/v1/pairing/claim") {
                    HStack(spacing: 8) {
                        TextField("Device name (e.g. MacBook Air)", text: $pairDeviceName)
                            .textFieldStyle(.roundedBorder).frame(width: 190)
                        TextField("App (e.g. Vantage)", text: $pairAppName)
                            .textFieldStyle(.roundedBorder).frame(width: 130)
                        Picker("Platform", selection: $pairPlatform) {
                            Text("macOS").tag("macos")
                            Text("iOS").tag("ios")
                            Text("Linux").tag("linux")
                            Text("Windows").tag("windows")
                        }.labelsHidden().frame(width: 95)
                        Button("Generate code") { createPairing() }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(pairDeviceName.trimmingCharacters(in: .whitespaces).isEmpty || pairingBusy)
                        if pairingBusy { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    if let code = pairCode {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("One-time pairing code (expires \(pairExpiresAt ?? "in 10 min")):")
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.accent)
                            HStack(spacing: 8) {
                                Text(code).font(.system(size: 10.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(7)
                                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
                                Button("Copy code") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(code, forType: .string)
                                    state.toast = "Pairing code copied"
                                }.buttonStyle(QuietButtonStyle())
                                Button("Dismiss") { pairCode = nil; pairExpiresAt = nil }
                                    .buttonStyle(.borderless).font(.system(size: 10))
                            }
                        }
                        .padding(9)
                        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                    Text("Remote devices exchange this code once at POST /api/v1/pairing/claim to receive a scoped Bearer token without exposing the master token.")
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Connection examples", subtitle: "Replace $AI_STUDIO_TOKEN from the Keychain") {
                    ExampleBlock(title: "curl", text: """
                    curl -s http://127.0.0.1:17802/api/status \\
                      -H "Authorization: Bearer $AI_STUDIO_TOKEN" | jq .status.mode
                    """)
                    ExampleBlock(title: "Python", text: """
                    import requests
                    base = "http://127.0.0.1:17802"
                    h = {"Authorization": "Bearer $AI_STUDIO_TOKEN"}
                    r = requests.post(f"{base}/api/jobs", headers={**h, "X-Studio-Request": "1"},
                                      json={"capability": "chat", "model": "qwen3.8-9b-distill",
                                            "payload": {"messages": [{"role": "user", "content": "hi"}],
                                                        "max_tokens": 128, "reasoning_effort": "none"}})
                    print(r.json())
                    """)
                    ExampleBlock(title: "Swift", text: """
                    var req = URLRequest(url: URL(string: "http://127.0.0.1:17802/api/status")!)
                    req.setValue("Bearer \\(token)", forHTTPHeaderField: "Authorization")
                    let (data, _) = try await URLSession.shared.data(for: req)
                    """)
                    ExampleBlock(title: "Gateway (OpenAI-style)", text: """
                    curl -N http://127.0.0.1:17817/v1/chat/completions \\
                      -H "Authorization: Bearer $AI_STUDIO_TOKEN" \\
                      -H "Content-Type: application/json" \\
                      -d '{"model":"qwen3.8-9b-distill","stream":true,
                           "messages":[{"role":"user","content":"hello"}]}'
                    """)
                }

                SectionCard(title: "Operational activity & request attribution", subtitle: "Verified client, device, model & status ledger from /api/v1/requests (zero secrets/prompts)") {
                    HStack(spacing: 8) {
                        Text("Status:")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("Status", selection: $requestStatusFilter) {
                            Text("All").tag("all")
                            Text("Completed").tag("completed")
                            Text("Denied").tag("denied")
                            Text("Failed").tag("failed")
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 280)
                        Spacer()
                        if requestsLoading { ProgressView().controlSize(.small) }
                        Button {
                            Task { await loadRequestLogs() }
                        } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                    }
                    .onChange(of: requestStatusFilter) { _, _ in
                        Task { await loadRequestLogs() }
                    }
                    if requestLogs.isEmpty {
                        Text("No attributed API requests recorded yet.").font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(requestLogs.prefix(15)) { entry in
                                HStack(spacing: 8) {
                                    StatusPill(
                                        text: "\(entry.statusCode ?? 0)",
                                        color: (entry.statusCode ?? 500) < 400 ? Theme.success : ((entry.statusCode ?? 500) == 429 ? Theme.warning : Theme.failure)
                                    )
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text("\(entry.method ?? "GET") \(entry.endpoint ?? "")")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .lineLimit(1)
                                            if let model = entry.selectedModel ?? entry.requestedModel, !model.isEmpty {
                                                Text("· \(model)").font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(Theme.accent).lineLimit(1)
                                            }
                                        }
                                        HStack(spacing: 6) {
                                            Text(entry.clientName ?? "unknown").font(.system(size: 9.5, weight: .medium))
                                            if let app = entry.appName, !app.isEmpty {
                                                Text("(\(app))").font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                                            }
                                            if let dev = entry.deviceId, !dev.isEmpty {
                                                Text(dev).font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                                            }
                                            if let err = entry.errorCode, !err.isEmpty {
                                                Text(err).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.failure)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if let ms = entry.execMs {
                                        Text("\(ms) ms").font(.system(size: 9.5)).monospacedDigit()
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Text(entry.requestId).font(.system(size: 8.5, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .padding(.vertical, 5)
                                if entry.id != requestLogs.prefix(15).last?.id { Divider() }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .task { await probeLMStudio(); await loadClients(); await loadCapabilities(); await loadRequestLogs() }
        .confirmationDialog("Revoke \(pendingRevoke?.name ?? "client")?",
                            isPresented: Binding(get: { pendingRevoke != nil },
                                                 set: { if !$0 { pendingRevoke = nil } }),
                            titleVisibility: .visible) {
            Button("Revoke token", role: .destructive) {
                if let client = pendingRevoke { revoke(client) }
            }
            Button("Cancel", role: .cancel) { pendingRevoke = nil }
        } message: {
            Text("Requests using this token will be rejected immediately. The master token is unaffected.")
        }
        .overlay(alignment: .bottom) {
            if copied != nil {
                Text("Copied to clipboard").font(.system(size: 10.5))
                    .padding(8).background(Theme.surface, in: Capsule())
                    .padding(.bottom, 12)
                    .task { try? await Task.sleep(nanoseconds: 1_500_000_000); copied = nil }
            }
        }
    }

    private func probeLMStudio() async {
        guard let url = URL(string: "http://127.0.0.1:1234/v1/models") else {
            lmStudioUp = false
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            lmStudioUp = (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
        } catch {
            lmStudioUp = false
        }
    }

    private func loadCapabilities() async {
        capsLoading = true
        defer { capsLoading = false }
        do {
            capabilities = try await state.api.capabilities()
            capsError = nil
        } catch {
            capsError = "Could not read capability registry: \(error.localizedDescription)"
        }
    }

    private func loadRequestLogs() async {
        requestsLoading = true
        defer { requestsLoading = false }
        do {
            requestLogs = try await state.api.requestLogs(status: requestStatusFilter, limit: 30)
        } catch {
            requestLogs = []
        }
    }

    private func copyCapability(_ cap: CapabilityInfo) {
        let endpoint = cap.endpoint ?? "/api/jobs"
        let bodyValue = cap.input ?? .object(["capability": .string(cap.id), "payload": .object([:])])
        let data = (try? JSONEncoder().encode(bodyValue)) ?? Data("{}".utf8)
        let body = String(data: data, encoding: .utf8) ?? "{}"
        let value = "curl -s -X \(cap.method ?? "POST") http://127.0.0.1:17802\(endpoint) \\\n  -H \"Authorization: Bearer $AI_STUDIO_TOKEN\" \\\n  -H \"X-Studio-Request: 1\" -H \"Content-Type: application/json\" \\\n  -d '\(body)'"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        state.toast = "Copied \(cap.name) request"
    }

    private func testCalc() async {
        do {
            let value = try await state.api.calc(CalcRequest(op: "eval", expr: "17*23+9"))
            let shown: String
            switch value.result {
            case .string(let s)?: shown = s
            case .number(let n)?: shown = n.rounded() == n ? String(Int64(n)) : String(n)
            case .bool(let b)?: shown = String(b)
            default: shown = value.exact ?? "?"
            }
            testResult = "Calculator: 17*23+9 = \(shown)"
        } catch {
            testResult = "Calculator test failed: \(error.localizedDescription)"
        }
    }

    private func loadClients() async {
        do {
            clients = try await state.api.clients()
            clientError = nil
        } catch {
            clientError = "Could not read clients: \(error.localizedDescription)"
        }
    }

    private func createClient() {
        let name = newClientName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let scopes = newClientScopes
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        creatingClient = true
        clientError = nil
        Task {
            do {
                let created = try await state.api.createClient(name: name, scopes: scopes.isEmpty ? ["status:read", "jobs:read", "artifacts:read"] : scopes)
                createdToken = created.token
                createdName = created.name ?? name
                newClientName = ""
                await loadClients()
                state.toast = "Client created: \(created.name ?? name)"
            } catch {
                clientError = "Could not create client: \(error.localizedDescription)"
            }
            creatingClient = false
        }
    }

    private func createPairing() {
        let name = pairDeviceName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let scopes = newClientScopes
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        pairingBusy = true
        clientError = nil
        Task {
            do {
                let res = try await state.api.createPairing(
                    deviceName: name,
                    platform: pairPlatform,
                    appName: pairAppName.trimmingCharacters(in: .whitespaces).isEmpty ? "client" : pairAppName,
                    scopes: scopes.isEmpty ? ["status:read", "models:read", "chat:execute", "artifacts:read", "assets:upload"] : scopes
                )
                pairCode = res.pairingCode
                pairExpiresAt = res.expiresAt
                pairDeviceName = ""
                state.toast = "Pairing code ready for \(name)"
            } catch {
                clientError = "Could not create pairing: \(error.localizedDescription)"
            }
            pairingBusy = false
        }
    }

    private func rotate(_ client: APIClientInfo) {
        Task {
            do {
                let rotated = try await state.api.rotateClientToken(id: client.id)
                createdToken = rotated.token
                createdName = "\(client.name) (rotated)"
                await loadClients()
                state.toast = "Rotated token for \(client.name)"
            } catch {
                clientError = "Could not rotate token: \(error.localizedDescription)"
            }
        }
    }

    private func revoke(_ client: APIClientInfo) {
        pendingRevoke = nil
        Task {
            do {
                try await state.api.revokeClient(id: client.id)
                await loadClients()
                state.toast = "Revoked \(client.name)"
            } catch {
                clientError = "Could not revoke: \(error.localizedDescription)"
            }
        }
    }

    private func testGateway() {
        testing = true
        testResult = nil
        Task {
            guard await ServiceManager.shared.gatewayUp() else {
                testResult = "Gateway is not running. Start it first."
                testing = false
                return
            }
            let started = Date()
            var chars = 0
            var firstToken: TimeInterval?
            do {
                let targetModel = state.loadedModels.first?.id ?? state.models.first?.id ?? "local"
                let stream = await APIClient.shared.streamChat(
                    model: targetModel,
                    messages: [ChatMessage(role: .user, content: "Reply with: connection ok")],
                    maxTokens: 24, reasoning: "none")
                for try await token in stream {
                    if firstToken == nil { firstToken = Date().timeIntervalSince(started) }
                    chars += token.count
                }
                let elapsed = Date().timeIntervalSince(started)
                testResult = String(format: "Streamed %d characters from %@ in %.2f s (first token %.2f s).", chars, targetModel, elapsed, firstToken ?? 0)
            } catch {
                testResult = error.localizedDescription
            }
            testing = false
        }
    }

    private func runThreeProtocolSuite() {
        testing = true
        testResult = nil
        Task {
            let targetModel = state.loadedModels.first?.id ?? state.models.first?.id ?? "local"
            let res = await ServiceManager.shared.runEngineCLI(["api_test", targetModel])
            if let data = res.output.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let ok = (json["ok"] as? Bool) ?? false
                let passed = (json["protocols_passed"] as? Int) ?? 0
                let total = (json["protocols_total"] as? Int) ?? 3
                let opt = (json["optimization_header"] as? String) ?? "active"
                let ctx = (json["context_header"] as? String) ?? "2x"
                let lat = (json["latency_ms"] as? Double) ?? 0
                let sseTtft = (json["sse_ttft_ms"] as? Double) ?? 0
                testResult = String(
                    format: "%@ %d/%d protocols (OpenAI + SSE + Anthropic) on %@ · %.0f ms chat · %.0f ms SSE TTFT · %@ · ctx %@",
                    ok ? "PASS" : "FAIL", passed, total, targetModel, lat, sseTtft, opt, ctx
                )
            } else {
                testResult = res.output.isEmpty ? "3-protocol verification failed." : res.output
            }
            testing = false
        }
    }
}

struct ExampleBlock: View {
    var title: String
    var text: String
    @State private var expanded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button(expanded ? "Collapse" : "Expand") { expanded.toggle() }
                    .buttonStyle(.borderless).font(.system(size: 10))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }.buttonStyle(.borderless).font(.system(size: 10))
            }
            if expanded {
                Text(text).font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

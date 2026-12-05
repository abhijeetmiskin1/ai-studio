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
    @State private var newClientScopes = "status:read,jobs:read,artifacts:read"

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
                     detail: "OpenAI-compatible, bypasses Studio scheduling", up: state.connection.isReady),
            Endpoint(id: "api", name: "Studio API", url: "http://127.0.0.1:17801",
                     detail: "management API (bearer token)", up: state.connection.isReady),
            Endpoint(id: "calc", name: "Calculator", url: "http://127.0.0.1:17806",
                     detail: "deterministic engine (bearer token)", up: services?.calc ?? false),
            Endpoint(id: "gw", name: "Managed gateway", url: "http://127.0.0.1:17807/v1",
                     detail: "scheduler-aware chat completions", up: services?.gateway ?? false),
            Endpoint(id: "music", name: "ACE-Step", url: "http://127.0.0.1:8001",
                     detail: "music runtime, loopback only", up: services?.music ?? false),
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
                                copied = endpoint.id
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
                        Button {
                            Task { await loadCapabilities() }
                        } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                    }
                    if let capsError {
                        Text(capsError).font(.system(size: 10.5)).foregroundStyle(Theme.failure)
                    }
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

                SectionCard(title: "Managed gateway", subtitle: "Streaming chat through the existing scheduler") {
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
                        Button("Test connection") { testGateway() }
                            .buttonStyle(QuietButtonStyle()).disabled(testing)
                        if testing { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    if let testResult {
                        Text(testResult).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Supports POST /v1/chat/completions with streaming. Other OpenAI routes are not implemented by the gateway and return an error.")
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
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(TokenStore.token() ?? "", forType: .string)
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

                SectionCard(title: "Connection examples", subtitle: "Replace $AI_STUDIO_TOKEN from the Keychain") {
                    ExampleBlock(title: "curl", text: """
                    curl -s http://127.0.0.1:17801/api/status \\
                      -H "Authorization: Bearer $AI_STUDIO_TOKEN" | jq .status.mode
                    """)
                    ExampleBlock(title: "Python", text: """
                    import requests
                    base = "http://127.0.0.1:17801"
                    h = {"Authorization": "Bearer $AI_STUDIO_TOKEN"}
                    r = requests.post(f"{base}/api/jobs", headers={**h, "X-Studio-Request": "1"},
                                      json={"capability": "chat", "model": "qwen3.8-9b-distill",
                                            "payload": {"messages": [{"role": "user", "content": "hi"}],
                                                        "max_tokens": 128, "reasoning_effort": "none"}})
                    print(r.json())
                    """)
                    ExampleBlock(title: "Swift", text: """
                    var req = URLRequest(url: URL(string: "http://127.0.0.1:17801/api/status")!)
                    req.setValue("Bearer \\(token)", forHTTPHeaderField: "Authorization")
                    let (data, _) = try await URLSession.shared.data(for: req)
                    """)
                    ExampleBlock(title: "Gateway (OpenAI-style)", text: """
                    curl -N http://127.0.0.1:17807/v1/chat/completions \\
                      -H "Authorization: Bearer $AI_STUDIO_TOKEN" \\
                      -H "Content-Type: application/json" \\
                      -d '{"model":"qwen3.8-9b-distill","stream":true,
                           "messages":[{"role":"user","content":"hello"}]}'
                    """)
                }

                SectionCard(title: "Recent gateway requests", subtitle: "From job records; prompts are not logged") {
                    let requests = state.jobs.filter { $0.capability == "chat_gateway" }.prefix(8)
                    if requests.isEmpty {
                        Text("No gateway requests yet.").font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(Array(requests)) { job in
                            HStack {
                                Text(job.createdAt ?? "").font(.system(size: 9.5)).monospacedDigit()
                                    .foregroundStyle(Theme.textSecondary).frame(width: 130, alignment: .leading)
                                Text(job.model ?? "").font(.system(size: 10.5)).lineLimit(1)
                                Spacer()
                                Text(job.state ?? "").font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.stateColor(job.state))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .task { await loadClients(); await loadCapabilities() }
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

    private func copyCapability(_ cap: CapabilityInfo) {
        let endpoint = cap.endpoint ?? "/api/jobs"
        let bodyValue = cap.input ?? .object(["capability": .string(cap.id), "payload": .object([:])])
        let data = (try? JSONEncoder().encode(bodyValue)) ?? Data("{}".utf8)
        let body = String(data: data, encoding: .utf8) ?? "{}"
        let value = "curl -s -X \(cap.method ?? "POST") http://127.0.0.1:17801\(endpoint) \\\n  -H \"Authorization: Bearer $AI_STUDIO_TOKEN\" \\\n  -H \"X-Studio-Request: 1\" -H \"Content-Type: application/json\" \\\n  -d '\(body)'"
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
        creatingClient = true
        clientError = nil
        Task {
            do {
                let created = try await state.api.createClient(name: name)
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
                let stream = await APIClient.shared.streamChat(
                    model: state.models.first(where: { $0.isLoaded })?.id ?? "qwen3.8-9b-distill",
                    messages: [ChatMessage(role: .user, content: "Reply with: connection ok")],
                    maxTokens: 24, reasoning: "none")
                for try await token in stream {
                    if firstToken == nil { firstToken = Date().timeIntervalSince(started) }
                    chars += token.count
                }
                let elapsed = Date().timeIntervalSince(started)
                testResult = String(format: "Streamed %d characters in %.2f s (first token %.2f s).", chars, elapsed, firstToken ?? 0)
            } catch {
                testResult = error.localizedDescription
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

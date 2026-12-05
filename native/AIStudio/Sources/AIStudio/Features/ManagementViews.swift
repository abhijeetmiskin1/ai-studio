import AppKit
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var state: AppState
    @State private var downloads: [DownloadsEnvelope.Item] = []
    @State private var storage: StorageEnvelope?
    @State private var refreshing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Downloads & Storage",
                    subtitle: "Hugging Face cache inventory & local disk footprint snapshot",
                    symbol: "arrow.down.circle.fill",
                    colors: [Theme.vizBlue, Theme.vizCyan],
                    badge: "\(downloads.count) cached"
                ) {
                    Button(refreshing ? "Refreshing…" : "Refresh snapshot") { refresh() }
                        .buttonStyle(QuietButtonStyle()).disabled(refreshing)
                }

                SectionCard(title: "Model cache") {
                    if downloads.isEmpty {
                        Text("No snapshot yet. Refresh to read the Hugging Face cache.")
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(downloads) { item in
                            HStack {
                                Text(item.model ?? "unknown").font(.system(size: 11)).lineLimit(1)
                                Spacer()
                                Text(item.size ?? "—").font(.system(size: 10.5)).monospacedDigit()
                                    .foregroundStyle(Theme.textSecondary)
                                StatusPill(text: (item.state ?? "—").uppercased(),
                                           color: item.state == "complete" ? Theme.success : Theme.warning)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    Text("Pause, resume and cancel are not exposed by the backend; they are intentionally absent rather than simulated.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Storage") {
                    if let storage, let values = storage.storage {
                        ForEach(values.keys.sorted(), id: \.self) { key in
                            HStack {
                                Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Text(values[key] ?? "").font(.system(size: 11, weight: .medium)).monospacedDigit()
                            }
                        }
                    } else {
                        Text("Storage snapshot unavailable.").font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let disk = storage?.disk {
                        HStack {
                            Text("Data volume free").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text(String(format: "%.1f GB", disk.freeGb ?? 0))
                                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        }
                    }
                    Text("Logical sizes and physical usage can differ; the two 27B checkpoints are distinct models, not duplicates.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .task { await load() }
    }

    private func load() async {
        downloads = (try? await APIClient.shared.downloads())?.downloads ?? []
        storage = try? await APIClient.shared.storage()
    }

    private func refresh() {
        refreshing = true
        Task {
            _ = await ServiceManager.shared.run(["downloads", "refresh"])
            await load()
            refreshing = false
        }
    }
}

struct IntegrationsView: View {
    @EnvironmentObject private var state: AppState
    @State private var testResult: String?
    @State private var mcpName: String?
    @State private var mcpScopes: [String] = []
    @State private var mcpFileMode: String?
    @State private var mcpError: String?
    @State private var mcpServers: [MCPServer] = []
    @State private var newMCPName = ""
    @State private var newMCPCommand = ""
    @State private var newMCPArgs = ""
    @State private var mcpStatus: String?

    private struct Integration: Identifiable {
        let id: String
        let name: String
        let endpoint: String
        let note: String
    }

    private var integrations: [Integration] {
        [
            Integration(id: "lm", name: "LM Studio / OpenAI SDK", endpoint: "http://127.0.0.1:1234/v1",
                        note: "Direct inference. Not scheduled by Studio."),
            Integration(id: "studio", name: "Studio API", endpoint: "http://127.0.0.1:17801",
                        note: "Jobs, models, calculator, RAG. Bearer token."),
            Integration(id: "gw", name: "Managed gateway", endpoint: "http://127.0.0.1:17807/v1",
                        note: "Chat completions with scheduling; opt-in."),
            Integration(id: "mcp", name: "MCP clients", endpoint: "stdio",
                        note: "integrations/mcp/studio_mcp.py (11 tools)."),
            Integration(id: "vantage", name: "Vantage", endpoint: "python adapter",
                        note: "integrations/vantage/vantage_adapter.py — unverified in production."),
            Integration(id: "actionmesh", name: "ActionMesh", endpoint: "receipt schema",
                        note: "integrations/actionmesh/receipt.schema.json."),
            Integration(id: "9router", name: "9Router / CC Switch / OpenCode", endpoint: "http://127.0.0.1:1234/v1",
                        note: "Add an OpenAI-compatible provider manually; no config was modified."),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Integrations & MCP",
                    subtitle: "Local stdio MCP servers, skill packs & preview-only client configs",
                    symbol: "puzzlepiece.extension.fill",
                    colors: [Theme.vizPurple, Theme.vizCyan],
                    badge: "\(mcpServers.count) MCP"
                )

                SectionCard(title: "MCP servers", subtitle: "Local stdio servers. Discovered tools become available in chat.") {
                    HStack(spacing: 6) {
                        TextField("name", text: $newMCPName).textFieldStyle(.roundedBorder).frame(width: 120)
                        TextField("command", text: $newMCPCommand).textFieldStyle(.roundedBorder).frame(width: 180)
                        TextField("args (space separated)", text: $newMCPArgs).textFieldStyle(.roundedBorder).frame(width: 220)
                        Button("Add") {
                            guard !newMCPName.isEmpty, !newMCPCommand.isEmpty else { return }
                            let args = newMCPArgs.split(separator: " ").map(String.init)
                            do { _ = try MCPRegistry.shared.add(name: newMCPName, command: newMCPCommand, args: args)
                                mcpServers = MCPRegistry.shared.list(); newMCPName = ""; newMCPCommand = ""; newMCPArgs = ""
                                mcpStatus = "Added. Discover tools to use it in chat."
                            } catch { mcpStatus = error.localizedDescription }
                        }.buttonStyle(GoldButtonStyle())
                    }
                    if let mcpStatus { Text(mcpStatus).font(.system(size: 10)).foregroundStyle(Theme.textSecondary) }
                    ForEach(mcpServers) { server in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(get: { server.enabled },
                                                     set: { MCPRegistry.shared.setEnabled(server.id, $0); mcpServers = MCPRegistry.shared.list() }))
                                .labelsHidden()
                            Text(server.name).font(.system(size: 11, weight: .medium))
                            Text(server.command).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text("\(MCPRegistry.shared.toolSpecs().filter { $0.serverID == server.id }.count) tools")
                                .font(.system(size: 9.5))
                            Button("Discover") { Task { await MCPToolBridge.shared.sync(); mcpServers = MCPRegistry.shared.list()
                                mcpStatus = "Discovered \(MCPRegistry.shared.toolSpecs().count) tools." } }
                                .buttonStyle(QuietButtonStyle())
                            Button("Remove") { Task { await MCPToolBridge.shared.stop(server.id); MCPRegistry.shared.remove(id: server.id); mcpServers = MCPRegistry.shared.list() } }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }

                SectionCard(title: "Skills & plugins", subtitle: "Local skill packs under candidate/skills. Read-only guidance for chat.") {
                    let skills = (try? FileManager.default.contentsOfDirectory(atPath:
                        NSHomeDirectory() + "/AppData/Ai studio/candidate/skills")) ?? []
                    if skills.isEmpty {
                        Text("No local skills installed. Drop a .md skill pack into candidate/skills.").font(.system(size: 10.5))
                    } else {
                        ForEach(skills, id: \.self) { s in Text(s).font(.system(size: 10.5, design: .monospaced)) }
                    }
                }

                .onAppear { mcpServers = MCPRegistry.shared.list() }

                SectionCard(title: "MCP connection", subtitle: "One stdio server for Claude Code, Claude Desktop and local agents") {
                    HStack(spacing: 6) {
                        Text("ai-studio mcp serve").font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("~/.local/bin/ai-studio mcp serve", forType: .string)
                            state.toast = "Copied MCP command"
                        } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                        Spacer()
                        if let mcpName {
                            StatusPill(text: mcpName, color: Theme.success)
                        } else if mcpCredentialPresent {
                            StatusPill(text: "credential present", color: Theme.success)
                        } else {
                            StatusPill(text: mcpError ?? "credential missing", color: Theme.warning)
                        }
                    }
                    Text("Credential: config/mcp_client_token, mode \(mcpCredentialMode ?? "—"). Tools are filtered by this client's scopes.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                    if !mcpScopes.isEmpty {
                        Text(mcpScopes.joined(separator: " · "))
                            .font(.system(size: 9)).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        Button("Copy Claude Code command") {
                            copy("claude mcp add --transport stdio --scope user ai-studio -- ~/.local/bin/ai-studio mcp serve")
                        }.buttonStyle(QuietButtonStyle())
                        Button("Copy Claude Desktop JSON") {
                            copy("""
                            {"mcpServers":{"ai-studio":{"command":"/Users/abhijeetmiskin/.local/bin/ai-studio","args":["mcp","serve"]}}}
                            """)
                        }.buttonStyle(QuietButtonStyle())
                        Button("Test credential") { Task { await loadMCPStatus() } }
                            .buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                    Text("These buttons copy configuration only. AI Studio does not write Claude, Cursor or other application configs without explicit approval. A cloud-assisted client may transmit tool arguments to its provider; local models still run locally.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Connect applications", subtitle: "Detected locally; configuration is preview-only") {
                    integrationRow("Claude Code", installed: FileManager.default.isExecutableFile(atPath: NSHomeDirectory() + "/.local/bin/claude"), detail: "CLI not found in ~/.local/bin; command preview provided.")
                    integrationRow("Claude Desktop", installed: FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Application Support/Claude/claude_desktop_config.json"), detail: "Config present. Merge the preview into mcpServers after approval.")
                    integrationRow("Cursor", installed: FileManager.default.fileExists(atPath: "/Applications/Cursor.app"), detail: "MCP-capable; config not modified.")
                    integrationRow("ZCode", installed: FileManager.default.fileExists(atPath: "/Applications/ZCode.app"), detail: "Installed; MCP config not modified.")
                    integrationRow("9Router / Vantage / ActionMesh", installed: false, detail: "Adapter/template only; unverified in production.")
                }

                SectionCard {
                    ForEach(integrations) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.name).font(.system(size: 12, weight: .medium))
                                Spacer()
                                Text(item.endpoint).font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(item.endpoint, forType: .string)
                                } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                            }
                            Text(item.note).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.vertical, 5)
                        Divider()
                    }
                    HStack(spacing: 8) {
                        Button("Test LM Studio") { test("http://127.0.0.1:1234/v1/models", token: false) }
                            .buttonStyle(QuietButtonStyle())
                        Button("Test Studio API") { test("http://127.0.0.1:17801/api/status", token: true) }
                            .buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                    if let testResult {
                        Text(testResult).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    }
                    Text("Production integrations remain unverified until exercised in their own applications.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .task { await loadMCPStatus() }
        .onAppear { Task { await loadMCPStatus() } }
    }

    private var mcpCredentialPresent: Bool {
        FileManager.default.fileExists(atPath: NSHomeDirectory() + "/AI-Studio/config/mcp_client_token")
    }

    private var mcpCredentialMode: String? {
        let path = NSHomeDirectory() + "/AI-Studio/config/mcp_client_token"
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mode = attrs[.posixPermissions] as? NSNumber else { return nil }
        return String(format: "%o", mode.intValue & 0o777)
    }

    private func integrationRow(_ name: String, installed: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(installed ? Theme.success : Theme.textSecondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11.5, weight: .medium))
                Text(detail).font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            StatusPill(text: installed ? "DETECTED" : "UNVERIFIED",
                       color: installed ? Theme.success : Theme.textSecondary)
        }
        .padding(.vertical, 4)
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        state.toast = "Copied configuration preview"
    }

    private func loadMCPStatus() async {
        let path = NSHomeDirectory() + "/AI-Studio/config/mcp_client_token"
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mode = attrs[.posixPermissions] as? NSNumber,
              let data = FileManager.default.contents(atPath: path),
              let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            mcpError = "credential missing"; return
        }
        mcpFileMode = String(format: "%o", mode.intValue & 0o777)
        var req = URLRequest(url: URL(string: "http://127.0.0.1:17801/api/whoami")!)
        req.timeoutInterval = 5
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (body, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200,
                  let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let name = obj["name"] as? String else {
                mcpError = "whoami HTTP \(code)"
                return
            }
            mcpName = name
            mcpScopes = obj["scopes"] as? [String] ?? []
            mcpError = nil
        } catch {
            mcpError = error.localizedDescription
        }
    }

    private func test(_ urlString: String, token: Bool) {
        guard let url = URL(string: urlString) else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        if token, let value = TokenStore.token() {
            req.setValue("Bearer \(value)", forHTTPHeaderField: "Authorization")
        }
        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                testResult = "\(urlString) → HTTP \(code), \(data.count) bytes"
            } catch {
                testResult = "\(urlString) → \(error.localizedDescription)"
            }
        }
    }
}

struct SecurityView: View {
    @EnvironmentObject private var state: AppState
    @State private var facts: [String: JSONValue] = [:]
    @State private var running = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Security & Boundaries",
                    subtitle: "Loopback-only isolation, Keychain storage, canonical path confinement & audit",
                    symbol: "lock.shield.fill",
                    colors: [Theme.vizGreen, Theme.vizCyan],
                    badge: "Loopback Only"
                )

                SectionCard(title: "Audit") {
                    if facts.isEmpty {
                        Text("No audit snapshot yet.").font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(facts.keys.sorted(), id: \.self) { key in
                            HStack(alignment: .top) {
                                Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                                    .frame(width: 180, alignment: .leading)
                                Text(factText(facts[key]))
                                    .font(.system(size: 10.5)).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Button(running ? "Running…" : "Run audit") { runAudit() }
                            .buttonStyle(QuietButtonStyle()).disabled(running)
                        Spacer()
                    }
                }

                SectionCard(title: "Boundaries") {
                    bullet("All services bind to 127.0.0.1; no LAN, tunnel or remote exposure is added.")
                    bullet("Model output is never executed as a shell command.")
                    bullet("Code generation runs only in the existing restricted sandbox.")
                    bullet("The application token lives in the macOS Keychain, not preferences or logs.")
                    bullet("Deleting models, stopping external services and destructive actions require explicit confirmation.")
                    bullet("Direct port 1234 bypasses Studio scheduling; this is documented, not hidden.")
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .task { await load() }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.seal").font(.system(size: 10))
                .foregroundStyle(Theme.gold).padding(.top, 1)
            Text(text).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func factText(_ value: JSONValue?) -> String {
        guard let value else { return "—" }
        switch value {
        case .string(let s): return s
        case .number(let n): return n.rounded() == n ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "—"
        case .array, .object:
            if let data = try? JSONEncoder().encode(value),
               let text = String(data: data, encoding: .utf8) { return text }
            return "—"
        }
    }

    private func load() async {
        if let env = try? await APIClient.shared.security(), let values = env.security {
            facts = values
        }
    }

    private func runAudit() {
        running = true
        Task {
            _ = await ServiceManager.shared.run(["security", "audit"])
            await load()
            running = false
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var prefs = PreferencesStore.shared
    @StateObject private var theme = ThemeState.shared
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Settings & Themes",
                    subtitle: "Customize visual themes (Classic Gold, Silver, RGB, Aurora), defaults & modes",
                    symbol: "gearshape.fill",
                    colors: [Theme.accent, Theme.vizPurple],
                    badge: theme.preset.title
                )

                SectionCard(title: "Appearance",
                            subtitle: "Theme and light/dark are independent; both are saved immediately.") {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(ThemePreset.allCases) { preset in
                            themeCard(preset)
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        Text("Appearance")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("Appearance", selection: $theme.appearance) {
                            ForEach(ThemeAppearance.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 280)
                        .accessibilityLabel("Appearance mode")
                        Spacer(minLength: 8)
                        Text(theme.effectiveDescription)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help("The appearance currently used by the app chrome")
                    }

                    Text("Classic Gold + Light stays light even when macOS is dark. Follow System hands chrome back to macOS; forced modes set the AppKit appearance deliberately.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        tokenSwatch("Background", Theme.background)
                        tokenSwatch("Content", Theme.content)
                        tokenSwatch("Surface", Theme.surface)
                        tokenSwatch("Sidebar", Theme.sidebar)
                        tokenSwatch("Accent", Theme.accent)
                        Spacer(minLength: 0)
                    }

                    Text("Normal text keeps at least 4.5:1 contrast in every theme and appearance. Status colours keep their meaning (green success, amber waiting, red failure); gold is reserved for selection and primary emphasis.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SectionCard(title: "Models") {
                    row("Default chat model") {
                        TextField("model", text: $prefs.prefs.defaultChatModel)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                    }
                    row("Default coding model") {
                        TextField("model", text: $prefs.prefs.defaultCodingModel)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                    }
                    row("Default vision model") {
                        TextField("model", text: $prefs.prefs.defaultVisionModel)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                    }
                    row("Default image model") {
                        TextField("model", text: $prefs.prefs.defaultImageModel)
                            .textFieldStyle(.roundedBorder).frame(width: 260)
                    }
                }

                SectionCard(title: "Inference") {
                    row("Reasoning") {
                        Picker("", selection: $prefs.prefs.reasoning) {
                            Text("none").tag("none"); Text("low").tag("low"); Text("medium").tag("medium")
                        }.labelsHidden().frame(width: 120)
                    }
                    row("Output limit") {
                        Stepper("\(prefs.prefs.maxTokens) tokens", value: $prefs.prefs.maxTokens,
                                in: 64...4096, step: 128).frame(width: 180)
                    }
                    row("Operating mode") {
                        Picker("", selection: Binding(
                            get: { state.status?.mode ?? "balanced" },
                            set: { value in Task { await state.setMode(value) } }
                        )) {
                            Text("eco").tag("eco"); Text("balanced").tag("balanced")
                            Text("power").tag("power"); Text("creative").tag("creative")
                        }.labelsHidden().frame(width: 140)
                    }
                }

                SectionCard(title: "Application") {
                    row("Keep services on quit") {
                        Toggle("", isOn: $prefs.prefs.keepServicesOnQuit).labelsHidden()
                    }
                    Text("Default: keep services running. Stopping Studio services never terminates LM Studio or external models.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                    row("Menu bar item") {
                        Text("Always available from the menu bar").font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                SectionCard(title: "Maintenance") {
                    HStack(spacing: 8) {
                        Button("Backup now") {
                            Task {
                                let result = await ServiceManager.shared.run(["backup"])
                                message = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }.buttonStyle(QuietButtonStyle())
                        Button("Open configuration") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory())
                                .appendingPathComponent("AI-Studio/config"))
                        }.buttonStyle(QuietButtonStyle())
                        Button("Open reports") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory())
                                .appendingPathComponent("AI-Studio/reports"))
                        }.buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                    if let message {
                        Text(message).font(.system(size: 10)).foregroundStyle(Theme.textSecondary).lineLimit(3)
                    }
                    Text("Rollback: restore the newest archive in ~/AI-Studio/backups with `ai-studio rollback`.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .frame(minWidth: 620, minHeight: 560)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            Spacer()
            content()
        }
    }

    // MARK: Appearance helpers

    /// One card per theme. The preview uses the real palette values for the
    /// effective appearance, so nothing here is simulated state.
    private func themeCard(_ preset: ThemePreset) -> some View {
        let selected = theme.preset == preset
        let values = preset.palette.values(dark: theme.effectiveIsDark)
        return Button {
            theme.preset = preset
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ThemeMiniPreview(values: values, spectrum: preset.palette.spectrum)
                    .frame(height: 56)
                HStack(spacing: 5) {
                    Text(preset.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.accent)
                    }
                    Spacer(minLength: 0)
                }
                Text(preset.subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Theme.separator,
                              lineWidth: selected ? 1.4 : 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Use \(preset.title): \(preset.subtitle)")
        .accessibilityLabel("\(preset.title) theme")
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func tokenSwatch(_ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color)
                .frame(height: 18)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.separator, lineWidth: 0.6))
            Text(label)
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 74)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) colour swatch")
    }

    /// Miniature window used by the theme cards: sidebar strip, a raised card,
    /// body lines and the theme's identity swatches.
    private struct ThemeMiniPreview: View {
        var values: PaletteValues
        var spectrum: [Color]

        var body: some View {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(values.accent)
                        .frame(width: 16, height: 3)
                    ForEach(0..<3, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(values.textSecondary.opacity(index == 0 ? 0.85 : 0.4))
                            .frame(width: index == 0 ? 18 : 14, height: 2.5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
                .frame(width: 36)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(values.sidebar)

                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(values.surface)
                        .frame(height: 15)
                        .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .strokeBorder(values.separator, lineWidth: 0.5))
                    HStack(spacing: 3) {
                        ForEach(Array(spectrum.prefix(6).enumerated()), id: \.offset) { _, color in
                            Circle().fill(color).frame(width: 4.5, height: 4.5)
                        }
                    }
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(values.textSecondary.opacity(0.55))
                        .frame(width: 44, height: 2.5)
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(values.textTertiary.opacity(0.7))
                        .frame(width: 30, height: 2.5)
                    Spacer(minLength: 0)
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(values.background)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(values.separator, lineWidth: 0.6))
            .accessibilityHidden(true)
        }
    }
}

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Help & Shortcuts",
                    subtitle: "Keyboard commands, service ports & architectural guarantees",
                    symbol: "questionmark.circle.fill",
                    colors: [Theme.vizBlue, Theme.accent]
                )
                SectionCard(title: "Keyboard") {
                    shortcut("⌘K", "Command palette")
                    shortcut("⌘R", "Refresh status")
                    shortcut("⌘N", "New chat")
                    shortcut("⇧⌘U", "Unload studio models")
                }
                SectionCard(title: "What this app does") {
                    Text("""
                    AI Studio is a native front end for the existing local backend. Every inference request goes through the studio scheduler, which enforces memory admission, model leases and cancellation. Nothing is sent to a cloud service.
                    """)
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                SectionCard(title: "Service map") {
                    Text("""
                    LM Studio 127.0.0.1:1234 · Studio API 17801 · Calculator 17806
                    Managed gateway 17807 (opt-in) · ACE-Step 8001 (opt-in)
                    """)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                }
                SectionCard(title: "Known limitations") {
                    Text("""
                    · Direct port 1234 bypasses Studio scheduling.
                    · The code sandbox denies network and home reads, but /etc stays readable and sandbox-exec is deprecated.
                    · Music vocals/lyrics and sound effects are unverified.
                    · 27B models cannot run alongside a normal desktop on 24 GB.
                    """)
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
    }

    private func shortcut(_ key: String, _ label: String) -> some View {
        HStack {
            Text(key).font(.system(size: 10.5, design: .monospaced))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 5))
            Text(label).font(.system(size: 11))
            Spacer()
        }
    }
}

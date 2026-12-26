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
                    title: "Downloads & Model Hub",
                    subtitle: "Download top models for Text, Coding, Image, Video, Voice, Transcription, Music & 3D by size range and Mac RAM",
                    symbol: "arrow.down.circle.fill",
                    colors: [Theme.vizBlue, Theme.vizCyan],
                    badge: "\(downloads.count) cached"
                ) {
                    Button(refreshing ? "Refreshing…" : "Refresh snapshot") { refresh() }
                        .buttonStyle(QuietButtonStyle()).disabled(refreshing)
                }

                TopHFRecommendationsSection()

                AllModelsDownloadHubView {
                    refresh()
                    Task { await state.refresh(full: true) }
                }

                SectionCard(title: "Model cache") {
                    if downloads.isEmpty {
                        Text("No snapshot yet. Refresh to read the Hugging Face cache.")
                            .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(downloads) { item in
                            HStack {
                                Text(item.model ?? "unknown").font(.system(size: 12.5)).lineLimit(1)
                                Spacer()
                                Text(item.size ?? "—").font(.system(size: 12)).monospacedDigit()
                                    .foregroundStyle(Theme.textSecondary)
                                StatusPill(text: (item.state ?? "—").uppercased(),
                                           color: item.state == "complete" ? Theme.success : Theme.warning)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    Text("Read-only snapshot of cached Hugging Face model files on disk.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Storage") {
                    if let storage, let values = storage.storage {
                        ForEach(values.keys.sorted(), id: \.self) { key in
                            HStack {
                                Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Text(values[key] ?? "").font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                            }
                        }
                    } else {
                        Text("Storage snapshot unavailable.").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let disk = storage?.disk {
                        HStack {
                            Text("Data volume free").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text(String(format: "%.1f GB", disk.freeGb ?? 0))
                                .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                        }
                    }
                    Text("Logical sizes and physical usage can differ; the two 27B checkpoints are distinct models, not duplicates.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
        .background(Color.clear)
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
    @State private var activeTab: PluginMarketplaceTab = .discover
    @State private var pluginSearch = ""
    @State private var cataloguePlugins: [PluginCatalogueItem] = []
    @State private var agentActivity: [AgentActivityItem] = []
    @State private var pluginToast: String?
    @State private var testResult: String?
    @State private var mcpName: String?
    @State private var mcpScopes: [String] = []
    @State private var mcpFileMode: String?
    @State private var mcpError: String?
    @State private var mcpServers: [MCPServer] = []
    @State private var mcpRuntimeStatus: [String: MCPServerRuntimeStatus] = [:]
    @State private var confirmingRemovalID: String?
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
            Integration(id: "studio", name: "Studio API", endpoint: "http://127.0.0.1:17802",
                        note: "Jobs, models, calculator, RAG. Bearer token."),
            Integration(id: "gw", name: "Managed gateway", endpoint: "http://127.0.0.1:17817/v1",
                        note: "Chat completions with scheduling; opt-in."),
            Integration(id: "mcp", name: "MCP clients", endpoint: "stdio",
                        note: "integrations/mcp/candidate/studio_mcp.py (36 tools + resources + prompts) + shuttrr (20 tools) + colab-mcp."),
            Integration(id: "vantage", name: "Vantage", endpoint: "python adapter",
                        note: "Python adapter for local Vantage client integration."),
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
                    title: "Plugins & Integrations",
                    subtitle: "Plugin marketplace, local stdio MCP servers, macOS Keychain accounts, permissions & agent activity",
                    symbol: "puzzlepiece.extension.fill",
                    colors: [Theme.vizPurple, Theme.vizCyan],
                    badge: "\(cataloguePlugins.filter { $0.installed }.count) plugins · \(mcpServers.count) MCP"
                ) {
                    Button("Refresh") { Task { await refreshAllIntegrations() } }
                        .buttonStyle(QuietButtonStyle())
                }

                Picker("Section", selection: $activeTab) {
                    ForEach(PluginMarketplaceTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if let pluginToast {
                    Text(PluginKeychainStore.redactSecrets(pluginToast))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }

                if activeTab == .discover {
                    PluginDiscoverSection(
                        plugins: cataloguePlugins,
                        searchText: $pluginSearch,
                        onInstall: { pid in Task { await installPlugin(pid) } },
                        onUninstall: { pid in Task { await uninstallPlugin(pid) } }
                    )
                } else if activeTab == .installed {
                    PluginInstalledSection(
                        plugins: cataloguePlugins,
                        onUninstall: { pid in Task { await uninstallPlugin(pid) } }
                    )
                } else if activeTab == .accounts {
                    PluginAccountsSection()
                } else if activeTab == .permissions {
                    PluginPermissionsSection(
                        plugins: cataloguePlugins,
                        onSetPermission: { pid, cat, lvl in Task { await updatePluginPermission(pid, cat, lvl) } }
                    )
                } else if activeTab == .activity {
                    PluginActivitySection(activity: agentActivity)
                } else if activeTab == .developer {
                    PluginDeveloperSection()
                } else {
                SectionCard(title: "MCP servers", subtitle: "Local stdio servers. Servers must be explicitly approved before discovered tools run in chat.") {
                    HStack(spacing: 6) {
                        TextField("name", text: $newMCPName).textFieldStyle(.roundedBorder).frame(width: 120)
                        TextField("/abs/path/to/executable", text: $newMCPCommand).textFieldStyle(.roundedBorder).frame(width: 180)
                        TextField("args (space separated)", text: $newMCPArgs).textFieldStyle(.roundedBorder).frame(width: 220)
                        Button("Add") {
                            guard !newMCPName.isEmpty, !newMCPCommand.isEmpty else { return }
                            let args = newMCPArgs.split(separator: " ").map(String.init)
                            do { _ = try MCPRegistry.shared.add(name: newMCPName, command: newMCPCommand, args: args)
                                mcpServers = MCPRegistry.shared.list(); newMCPName = ""; newMCPCommand = ""; newMCPArgs = ""
                                mcpStatus = "Added (unapproved). Click Approve, then Discover to expose tools in chat."
                            } catch { mcpStatus = error.localizedDescription }
                        }.buttonStyle(GoldButtonStyle())
                    }
                    if let mcpStatus { Text(mcpStatus).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary) }
                    ForEach(mcpServers) { server in
                        mcpServerRow(server)
                    }
                }

                SectionCard(title: "Skills & plugins", subtitle: "Local skill packs under candidate/skills. Read-only guidance for chat.") {
                    let skills = (try? FileManager.default.contentsOfDirectory(atPath:
                        StudioPaths.skillsRoot.path)) ?? []
                    if skills.isEmpty {
                        Text("No local skills installed. Drop a .md skill pack into candidate/skills.").font(.system(size: 12))
                    } else {
                        ForEach(skills, id: \.self) { s in Text(s).font(.system(size: 12, design: .monospaced)) }
                    }
                }

                .onAppear { Task { await refreshMCPRuntime() } }

                SectionCard(title: "MCP connection", subtitle: "One stdio server for Claude Code, Claude Desktop and local agents") {
                    HStack(spacing: 6) {
                        Text("ai-studio mcp serve").font(.system(size: 12, design: .monospaced))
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
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    if !mcpScopes.isEmpty {
                        Text(mcpScopes.joined(separator: " · "))
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        Button("Copy Claude Code command") {
                            copy("claude mcp add --transport stdio --scope user ai-studio -- ~/.local/bin/ai-studio mcp serve")
                        }.buttonStyle(QuietButtonStyle())
                        Button("Copy Claude Desktop JSON") {
                            let cliPath = StudioPaths.cliURL.path
                            copy("""
                            {"mcpServers":{"ai-studio":{"command":"\(cliPath)","args":["mcp","serve"]}}}
                            """)
                        }.buttonStyle(QuietButtonStyle())
                        Button("Test credential") { Task { await loadMCPStatus() } }
                            .buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                    Text("These buttons copy configuration only. AI Studio does not write Claude, Cursor or other application configs without explicit approval. A cloud-assisted client may transmit tool arguments to its provider; local models still run locally.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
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
                                Text(item.name).font(.system(size: 13, weight: .medium))
                                Spacer()
                                Text(item.endpoint).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(item.endpoint, forType: .string)
                                } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                            }
                            Text(item.note).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.vertical, 5)
                        Divider()
                    }
                    HStack(spacing: 8) {
                        Button("Test LM Studio") { test("http://127.0.0.1:1234/v1/models", token: false) }
                            .buttonStyle(QuietButtonStyle())
                        Button("Test Studio API") { test("http://127.0.0.1:17802/api/status", token: true) }
                            .buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                    if let testResult {
                        Text(testResult).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                    Text("Production integrations remain unverified until exercised in their own applications.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .task { await refreshAllIntegrations() }
        .onAppear { Task { await refreshAllIntegrations() } }
    }

    private func refreshAllIntegrations() async {
        await loadMCPStatus()
        await refreshMCPRuntime()
        if let summary = await PluginEcosystemClient.shared.fetchSummary() {
            cataloguePlugins = summary.catalogue.plugins
            agentActivity = summary.activity
        }
    }

    private func installPlugin(_ id: String) async {
        let ok = await PluginEcosystemClient.shared.install(pluginID: id)
        pluginToast = ok ? "Installed \(id). Configure permissions before use." : "Failed to install \(id)."
        await refreshAllIntegrations()
    }

    private func uninstallPlugin(_ id: String) async {
        let ok = await PluginEcosystemClient.shared.uninstall(pluginID: id)
        pluginToast = ok ? "Uninstalled \(id); user data preserved." : "Failed to uninstall \(id)."
        await refreshAllIntegrations()
    }

    private func updatePluginPermission(_ pid: String, _ cat: String, _ lvl: PluginApprovalLevel) async {
        let ok = await PluginEcosystemClient.shared.setPermission(pluginID: pid, category: cat, level: lvl)
        pluginToast = ok ? "Updated \(pid) [\(cat)] → \(lvl.label)." : "Failed to update permission."
        await refreshAllIntegrations()
    }

    private var mcpCredentialPath: String {
        StudioPaths.mcpTokenURL.path
    }

    private var mcpCredentialPresent: Bool {
        FileManager.default.fileExists(atPath: mcpCredentialPath)
    }

    private var mcpCredentialMode: String? {
        let path = mcpCredentialPath
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mode = attrs[.posixPermissions] as? NSNumber else { return nil }
        return String(format: "%o", mode.intValue & 0o777)
    }

    private func integrationRow(_ name: String, installed: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(installed ? Theme.success : Theme.textSecondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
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

    @ViewBuilder
    private func mcpServerRow(_ server: MCPServer) -> some View {
        // QA3-006 + Phase 4: explicit Colab state semantics & atomic registry persistence error handling
        let rt = mcpRuntimeStatus[server.id]
        let isLive = rt?.connected ?? false
        let isColab = server.id == "mcp-colab" || server.name.lowercased().contains("colab")
        let toolCount = MCPRegistry.shared.toolSpecs().filter { $0.serverID == server.id }.count
        let statusLabel: String = {
            if isLive {
                return isColab ? "PROTOCOL ONLY (UNPAIRED)" : "CONNECTED"
            }
            return rt?.lastError != nil ? "ERROR" : "DISCONNECTED"
        }()
        let statusColor: Color = {
            if isLive {
                return isColab ? Theme.warning : Theme.success
            }
            return rt?.lastError != nil ? Color.red : Theme.textSecondary
        }()
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(get: { server.enabled },
                                         set: { enabled in
                                             do {
                                                 try MCPRegistry.shared.setEnabled(server.id, enabled)
                                                 mcpServers = MCPRegistry.shared.list()
                                                 mcpStatus = enabled ? "Enabled \(server.name)." : "Disabled \(server.name)."
                                                 if !enabled { Task { await MCPToolBridge.shared.stop(server.id); await refreshMCPRuntime() } }
                                             } catch {
                                                 mcpServers = MCPRegistry.shared.list()
                                                 mcpStatus = "Error: \(error.localizedDescription)"
                                             }
                                         }))
                    .labelsHidden()
                Text(server.name).font(.system(size: 12.5, weight: .medium))
                StatusPill(text: statusLabel, color: statusColor)
                StatusPill(
                    text: server.approved ? "APPROVED" : "UNAPPROVED",
                    color: server.approved ? Theme.success : Theme.warning
                )
                if let ver = rt?.protocolVersion {
                    Text(ver).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text("\(toolCount) tools · \(rt?.resourceCount ?? 0) res · \(rt?.promptCount ?? 0) prompts")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                Button(isLive ? "Disconnect" : "Connect") {
                    Task {
                        if isLive {
                            await MCPToolBridge.shared.stop(server.id)
                            mcpStatus = "Disconnected \(server.name)."
                        } else {
                            await MCPToolBridge.shared.connect(server.id)
                            if let err = await MCPToolBridge.shared.lastError(for: server.id) {
                                mcpStatus = "\(server.name): \(err)"
                            } else if isColab {
                                mcpStatus = "\(server.name): local stdio protocol initialized only — browser pairing & notebook session NOT verified here."
                            } else {
                                mcpStatus = "Connected \(server.name)."
                            }
                        }
                        await refreshMCPRuntime()
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!server.approved || !server.enabled)
                Button("Restart") {
                    Task {
                        await MCPToolBridge.shared.restart(server.id)
                        await refreshMCPRuntime()
                        if let err = await MCPToolBridge.shared.lastError(for: server.id) {
                            mcpStatus = "\(server.name): \(err)"
                        } else if isColab {
                            mcpStatus = "Restarted \(server.name) local stdio process (browser still unpaired)."
                        } else {
                            mcpStatus = "Restarted & resynced \(server.name)."
                        }
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!server.approved || !server.enabled)
                Button(server.approved ? "Revoke" : "Approve") {
                    let next = !server.approved
                    do {
                        try MCPRegistry.shared.setApproved(server.id, next)
                        mcpServers = MCPRegistry.shared.list()
                        if !next {
                            Task { await MCPToolBridge.shared.stop(server.id); await refreshMCPRuntime() }
                            mcpStatus = "Revoked approval for \(server.name); stopped server."
                        } else {
                            mcpStatus = "Approved \(server.name). Click Connect to load tools."
                        }
                    } catch {
                        mcpServers = MCPRegistry.shared.list()
                        mcpStatus = "Error: \(error.localizedDescription)"
                    }
                }
                .buttonStyle(QuietButtonStyle())
                Button("Remove", role: .destructive) {
                    confirmingRemovalID = server.id
                }.buttonStyle(QuietButtonStyle())
                .confirmationDialog("Remove \(server.name)?", isPresented: Binding(
                    get: { confirmingRemovalID == server.id },
                    set: { presented in
                        if presented { confirmingRemovalID = server.id }
                        else if confirmingRemovalID == server.id { confirmingRemovalID = nil }
                    }
                )) {
                    Button("Remove Server", role: .destructive) {
                        Task {
                            do {
                                try MCPRegistry.shared.remove(id: server.id)
                                await MCPToolBridge.shared.stop(server.id)
                                mcpStatus = "Removed \(server.name)."
                            } catch {
                                mcpStatus = "Error: \(error.localizedDescription)"
                            }
                            await refreshMCPRuntime()
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This unregisters the MCP server from AI Studio. The server files are not deleted.")
                }
            }
            Text(server.command + (server.args.isEmpty ? "" : " " + server.args.joined(separator: " ")))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1).truncationMode(.middle)
            if isColab && isLive {
                Text("Local stdio process initialized only — browser pairing & notebook session require pairing in Google Colab.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warning)
                    .lineLimit(2)
            }
            if let err = rt?.lastError, !isLive {
                Text("Error: \(err)")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }

    private func refreshMCPRuntime() async {
        let list = MCPRegistry.shared.list()
        var snap: [String: MCPServerRuntimeStatus] = [:]
        for srv in list {
            snap[srv.id] = await MCPToolBridge.shared.statusSnapshot(for: srv.id)
        }
        mcpServers = list
        mcpRuntimeStatus = snap
    }

    private func loadMCPStatus() async {
        let path = mcpCredentialPath
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mode = attrs[.posixPermissions] as? NSNumber,
              let data = FileManager.default.contents(atPath: path),
              let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            mcpError = "credential missing"; return
        }
        mcpFileMode = String(format: "%o", mode.intValue & 0o777)
        var req = URLRequest(url: URL(string: "http://127.0.0.1:17802/api/whoami")!)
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
                        Text("No audit snapshot yet.").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        ForEach(facts.keys.sorted(), id: \.self) { key in
                            HStack(alignment: .top) {
                                Text(auditLabel(for: key))
                                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                                    .frame(width: 190, alignment: .leading)
                                Text(factText(facts[key]))
                                    .font(.system(size: 12)).textSelection(.enabled)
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
        .background(Color.clear)
        .task { await load() }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.seal").font(.system(size: 11.5))
                .foregroundStyle(Theme.gold).padding(.top, 1)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func auditLabel(for key: String) -> String {
        let overrides: [String: String] = [
            "api_bind": "API Bind",
            "filevault": "FileVault",
            "lmstudio_bind": "LM Studio Bind",
            "sip": "SIP (System Integrity)",
            "mcp_bind": "MCP Bind",
            "lan_exposure": "LAN Exposure",
            "token_permissions": "Token Permissions",
            "keychain_token": "Keychain Token"
        ]
        if let mapped = overrides[key.lowercased()] { return mapped }
        return key.replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { word -> String in
                let low = word.lowercased()
                if ["api", "mcp", "sip", "lan", "tls", "ssl", "http"].contains(low) { return low.uppercased() }
                if low == "lmstudio" { return "LM Studio" }
                if low == "filevault" { return "FileVault" }
                return word.capitalized
            }
            .joined(separator: " ")
    }

    private func factText(_ value: JSONValue?) -> String {
        guard let value else { return "—" }
        switch value {
        case .string(let s):
            if s.lowercased() == "disabled" { return "Disabled" }
            if s.lowercased() == "enabled" { return "Enabled" }
            if s == "-rw-------" { return "Owner read/write (0600)" }
            return s
        case .number(let n): return n.rounded() == n ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "Enabled" : "Disabled"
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Settings",
                    subtitle: "Appearance mode, model defaults, inference limits & workspace folders",
                    symbol: "gearshape.fill",
                    colors: [Theme.accent, Theme.vizPurple],
                    badge: theme.appearance.title
                )

                SectionCard(title: "Appearance",
                            subtitle: "Choose Light, Dark, or Follow System. Saved immediately.") {
                    HStack(spacing: 12) {
                        Text("Appearance")
                            .font(.system(size: 12.5))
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
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help("The appearance currently used by the app chrome")
                    }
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
                            Text("None").tag("none"); Text("Low").tag("low"); Text("Medium").tag("medium")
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
                            Text("Eco").tag("eco"); Text("Balanced").tag("balanced")
                            Text("Power").tag("power"); Text("Creative").tag("creative")
                        }.labelsHidden().frame(width: 140)
                    }
                }

                SectionCard(title: "Application") {
                    row("Keep services on quit") {
                        Toggle("", isOn: $prefs.prefs.keepServicesOnQuit).labelsHidden()
                    }
                    Text("Default: keep services running. Stopping Studio services never terminates LM Studio or external models.")
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    row("Menu bar item") {
                        Text("Always available from the menu bar").font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                SectionCard(title: "Workspace folders") {
                    HStack(spacing: 8) {
                        Button("Open configuration") {
                            NSWorkspace.shared.open(StudioPaths.configRoot)
                        }.buttonStyle(QuietButtonStyle())
                        Button("Open reports") {
                            NSWorkspace.shared.open(StudioPaths.reportsRoot)
                        }.buttonStyle(QuietButtonStyle())
                        Spacer()
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .frame(minWidth: 620, minHeight: 560)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            Spacer()
            content()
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
                    AI Studio runs AI models privately on your Mac. Every request passes through the local scheduler, which manages memory headroom, model leases, and cancellation automatically — nothing leaves your device.
                    """)
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                SectionCard(title: "Service map") {
                    Text("""
                    LM Studio 127.0.0.1:1234 · Studio API 17802 · Calculator 17809
                    Managed gateway 17817 (opt-in) · Compute 17810 · ACE-Step 8001 (opt-in)
                    """)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                }
                SectionCard(title: "Known limitations") {
                    Text("""
                    · Connecting directly to port 1234 bypasses AI Studio scheduling and RAM guards.
                    · The local code sandbox blocks network access and home-folder reads.
                    · Music vocals and sound effects are experimental.
                    · Large 27B+ models need 32 GB+ unified memory or Eco / Low-RAM mode to run smoothly alongside desktop apps.
                    """)
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }

    private func shortcut(_ key: String, _ label: String) -> some View {
        HStack {
            Text(key).font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 5))
            Text(label).font(.system(size: 12.5))
            Spacer()
        }
    }
}

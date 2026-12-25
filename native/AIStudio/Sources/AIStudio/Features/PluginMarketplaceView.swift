import AppKit
import SwiftUI

/// Phase B — Native macOS Plugins & Integrations Marketplace Sections.
/// Embedded cleanly inside `IntegrationsView` alongside the existing MCP Servers view
/// (reusing `MCPRegistry` without duplicating MCP lifecycle management).
enum PluginMarketplaceTab: String, CaseIterable, Identifiable {
    case discover = "Discover"
    case installed = "Installed"
    case mcpServers = "MCP Servers"
    case accounts = "Connected Accounts"
    case permissions = "Permissions"
    case activity = "Activity"
    case developer = "Developer"

    var id: String { rawValue }
}

struct PluginDiscoverSection: View {
    let plugins: [PluginCatalogueItem]
    @Binding var searchText: String
    let onInstall: (String) -> Void
    let onUninstall: (String) -> Void

    private var filtered: [PluginCatalogueItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return plugins }
        return plugins.filter {
            $0.name.lowercased().contains(q)
                || $0.description.lowercased().contains(q)
                || $0.category.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
        }
    }

    private func formatTrustTier(_ raw: String) -> String {
        switch raw.lowercased() {
        case "verified_native": return "Verified Native"
        case "official_external": return "Official External"
        case "community": return "Community"
        case "local_custom": return "Local Custom"
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func formatSnakeLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "stdio": return "Stdio"
        case "streamable_http": return "Streamable HTTP"
        case "web_research": return "Web Research"
        case "web_fetch": return "Web Fetch"
        case "network_search": return "Web Search"
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var body: some View {
        SectionCard(title: "Discover Plugins & Integrations",
                    subtitle: "Local-first verified catalog. Sensitive permissions default to Denied until explicitly approved.") {
            TextField("Search Parallel Search, DuckDuckGo, Playwright, fetch, GitHub, filesystem, SQLite…", text: $searchText)
                .textFieldStyle(.roundedBorder)
            if filtered.isEmpty {
                Text("No matching plugins found in the local catalog.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(filtered) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(item.name).font(.system(size: 12.5, weight: .semibold))
                            StatusPill(text: formatTrustTier(item.trustTier),
                                       color: item.trustTier == "verified_native" ? Theme.success : (item.trustTier == "official_external" ? Theme.vizBlue : Theme.warning))
                            StatusPill(text: "v\(item.version)", color: Theme.textSecondary)
                            StatusPill(text: item.runtimeReady ? "Ready" : "Runtime Missing",
                                       color: item.runtimeReady ? Theme.success : Theme.warning)
                            Spacer()
                            if item.installed {
                                Button("Uninstall") { onUninstall(item.id) }
                                    .buttonStyle(QuietButtonStyle())
                            } else {
                                Button("Install") { onInstall(item.id) }
                                    .buttonStyle(GoldButtonStyle())
                                    .disabled(!item.runtimeReady)
                            }
                        }
                        Text(item.description)
                            .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            Text("Category: \(formatSnakeLabel(item.category))")
                            Text("Transport: \(formatSnakeLabel(item.transport))")
                            Text("Permissions: \(item.permissions.map { formatSnakeLabel($0) }.joined(separator: ", "))")
                            if let caps = item.capabilities, !caps.isEmpty {
                                Text("· \(caps.count) \(caps.count == 1 ? "tool" : "tools")")
                            }
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
        }
    }
}

struct PluginInstalledSection: View {
    let plugins: [PluginCatalogueItem]
    let onUninstall: (String) -> Void

    private var installed: [PluginCatalogueItem] { plugins.filter { $0.installed } }

    var body: some View {
        SectionCard(title: "Installed Plugins",
                    subtitle: "Active integrations registered with the Unified Tool Gateway.") {
            if installed.isEmpty {
                Text("No marketplace plugins installed yet. Use the Discover tab to install Web Fetch, Web Search, GitHub, Filesystem, Terminal, or SQLite.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(installed) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.name).font(.system(size: 12, weight: .medium))
                                StatusPill(text: item.enabled ? "ENABLED" : "DISABLED",
                                           color: item.enabled ? Theme.success : Theme.warning)
                                if item.needsPermissionReapproval == true {
                                    StatusPill(text: "REAPPROVAL NEEDED", color: Color.red)
                                }
                            }
                            Text("v\(item.installedVersion ?? item.version) · \(item.id) · \((item.capabilities ?? []).count) tools")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button("Uninstall", role: .destructive) { onUninstall(item.id) }
                            .buttonStyle(QuietButtonStyle())
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
    }
}

struct PluginAccountsSection: View {
    @State private var selectedPlugin = "parallel-search"
    @State private var envKey = "PARALLEL_API_KEY"
    @State private var secretInput = ""
    @State private var statusMessage: String?
    @State private var refreshTick = 0

    private let knownAccounts: [(plugin: String, key: String, label: String)] = [
        ("parallel-search", "PARALLEL_API_KEY", "Parallel Search MCP (Optional — Free Without Key)"),
        ("studio-github", "GITHUB_TOKEN", "GitHub Personal Access Token (Read-Only)"),
        ("studio-web-search", "BRAVE_API_KEY", "Brave Search API (Optional Legacy)"),
    ]

    var body: some View {
        SectionCard(title: "Connected Accounts & macOS Keychain",
                    subtitle: "Secrets are stored exclusively in the macOS Keychain (kSecAttrAccessibleWhenUnlockedThisDeviceOnly). Plaintext keys are never written to SQLite or displayed.") {
            ForEach(knownAccounts, id: \.key) { acct in
                let stored = PluginKeychainStore.shared.exists(pluginID: acct.plugin, envKey: acct.key)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(acct.label).font(.system(size: 11.5, weight: .medium))
                        Text("Plugin: \(acct.plugin) · Key: \(acct.key) · Backend: macOS Keychain")
                            .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    StatusPill(text: stored ? "IN KEYCHAIN" : "NOT CONFIGURED",
                               color: stored ? Theme.success : Theme.textSecondary)
                    if stored {
                        Button("Remove", role: .destructive) {
                            do {
                                try PluginKeychainStore.shared.delete(pluginID: acct.plugin, envKey: acct.key)
                                statusMessage = "Removed \(acct.key) for \(acct.plugin) from macOS Keychain."
                                refreshTick += 1
                            } catch {
                                statusMessage = error.localizedDescription
                            }
                        }.buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(.vertical, 4)
                .id("\(acct.plugin)-\(acct.key)-\(refreshTick)")
                Divider()
            }

            HStack(spacing: 8) {
                Picker("Plugin", selection: $selectedPlugin) {
                    Text("parallel-search").tag("parallel-search")
                    Text("studio-github").tag("studio-github")
                    Text("studio-web-search").tag("studio-web-search")
                }.labelsHidden().frame(width: 170)
                TextField("ENV_KEY", text: $envKey).textFieldStyle(.roundedBorder).frame(width: 140)
                SecureField("Paste secret value (stored in Keychain)", text: $secretInput)
                    .textFieldStyle(.roundedBorder)
                Button("Save to Keychain") {
                    do {
                        try PluginKeychainStore.shared.save(pluginID: selectedPlugin, envKey: envKey, secret: secretInput)
                        secretInput = ""
                        statusMessage = "Saved \(envKey) for \(selectedPlugin) in macOS Keychain."
                        refreshTick += 1
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let statusMessage {
                Text(PluginKeychainStore.redactSecrets(statusMessage))
                    .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

struct PluginPermissionsSection: View {
    let plugins: [PluginCatalogueItem]
    let onSetPermission: (String, String, PluginApprovalLevel) -> Void

    var body: some View {
        SectionCard(title: "Fine-Grained Permissions (Deny-by-Default)",
                    subtitle: "Enforced independently inside the Unified Tool Gateway. Models and untrusted web content cannot elevate permissions.") {
            ForEach(plugins) { plugin in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(plugin.name).font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Text(plugin.id).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(plugin.permissions, id: \.self) { perm in
                        let currentRaw = plugin.permissionsState?[perm] ?? "denied"
                        let current = PluginApprovalLevel(rawValue: currentRaw) ?? .denied
                        HStack {
                            Text(perm).font(.system(size: 10.5, design: .monospaced))
                            Spacer()
                            Picker("", selection: Binding(
                                get: { current },
                                set: { next in onSetPermission(plugin.id, perm, next) }
                            )) {
                                ForEach(PluginApprovalLevel.allCases) { level in
                                    Text(level.label).tag(level)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 390)
                        }
                    }
                }
                .padding(.vertical, 5)
                Divider()
            }
        }
    }
}

struct PluginActivitySection: View {
    let activity: [AgentActivityItem]

    var body: some View {
        SectionCard(title: "Unified Agent & Tool Activity",
                    subtitle: "Redacted audit trail attributed by request ID, model, plugin, permission decision, and execution status.") {
            if activity.isEmpty {
                Text("No tool executions recorded yet.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(activity) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(row.toolName).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            StatusPill(text: row.status.uppercased(),
                                       color: row.status == "ok" ? Theme.success : (row.status == "denied" ? Theme.warning : Color.red))
                            StatusPill(text: row.policyDecision, color: Theme.textSecondary)
                            Spacer()
                            Text("\(row.durationMS) ms").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                        }
                        Text("Plugin: \(row.pluginID) · Model: \(row.modelID ?? "—") · Perm: \(row.permissionCategory) · Req: \(row.requestID ?? "—")")
                            .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        if let err = row.errorMessage, !err.isEmpty {
                            Text(PluginKeychainStore.redactSecrets(err))
                                .font(.system(size: 9.5)).foregroundStyle(Color.red)
                        }
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
    }
}

struct PluginDeveloperSection: View {
    @State private var manifestText = """
    {
      "schema_version": "1.0",
      "id": "custom-local-demo",
      "name": "Custom Local Demo MCP",
      "version": "1.0.0",
      "trust_tier": "local_custom",
      "transport": "stdio",
      "command": ["python3", "integrations/mcp/servers/web_fetch_mcp.py"],
      "permissions": ["web_fetch"],
      "default_policy": "denied",
      "auto_approve": false
    }
    """
    @State private var validationResult: String?
    @State private var validationOK = false

    var body: some View {
        SectionCard(title: "Developer Manifest Inspector & Validator",
                    subtitle: "Validate local plugin manifests against schema 1.0 before registration. Shell wrappers and plaintext secrets are rejected.") {
            TextEditor(text: $manifestText)
                .font(.system(size: 10.5, design: .monospaced))
                .frame(height: 170)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.separator, lineWidth: 0.7))
            HStack(spacing: 8) {
                Button("Validate Manifest") {
                    Task {
                        let (ok, msg) = await PluginEcosystemClient.shared.validateManifestJSON(manifestText)
                        validationOK = ok
                        validationResult = msg
                    }
                }.buttonStyle(GoldButtonStyle())
                if let validationResult {
                    StatusPill(text: validationOK ? "VALID" : "REJECTED", color: validationOK ? Theme.success : Color.red)
                    Text(validationResult).font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
        }
    }
}

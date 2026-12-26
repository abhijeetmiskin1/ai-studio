# Phase B — Plugin Marketplace, Manifests & Installation Lifecycle

## 1. Core Entity Distinction
- **Plugin**: Installable versioned package in `integrations/plugins/catalogue.json` (`schema_version: "1.0"`).
- **MCP Server**: Process implementing stdio or Streamable HTTP MCP protocol (`integrations/mcp/hub.py` + `MCPRegistry.swift`).
- **Connector / Account**: Authenticated external service reference stored in macOS Keychain (`KeychainStore.swift` + `studio_plugin_credentials`).
- **Tool / Resource / Prompt**: Capabilities dynamically discovered and normalized through `ToolGateway`.

## 2. Manifest Validation & Lifecycle (`integrations/plugins/registry.py`)
- Rejects: invalid IDs, unsupported schema versions, interactive shell runners (`sh`, `bash`, `zsh`, `cmd`), command metacharacters, non-loopback HTTP endpoints, unknown permission categories, non-native `auto_approve=true`, dangerous default-allow policies, and embedded plaintext secrets.
- Lifecycle: `DISCOVER -> INSPECT -> VALIDATE -> CHECK RUNTIME -> INSTALL -> SYNC MCP -> CONFIGURE -> ENABLE`.
- **Upgrade Permission-Change Reapproval**: Upgrading a plugin that adds any new permission automatically disables it and sets `needs_permission_reapproval=1` until the owner explicitly reapproves.
- **Rollback & Uninstall**: `rollback_plugin()` restores the previous manifest and digest; `uninstall_plugin()` removes registration and permissions while preserving user data.

## 3. Native macOS Marketplace UI (`IntegrationsView` + `PluginMarketplaceView.swift`)
Seven unified tabs inside `Integrations` (preserving `Workspace.allCases.count == 32`):
1. **Discover** (search, trust tier badges, runtime readiness, install/uninstall)
2. **Installed** (enabled/disabled/reapproval state, tool count)
3. **MCP Servers** (reuses existing `MCPRegistry` & `MCPToolBridge` with Colab unpaired semantics intact)
4. **Connected Accounts** (macOS Keychain status, SecureField entry, zero plaintext display)
5. **Permissions** (5-level segmented controls per plugin permission)
6. **Activity** (redacted `agent_tool_executions` audit log)
7. **Developer** (live schema 1.0 manifest validator)

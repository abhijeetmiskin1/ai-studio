# GEMINI.md — Gemini Engineering Context for AI Studio

Follow all architectural invariants and non-negotiable rules in `AGENTS.md`.

## Key Workspace Paths
- **Native macOS SwiftUI App**: `native/AIStudio/Sources/AIStudio/`
  - `Core/KeychainStore.swift` — Security.framework Keychain store for plugin credentials.
  - `Core/PluginModels.swift` — Plugin catalogue, 5-level approval model, SSRF guard, CLI bridge.
  - `Features/PluginMarketplaceView.swift` + `Features/ManagementViews.swift` (`IntegrationsView`) — Unified 7-tab **Plugins & Integrations** marketplace reusing `MCPRegistry`.
  - `Core/RemediationUnitTests.swift` — Standalone `--unit-tests` runner (23 checks).
- **Python Plugin, MCP & Agent Runtime**:
  - `integrations/plugins/{security.py, registry.py, keychain.py, catalogue.json}`
  - `integrations/mcp/servers/{_stdio_server.py, web_fetch_mcp.py, web_search_mcp.py, browser_mcp.py, github_mcp.py, filesystem_mcp.py, terminal_mcp.py, sqlite_mcp.py}`
  - `integrations/agent/{gateway.py, runtime.py}`
  - `integrations/platform/v1_routes.py` & `integrations/nextgen_cli.py`
- **PLI Knowledge Base**: `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md`

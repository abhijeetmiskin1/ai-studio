# Phase M — 03 Architecture and Execution Paths

## 1. Primary Control & Data Planes

1. **Native macOS UI (`native/AIStudio/Sources/AIStudio/`):** SwiftUI app (`arm64`, 32 workspaces) communicating with:
   - Studio API (`localhost:17802`) via `APIClient.swift` for status, models, assets, jobs, and `POST /api/v1/tools/execute`.
   - LM Studio (`localhost:1234`) directly for OpenAI-compatible `/v1/models` and `/v1/chat/completions` streaming inference, plus live endpoint health probing (`APIServerView.swift`, `PerformanceView.swift`).
   - Python NextGen/Plugin CLI (`integrations/nextgen_cli.py`) via hardened `NextGenSubprocessRunner` (`NextGenClient.swift`) and `PluginEcosystemClient` (`PluginModels.swift`).
2. **Central Python Security & Tool Boundary:**
   - `scripts/studio_api.py` + `integrations/platform/v1_routes.py` -> `integrations/agent/gateway.py` (`ToolGateway`) -> `integrations/mcp/hub.py` (`MCPHub`) + `integrations/plugins/registry.py` (`PluginRegistry`).
   - All `MCPToolBridge` calls from Chat/Agent route through `POST /api/v1/tools/execute` with fail-closed auth, scope, cryptographic approval token validation, atomic sliding-window rate limits, secret redaction, and dual durable SQLite audit (`agent_tool_executions` + `mcp_audit_log`).
3. **Dedicated / Scoped Subprocess Bridges (Audited in Full):**
   - `MCPStdioClient` / `MCPStreamableHTTPClient` (`MCPToolBridge.swift`): Used strictly for server capability discovery (`tools/list`, `resources/list`, `prompts/list`); never invoked for `tools/call` by `actor MCPToolBridge.call(...)`.
   - `ColabMCPClient.swift`: Dedicated stateful stdio bridge to `colab-mcp` (`open_colab_browser_connection` owns its local WebSocket listener and browser pairing token). Disclosed explicitly as outside `ToolGateway`.
   - `KaggleClient.swift`, `ColabClient.swift`, `ComputeClient.swift`, `HostedChatClient.swift`, `ServiceManager.swift`, `TrainingStudioView.swift`: Specialized local CLI/service wrappers audited in `04_SECURITY_ACCEPTANCE.md`.

## 2. Database & Process Ownership

- `registry/studio.db`: Canonical SQLite database (`user_version=16`, 40 tables, `quick_check=ok`, SHA-256 `9734a341...`).
- `candidate/registry/studio.db`: Separate candidate runtime DB (`user_version=0`, 0 tables, `quick_check=ok`); active WAL checkpointing observed from live Studio API `PID 91160`.
- All 18 automated regression suites isolate to per-suite temporary SQLite files via `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB`.

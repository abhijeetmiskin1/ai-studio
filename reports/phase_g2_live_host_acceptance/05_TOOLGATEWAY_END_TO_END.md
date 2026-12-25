# 05 — Real ToolGateway End-to-End Dispatch

- **Model/UI -> ToolGateway -> Live Studio API (`17802`) Workflow**: `BLOCKED BY ENVIRONMENT` (WindowServer GUI and `127.0.0.1:17802` loopback HTTP unavailable).
- **Real Stdio `ToolGateway` -> `MCPHub` -> `mcp-local-studio` Dispatch (Isolated DB)**:
  - Tool: `mcp__mcp-local-studio__list_capabilities`
  - Server: `mcp-local-studio` (`integrations/mcp/candidate/studio_mcp.py`)
  - Input: `{}`
  - Reached `ToolGateway`: `YES`
  - Permission check ran: `YES` (`policy_decision: "allow_plugin"`)
  - Real stdio server received call: `YES`
  - Actual result: `ok=False, code="TOOL_ERROR"` with server text `"candidate studio API unreachable or MCP credential invalid"` (honest error propagation; never rejected as `UNKNOWN_TOOL` and never converted into fake success).
  - Audit outcome: `audit_recorded: True`, `mcp_audit_id: True` (correlated across `agent_tool_executions` and `mcp_audit_log`).

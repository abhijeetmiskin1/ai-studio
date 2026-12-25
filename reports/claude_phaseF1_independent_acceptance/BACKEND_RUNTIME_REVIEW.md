# Phase F.1 Backend Runtime & MCP Protocol Review

## Python Backend Resolution (`VERIFIED`)
- `PluginModels.swift:159` and `NextGenClient.swift:10` both invoke `/usr/bin/python3` against `$HOME/AppData/Ai studio/integrations/nextgen_cli.py` using `Process.arguments` (zero shell interpolation; spaces in `"Ai studio"` handled safely).
- Zero `.py` files are bundled in `AI Studio 1.7.0-phaseE-mcp-verified.app`; Phase E.1 changes in `integrations/agent/runtime.py` are loaded directly from the repository at runtime.

## MCP Protocol-Version Discrepancy Assessment (`Info — Not a Defect`)
- **Observation:** Native `studio-*` servers and `mcp-local-studio` negotiate `2025-11-25` (or `2026-07-28` via `server/discover`), whereas `mcp-shuttrr` (`candidate/environments/shuttrr/shutter/mcp_server.py`) responds with `2025-06-18`.
- **Root Cause & Interoperability Analysis:** `integrations/mcp/hub.py` lines 441–492 send `server/discover` (`2026-07-28`) and `initialize` (`2025-11-25`), then accept the server's negotiated `protocolVersion` (`by_id[2]["result"].get("protocolVersion", "2025-11-25")`). Per MCP specification version negotiation, a server returning its latest supported protocol version (`2025-06-18`) is valid negotiation, and `MCPHub` cleanly stores `protocol_version='2025-06-18'` and completes `tools/list` (`20` tools), `resources/list`, and `prompts/list`. **Severity: Info (legitimate version negotiation; no interoperability break observed).**

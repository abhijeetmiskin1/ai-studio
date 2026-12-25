# 08 — `mcp-local-studio` & `mcp-shuttrr` Acceptance

- **`mcp-local-studio`** (`integrations/mcp/candidate/studio_mcp.py`, `v1.7.0`):
  - Live stdio startup: `PASS` (`2026-07-28`, `133 ms`, `36` tools, `4` resources, `3` prompts).
  - `ToolGateway` dispatch: Reached subprocess, correlated audit IDs, honestly surfaced `candidate studio API unreachable or MCP credential invalid` because `127.0.0.1:17802` is unavailable in sandbox (`BLOCKED BY ENVIRONMENT` for live API payload).
- **`mcp-shuttrr`** (`integrations/mcp/shuttrr_mcp.py`):
  - Live stdio startup: `PASS` (`2025-06-18`, `159 ms`, `20` tools).
  - Live read-only call against Shuttrr backend: `BLOCKED BY ENVIRONMENT` (`SHUTTER_URL`/`SHUTTER_API_KEY` & loopback/network unavailable; zero side effects triggered).

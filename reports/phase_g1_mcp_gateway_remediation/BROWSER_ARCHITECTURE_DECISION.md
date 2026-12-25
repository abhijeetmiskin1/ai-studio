# Phase G.1 — Honest Browser Architecture Decision (`G1-004`)

- **Architectural Truth**: `studio-browser` (`integrations/mcp/servers/browser_mcp.py`) is an isolated session-state & SSRF validation manager without a wired Chromium engine.
- **Metadata & Runtime Honesty**:
  - `catalogue.json`: `studio-browser` explicitly marked `engine_wired: false`.
  - `ToolGateway`: All 4 `studio-browser` tools (`browser_status`, `browser_open_session`, `browser_navigate`, `browser_close_session`) are registered; `browser_navigate` is explicitly marked `execution_capable: False` in `discover_tools()` and fails honestly with `BROWSER_RUNTIME_BLOCKED` or `BROWSER_ENGINE_NOT_WIRED` (never faking navigation success or mutating tab URLs).
  - Live browser automation is delegated to optional `playwright-browser-official` (`npx -y @playwright/mcp@latest --headless`) once Node.js 20+ is installed on the host.

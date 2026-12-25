# Host & Native GUI Acceptance Status (Phase G)

## 1. Native Binary & Subprocess Verification (VERIFIED)
- **Candidate:** `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app`
- **Executable SHA-256:** `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`
- **Native Unit Tests (`--unit-tests`):** **42/42 PASSED** (`rc=0`), confirming `QA-F1-001` (`NextGenSubprocessRunner` concurrent stdout/stderr draining, timeout enforcement, and `SIGTERM`/`SIGKILL` cleanup) is live in the compiled `arm64` binary.

## 2. Interactive GUI Acceptance (BLOCKED — Headless Sandbox)
- **Probe:** `screencapture -x /tmp/phase_g_probe.png` returned `could not create image from display` (`rc=1`).
- **Impact:** Live visual verification of the native macOS UI — including Plugins & Integrations view, MCP server connection badges, approval prompt cards, Activity/Audit log viewer, and Keychain credential flows — **cannot be performed** from this sandboxed shell.
- **Status:** **`BLOCKED`** (not `VERIFIED`). Must be executed directly on the host macOS desktop session with WindowServer access.

## 3. Live Host Daemon & External Integration Acceptance (BLOCKED — Offline Sandbox)
The following host-only checks remain **unverified** and must be run in an unsandboxed host terminal with running daemons and credentials:
1. Start Studio Candidate API (`127.0.0.1:17802`) + Compute Fabric (`127.0.0.1:17810`) and execute real read-only `mcp-local-studio` tools (`list_capabilities`, `list_unified_models`, `calculate`, `studio://status`).
2. Start LM Studio (`127.0.0.1:1234`) and verify live model-to-tool calling through `ToolGateway` (after fixing the `mcp__*` dispatch gap).
3. Start Shuttrr (`127.0.0.1:8484`) and verify `shuttrr_status`, `list_models`, and `get_memory`.
4. With outbound internet + `BRAVE_API_KEY` (Keychain or env) + optional `GITHUB_TOKEN`, verify live `studio-web-fetch` (`fetch_url`), `studio-web-search` (`web_search`, `news_search`), and `studio-github` (`github_repo_info`, `github_read_file`).
5. Optionally install Node.js 20+ (`brew install node`) to verify `playwright-browser-official` (`npx -y @playwright/mcp@latest --headless`).

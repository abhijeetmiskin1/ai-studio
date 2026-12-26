# AI Studio 1.5.35 — MCP Ecosystem Phase 3 Owner Acceptance Checklist

This checklist covers the live interactive checks that cannot run inside a headless or network-restricted environment (`BLOCKED` and `PARTIAL` items in `AI_STUDIO_MCP_PHASE3_ACCEPTANCE.md`).

---

## Prerequisites

Confirm the preserved baseline and Phase 3 candidate binaries remain distinct:
- Baseline: `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio`
  - Expected SHA-256: `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc`
- Phase 3 Candidate: `native/AIStudio/build/AI Studio 1.5.35-phase3.app/Contents/MacOS/AIStudio`
  - Expected SHA-256: `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5`

---

## 1. Live Backend Daemons (Unblocks `PARTIAL` Backend Tool Execution)

1. Start the local `studio_api` service on port `17802` and verify `/healthz` responds with HTTP `200`.
2. Start the local Shuttrr service on port `8484` (if configured on this workstation).
3. Invoke read-only MCP tools through `MCPHub` (`studio_health`, `studio_list_models` on `local-ai-studio`, and `shuttrr_status` on `shuttrr`) to confirm live daemon responses.

---

## 2. Live Colab MCP WebSocket & Browser Pairing (Unblocks `BLOCKED` `colab-mcp`)

1. Start `colab-mcp` in a normal desktop terminal session where loopback socket binding (`ws://localhost:0`) is permitted.
2. Confirm startup logs under `~/.colab-mcp/` display the ephemeral loopback WebSocket URL and per-session pairing token.
3. Open a signed-in Google Colab tab (`https://colab.research.google.com`) in Chrome with the Colab MCP bridge active and complete pairing.
4. Verify:
   - Non-Colab origins are rejected by the server origin allowlist.
   - `tools/list` returns the Colab notebook tools.
   - A benign notebook tool call executes and returns output.
   - Closing the session releases the single-client lock and leaves no lingering background processes.

---

## 3. Native macOS GUI Acceptance (Unblocks `BLOCKED` GUI Screenshots & Interaction)

1. Launch `native/AIStudio/build/AI Studio 1.5.35-phase3.app`.
2. Open **Integrations & MCP** (`IntegrationsView`) and verify each item:
   - [ ] Configured servers (`local-ai-studio`, `shuttrr`, `colab-mcp`) display live status pills (`CONNECTED`, `DISCONNECTED`, or `ERROR`), negotiated protocol version (`2026-07-28` / `2025-06-18`), and capability counts (`X tools · Y res · Z prompts`).
   - [ ] Clicking **Connect** transitions the server to `CONNECTED` and populates capability counts.
   - [ ] Clicking **Restart** restarts the stdio client cleanly without duplicate child processes.
   - [ ] Clicking **Disconnect** transitions the server to `DISCONNECTED` and terminates the child process.
   - [ ] Triggering an offline/error state renders the inline error banner cleanly without freezing or crashing the UI.
   - [ ] Quitting the app (`Cmd+Q`) invokes `AIStudioAppDelegate.applicationWillTerminate` and leaves zero orphaned MCP subprocesses in Activity Monitor.
3. Save captured screenshots or screen recordings under `reports/mcp_phase3_acceptance/owner_ui_evidence/` prior to independent QA.

---

## 4. Release & Git Authorization Gate

No Git commit, push, reset, or installation into `/Applications` or `~/Applications` has been executed. After completing Sections 1–3, please explicitly confirm:
1. Whether to promote `AI Studio 1.5.35-phase3.app` as the primary candidate.
2. Whether to commit the Phase 3 changes to `main` (or a dedicated branch).
3. Whether to install the signed bundle into `/Applications`.

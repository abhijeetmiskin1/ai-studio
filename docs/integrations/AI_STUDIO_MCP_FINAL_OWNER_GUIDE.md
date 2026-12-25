# AI Studio 1.5.35 — MCP Phase 4 Final Owner Guide

This guide covers the remaining live desktop actions required to close the three environment-blocked gates (`BLOCKED`) on the frozen final candidate bundle `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app`.

---

## 1. Verify Final Candidate Identity

Confirm the final candidate binary hash before testing:
- Path: `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app/Contents/MacOS/AIStudio`
- Expected SHA-256: `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4`

Baseline (`AI Studio 1.5.35.app`), Phase 3 (`AI Studio 1.5.35-phase3.app`), and QA (`AI Studio 1.5.35-phase3qa.app`) bundles remain untouched.

---

## 2. Live GUI Acceptance on `AI Studio 1.5.35-mcp-final.app`

Launch `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app` and open **Integrations & MCP**:
1. Verify all 3 configured servers (`local-ai-studio`, `shuttrr`, `colab-mcp`) render cleanly.
2. Click **Connect** on `colab-mcp`: verify its status pill reads amber **`PROTOCOL ONLY (UNPAIRED)`** with the explicit note that browser pairing & notebook session are NOT verified here (never green `CONNECTED`).
3. Verify **Connect**, **Disconnect**, **Restart**, **Approve / Revoke**, **Add**, and **Remove** (with confirmation dialog) persist across app quit (`Cmd+Q`) and relaunch.
4. Confirm zero orphaned MCP child processes remain in Activity Monitor after `Cmd+Q`.
5. Capture screenshots of the final candidate into `reports/mcp_phase4_final_acceptance/gui_evidence/`.

---

## 3. Live Colab Browser Pairing (Unblocks `colab-mcp`)

1. Open **Google Colab** (`ColabComputeView`) inside `AI Studio 1.5.35-mcp-final.app`.
2. Click **Start Bridge** — verify status pill shows **`PROTOCOL ONLY (UNPAIRED)`** or **`WS LISTENING (UNPAIRED)`** and **Run CPU Check** remains disabled.
3. Open a signed-in Google Colab tab (`https://colab.research.google.com`) in Chrome, click **Pair Existing Notebook**, and approve the consent prompt.
4. Verify status transitions to **`BROWSER PAIRED`**, discover tools, and run **Run CPU Check** to confirm **`NOTEBOOK SESSION READY`**.

---

## 4. Live Shuttrr Daemon Acceptance (Unblocks Shuttrr `:8484`)

1. Build or launch the Shuttrr daemon (`candidate/environments/shuttrr/daemon` or `shutter serve`) listening on `127.0.0.1:8484`.
2. Invoke safe read-only Shuttrr MCP tools (`shuttrr_status`, `list_models`, `get_settings`, `get_memory`) through `MCPHub` or AI Studio chat to confirm live HTTP responses.

---

## 5. Release & Git Authorization

No Git commit, push, reset, or installation into `/Applications` has been executed. After Claude Code Desktop completes independent QA on `AI Studio 1.5.35-mcp-final.app`, explicitly authorize:
1. Promoting `AI Studio 1.5.35-mcp-final.app` as the release candidate.
2. Committing the working tree to `main` (or a release branch).
3. Installing into `/Applications` and retiring temporary QA bundles (`phase3qa`).

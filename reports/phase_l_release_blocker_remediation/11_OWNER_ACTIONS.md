# Phase L — 11 Owner Actions & Live Inference Acceptance Plan

The following actions were intentionally **not** performed during Phase L to respect host preservation rules (never restarting owner daemons, never starting LM Studio or loading models, never mutating `/Applications` or Git history). All shell blocks below are comment-free `zsh` commands ready to paste directly into Terminal.

## Step 1 — Restart the Studio API Daemon (Port 17802) and Verify API v1 Live

Stop the existing Dec-8 Studio API daemon (PID 1166) using your normal service manager or Terminal Ctrl-C, then start the updated API server from the repository root:

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 scripts/studio_api.py --host 127.0.0.1 --port 17802
```

In a second Terminal tab, verify that `/api/v1/does-not-exist` on `localhost:17802` returns HTTP `401` (unauthenticated) or `404` containing `"unknown v1 path"` (proving the Phase L v1 router is live, rather than the legacy Dec-8 `"unknown path"` handler).

## Step 2 — Rebuild `AI Studio.app` Outside Sandbox (Includes Post-14:56 SwiftUI Polish + Phase L Fixes)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
bash native/AIStudio/Packaging/build_app.sh
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" -c "Print :CFBundleVersion" "native/AIStudio/build/AI Studio.app/Contents/Info.plist"
"native/AIStudio/build/AI Studio.app/Contents/MacOS/AIStudio" --unit-tests
```

Expected: `1.7.0`, `2`, and `46 passed, 0 failed` (exit 0).

## Step 3 — Live Inference Acceptance (LM Studio, Port 1234)

1. Start **LM Studio** on macOS and enable its local server on `localhost:1234`.
2. Load one small local model (for example `gemma-4-e4b-it` or `lfm3-1.7b`).
3. Confirm the LM Studio `/v1/models` endpoint lists the loaded model.
4. Launch `native/AIStudio/build/AI Studio.app`, confirm **API Server** and **Performance / Runtimes** both report LM Studio `UP`, send one chat prompt to verify live streaming inference, and trigger one MCP tool call from Chat to confirm approval prompt -> execution -> durable audit rows in `agent_tool_executions` and `mcp_audit_log`.

## Step 4 — Optional Live Network Probe for `duckduckgo-mcp-server` (`PK-MCP-001`)

Run on the unrestricted host (with internet access) against an isolated temporary SQLite database:

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 -c "import tempfile, os; from integrations.mcp.hub import MCPHub; d=tempfile.mkdtemp(); h=MCPHub(os.path.join(d,'t.db')); h.register_server('duckduckgo-mcp','duckduckgo-mcp','stdio',command=['uvx','duckduckgo-mcp-server']); h.approve_server('duckduckgo-mcp'); print(h.sync_server('duckduckgo-mcp'))"
```

Expected: `ok: True`, `protocol_version: '2026-07-28'`, and non-empty discovered tool list without `-32022`.

## Step 5 — Hand Off to Claude Code Desktop (Read-Only Independent QA)

Provide the frozen evidence directory `reports/phase_l_release_blocker_remediation/` (verified via `shasum -a 256 -c SHA256SUMS.txt`) and the standalone Claude Code Desktop read-only handoff prompt.

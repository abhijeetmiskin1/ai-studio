# Complete Product Acceptance — 10 Computer Use Acceptance

## Session state (2026-12-11 ~11:11–11:15)
- Target bundle: **NEW** `AI Studio 1.7.0.app` PID 85328 (launch 10:37:34, bundle `com.abhijeet.aistudio.native`, plist 1.7.0/2) — the ONLY `MacOS/AIStudio` process. Proven via `ps` comm, `lsof` exe path, `lsappinfo` bundle/exe path.
- `AI_STUDIO_DB=/tmp/aistudio_live_scratch.db-candidate`? No: candidate env = `STUDIO_REGISTRY_DB=/tmp/aistudio_live_scratch.db` + `AI_STUDIO_DB` same (scratch). API PID 1166 env `AI_STUDIO_DB=.../candidate/registry/studio.db` (19 tables uv0, jobs/events — API job ledger, NOT the canonical registry). Canonical `registry/studio.db` SHA-256 `9734a341…` unchanged; latest request_log 2026-12-10.

## Genuine captures obtained (before lock)
| File | Content | Proves |
|---|---|---|
| `screenshots/app/000_chat_existing_agent_session.png` (709,799 B, 11:05) | Chat, v1.7.0 footer, lfm3-1.7b, completed `mcp__local-ai-studio__get_model_status` | UI agent+tool E2E (owner-run session, observed not QA-generated) |
Audit discrepancy RESOLVED (source): UI Chat `mcp__*` executes via Swift `MCPToolBridge.call` (direct stdio MCP, in-memory `auditLog` only, enabled+approved gates) — it does **not** transit the Python ToolGateway, so zero `agent_tool_executions`/`mcp_audit_log` rows in scratch/canonical is expected. Conversations persist in `~/Library/Application Support/AIStudio/conversations.json` (10 convs; newest 16-msg). Python gateway dual-audit remains the backend path (G.2-proven).

## Blocker: screen locked
- `ioreg` → `CGSSessionScreenIsLocked=Yes`. Fresh `screencapture -R86,30,1180,763` returns rc=1 ("could not create image from rect" on manual test path before lock check). Process reports `visible=true, frontmost=true` but **0 windows** via System Events while locked.
- Driver bug found+fixed this session: `/tmp/g2_gui.py:16-23` accepted any pre-existing >50K file → stale G.2 `/tmp/g2_cur.png` (01:14, 3.0M, v1.5.35 footer) was once misread as current. Patched to unlink-then-require-fresh-mtime+rc0. The v1.5.35 image was discarded as evidence; capture 000 stands (mtime 11:05, v1.7.0 footer).
- **All further GUI tour/workflow screens: NOT VERIFIED — BLOCKED — ENVIRONMENT (screen locked).** Requires owner unlock. Backend (API/gateway/MCP/plugins/models-on-disk) testing continues; GUI-dependent verdicts will be downgraded honestly, never upgraded from source reads.

## Unlocked-device method (ready when owner unlocks)
`python3 /tmp/g2_gui.py goto|shot|labels` PID-targeted (CAND=85328, OWNER=0), region `-R86,30,1180,763`, double-capture, file-by-content.

## GUI pass executed (2026-12-11 later session — see 19_GUI_PASS_ADDENDUM.md)
- Owner unlocked + authorized. Candidate relaunched by owner as **PID 14997** (11:37 rebuild, scratch-DB env intact); driver retargeted CAND=14997.
- **Full tour captured + verified:** 31 sidebar destinations + Settings (`screenshots/gui_pass/00`–`29`). Overview MLX/GGUF dot correctly grey while LM off.
- **Operated:** Calculator Compute PASS (30/31); Chat New+Send → honest "empty assistant response" failure (32); error-card "View job" no-op + "Details" disclosure unresponsive (33, P3).
- **Still blocked:** inference/vision/embeddings/TTS/STT/music (LM OFF, weights absent); recordings 0 (stills only, none claimed); Jobs detail-row selection produced no detail pane.

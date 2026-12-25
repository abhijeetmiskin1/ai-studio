# Phase K — 03 Architecture & Execution Paths (§6 Phase C)

All paths traced in source (read-only) and, where marked LIVE, corroborated by fresh Phase K probes. File:line citations are to the working tree at HEAD `df112617` + pre-existing uncommitted owner changes (41 files) — the running processes predate some of them (see file 10).

## System map

```
SwiftUI app (PID 14997, 1.7.0 build 2, arm64)
├─ Chat UI ──ChatRuntime.swift:885──► MCPToolBridge.call (direct stdio MCP, in-memory audit)   [PK-SEC-001]
├─ APIClient ──HTTP bearer──► studio_api :17802 (PID 1166, Dec 8, candidate tree) ──► candidate DB (jobs/usage ledger)
│                              studio_api :17801 (PID 30547, Dec 10, main tree) ────► canonical DB
├─ NextGenClient (subprocess, inherits app env) ──► nextgen_cli ──► resolve_db_path() ──► scratch DB (current posture)
├─ MCPRegistry/MCPToolBridge ──stdio──► 10–12 MCP servers (python servers, npx playwright, uvx DDG/fetch)
└─ Calculator screen ──HTTP──► calc_service :17809 (PID 1102 candidate + PID 28667 main-tree duplicate)

Python backend (not in UI path above):
ToolGateway (integrations/agent/gateway.py) ──► MCPHub (integrations/mcp/hub.py) ──► MCP servers
  • approval tokens (bound server+tool+args_sha256, 60s, single-consume)
  • atomic rate-limit reservations (SQLite)
  • dual durable audit: agent_tool_executions + mcp_audit_log

LM Studio :1234 (OFF) ◄── studio_api lms_models() HTTPConnection(HOST,1234) (scripts/studio_api.py:160)
Compute Fabric :17810 (PID 1239) · Managed gateway :17817 (DOWN) · ACE-Step :8001 (DOWN)
```

## Key execution paths (traced)

**Chat tool call (UI):** `ChatRuntime.swift:885` → `MCPToolBridge.shared.call` (`MCPToolBridge.swift:603`): gates = server exists+enabled (`denied_not_enabled`), `server.approved` (`denied_unapproved`); executes original args via stdio/HTTP client; audit = in-memory `auditLog` (`:474`) with redacted args copy (`redactArgs`, sensitive fragments `key/token/secret/password/auth/credential`). **No SQLite write, no ToolGateway, no approval token, no rate-limit reservation, no correlation/request IDs** (grep: zero hits). Timeouts: stdio 60 s semaphore-wait → throw + waiter removal, **no process kill** (`:227-235`); HTTP 30 s + `task.cancel()` (`:429-431`). Cancellation asymmetry noted in file 09.

**Python gateway tool call (backend/agent):** `gateway.py` — `approved_once=True` never authorizes MCPHub tools (`:1294`); token bound to `args_sha256` (`:1355`); hub enforces rate limit + writes `mcp_audit_log` (`:1360`); dual audit durable. This path is suite-proven (G.3 11/11 fresh) but **does not cover the UI Chat path**.

**Jobs/Usage reads (UI → API):** `JobsView` badge = `filtered.count` over `state.jobs` ← `APIClient.jobs()` (`limit:80` param dead/unused, `APIClient.swift:119-122`) ← `GET api/jobs` ← server `LIMIT 50` (`studio_api.py:668,671`). Detail: `loadDetail()` → `GET api/jobs/{id}` (handler `:698`) — **verified live 200 this audit**. Usage: `UsageView.load()` → `UsageModels` (`api/usage/*`) → `usage_read()` (`studio_api.py:1193`) over `usage_events`; **proven = candidate ledger** (file 10).

**Observability reads (UI → subprocess):** `ObservabilityLabView` → `NextGenClient.decode(..., "obs-summary")` → `Process` with **no `environment` override** (`NextGenClient.swift:167-168`) → child inherits scratch env → `nextgen_cli` `StudioTracer.status()` → `resolve_db_path()` (`integrations/core/schema.py:17-29`): explicit > `STUDIO_REGISTRY_DB` > `AI_STUDIO_DB` > canonical. Read path = **scratch** this run; card detail string "canonical studio.db" is hardcoded (`NextGenLabsViews.swift:228`) — label defect candidate (PK-UI-006).

**Studio API DB resolution (divergent!):** `studio_api.py:42-44` — `DB`/`TOKEN_FILE` derive from `AI_STUDIO_ROOT`, **not** `STUDIO_REGISTRY_DB`/`AI_STUDIO_DB`. The app's scratch posture therefore does **not** redirect the API ledger (PID 1166 reads candidate DB). Documented surprise (PK-OBS-001), not a defect per se — but it invalidates any "scratch posture isolates everything" assumption.

**MCP protocol negotiation:** hub dual-era (`hub.py`): tries 2026-07-28 `server/discover`, falls back 2025-11-25 `initialize`. Fresh proof: local-studio negotiates **2026-07-28** (17 tools); DDG refuses fallback (`-32022`). Hub can speak 2026; DDG will not downgrade (file 05/19).

## Per-capability answers (§6 ten questions, summary)

Full per-feature answers are in file 04 (inventory) + file 16 (matrix). Headlines:

- **UI-visible but backend-broken:** local-studio v1 tools (CAP-404); DuckDuckGo (handshake); Jobs row-selection detail pane (backend OK, UI link unverified).
- **Backend-proven, UI-unexposed:** Parallel search/fetch (catalogue plugin, MCP-approved=0 in scratch), Playwright official (approved=0).
- **Present, honest-blocked:** 3D Studio (RUNTIME BLOCKED), Music (engine STOPPED), Training ("No trainable checkpoint is present"), Dataset Lab (0 datasets), Workflows (all stages "Not executed").
- **Environment-blocked execution:** all LM inference (server OFF); Brave (no key); Shuttrr (daemon down); Colab (unpaired).

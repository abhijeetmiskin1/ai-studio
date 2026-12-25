# AI Studio 1.5.35 — MCP Ecosystem Phase 3 — Independent QA Report

**Reviewer:** Claude Code Desktop (independent, strictly read-only; no source,
config, DB, or candidate was modified by this review)
**Date:** 2026-12-10
**Repo:** `/Users/abhijeetmiskin/AppData/Ai studio` · branch `main` @ `df112617da5d16e1fc96e7cad2eceb5709fe63aa`
**Under review:** Phase 3 candidate `native/AIStudio/build/AI Studio 1.5.35-phase3.app`
vs preserved baseline `native/AIStudio/build/AI Studio 1.5.35.app`
**Engineering claims source:** `docs/integrations/AI_STUDIO_MCP_PHASE3_ACCEPTANCE.md`,
`docs/integrations/AI_STUDIO_MCP_PHASE3_TOOL_MATRIX.csv`,
`docs/integrations/AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`,
evidence `reports/mcp_phase3_acceptance/` (6 files + `SHA256SUMS.txt`)

## VERDICT: ACCEPTED WITH CONDITIONS

Phase 3's core engineering is sound and independently reproduced: transport
hardening, approval-gated tool execution, argument-bound tokens, scope
enforcement, and live daemon tool calls all verified by direct execution. Two
conditions must be fixed before promotion, plus reporting corrections:

1. **DB isolation defect (P1):** the `nextgen_cli.py` MCP/observability/eval
   constructors ignore `AI_STUDIO_DB` and eagerly migrate the canonical DB.
   Already caused an unrequested canonical migration (user_version 0→16);
   test P3-18 cannot detect it. Fix required (Gemini), owner action needed.
2. **Discovery-count reporting (P1):** "36/31 tools" is the unscoped superset.
   With `:17802` live, the actual scoped catalogs are 17 (`mcp-local-studio`)
   and 12 (`cli-ai-studio`). The tool matrix only covers 2 of 3 discovered
   servers (55/56 rows PARTIAL) and mislabels 2 shuttrr rows.

Environment limitations (calc interpreter, `:8484` down, Colab pairing, GUI)
are not implementation defects; each is classified separately below.

---

## 1. Candidate & integrity verification (§3)

| Check | Result |
|---|---|
| Baseline binary SHA-256 | `ae9511c4…30 5f93fc` — **MATCH** expected |
| Phase 3 binary SHA-256 | `ed42a67f…ca5` — **MATCH** expected |
| Architecture | both `Mach-O arm64` |
| `codesign --verify --deep --strict` | rc=0 both |
| Git branch / HEAD | `main` @ `df11261…` — matches handoff |
| Working tree | 58 entries (28 modified + 30 untracked); carries Phase 3 work itself + prior platform/remediation work. No QA-introduced changes. |

## 2. Evidence package verification (§13)

- `reports/mcp_phase3_acceptance/SHA256SUMS.txt`: **6/6 OK** when verified
  from inside the directory. From repo root it fails with "No such file"
  (bare relative filenames) — portability defect, not corruption (**P3**).
- `tool_execution_matrix.csv` is byte-content identical to the docs matrix
  (56 rows, `mcp-local-studio` 36 + `mcp-shuttrr` 20).
- `server_discovery.json` counts match `tool_inventory.json` (36/4/3, 20/0/0,
  31/4/3, colab 0 blocked). Tool schemas present (`name/description/inputSchema`).
- `mcphub_lifecycle.json`: stress_sync ok, eof_flush_ok, timeout_ms=1518,
  concurrent_4x_ok, cli_seed_rc=0 — all consistent with test P3-13..P3-18.
- `security_audit.json`: 0o600, absolute paths, `-I` isolation, anti-spoof
  guard, colab origin allowlist/single-lock/per-session token — all confirmed
  by direct inspection (see §7 below).
- `performance_metrics.json`: independently recomputed — `shuttrr_sync_ms`
  p95 = **160.0**, contradicting report §5/§1 "all P95 ≤ 145 ms" (**P2**).

## 3. Hub transport audit (§5) — VERIFIED

`integrations/mcp/hub.py:257-401` (`_stdio_rpc_batch`, rewritten in Phase 3):

- **Framing:** unbuffered binary pipes (`text=False, bufsize=0`), `os.read()`
  up to 64KB chunks, newline-split with trailing-frame flush on EOF or
  satisfied-break. Malformed lines (non-JSON, non-`{`) are tolerated/skipped.
- **Stderr drain:** dedicated thread, `os.read(err_fd, 8192)`, EINTR retry,
  64KB retention cap but **unbounded draining** — pipe can never fill.
  Independently reproduced: 200 KB stderr flood syncs in 207 ms, no deadlock.
- **Timeout:** single monotonic `deadline`; the 150 ms "optional-method grace"
  is a select slice (`min(0.15, remaining)`), never an extension. The loop
  breaks when `satisfied` (handshake seen + required IDs — for `tools/call`
  the call ID itself is required by default, `hub.py:459-466`) or at EOF.
  A hanging `tools/call` is therefore bounded by `timeout_s` exactly.
  Independently reproduced: sleeper server, `timeout_ms=1500` →
  status `timeout`, duration 1510 ms, child process group killed
  (SIGTERM → 1 s → SIGKILL), **zero orphan processes** afterwards.
- **Termination:** stdin closed, `killpg(SIGTERM)`, bounded wait, SIGKILL
  escalation, stderr thread joined (0.5 s). `start_new_session=True` isolates
  the child's process group.
- **Concurrency:** per-call subprocess (stateless sessions); P3-17's 4×
  concurrent reads verified in code path; DB writes are short transactions.
- **Observation (P3):** on the non-EOF satisfied-break path, a partial
  trailing frame left in `buf` is discarded. Harmless for newline-framed
  servers (all three local servers are), worth a comment/fix for robustness.

## 4. DB isolation (§6) — DEFECT CONFIRMED (P1, Finding QA3-001)

Root cause, verified line-by-line:

```
tests/test_mcp_phase3.py:240   cli_env = dict(os.environ, AI_STUDIO_DB=str(tmp/"cli_iso.db"))
integrations/nextgen_cli.py:43,48,53,58,64   hub = MCPHub()          # no db_path, every mcp-* command
integrations/mcp/hub.py:92-94  MCPHub.__init__: nextgen_schema.ensure_schema(db_path=None)
integrations/core/schema.py:386-387  get_conn(None) -> DEFAULT_DB_PATH = registry/studio.db
```

`AI_STUDIO_DB` is never read anywhere on this path (grep: zero hits in
`hub.py`, `schema.py`, `nextgen_cli.py`). The same eager-default pattern
affects **all five** `nextgen_cli` store constructors — `MCPHub`,
`EvalRunner` (`runner.py:181`), `StudioTracer` (`telemetry.py:48`),
`DatasetLab` (`dataset_lab.py:81`), `ExperimentStore`
(`experiments.py:50`), `ComfyUIService` (`service.py:128`) — so even
read-only CLI commands (`obs-summary`, `exp-summary`, …) initialize/migrate
the canonical DB. Direct-API tests pass `db_path` explicitly
(`test_mcp_phase3.py:56`, `test_mcp_connectivity.py:68`) and are isolated;
only the CLI subprocess path leaks, and P3-18 asserts only
`returncode == 0 and '"ok": true' in stdout` (`test_mcp_phase3.py:242`) —
it structurally cannot detect the leak.

Observed consequence (engineering report §2, honestly disclosed there):
canonical `registry/studio.db` advanced `user_version 0→16`, tables 36→41.
This QA independently confirmed live state read-only (`mode=ro`):
canonical = v16 / integrity ok / 41 tables; candidate DB = v0 / ok / 19.
Migration is additive by inspection (`CREATE TABLE/INDEX IF NOT EXISTS` +
version bump only, `schema.py:397-422`) — no data loss, integrity ok. The
defect is the **unrequested, unisolated** initialization, not corruption.
The 18-vs-19 candidate table count inconsistency in report §2 is a minor
reporting error (**P3**, Finding QA3-007).

**Recommended correction (Gemini, not applied here):** make `nextgen_cli.py`
pass `os.environ.get("AI_STUDIO_DB")` to every store constructor (or teach
`schema.get_conn` to honor `AI_STUDIO_DB`); add a P3-18 assertion that the
temp DB file received the seed and canonical pragmas are unchanged.

## 5. MCP server protocol tests (§4, §10) — VERIFIED with reporting caveat

Independent isolated runs (`MCPHub(db_path=<tmp>)`, canonical DB untouched —
verified v16/ok/41 before and after):

| Server | Claimed | Independently observed |
|---|---|---|
| `mcp-local-studio` | 2026-07-28, 36/4/3 | 2026-07-28, **17**/4/3 (scoped) |
| `mcp-shuttrr` | 2025-06-18, 20/0/0 | 2025-06-18, 20/0/0 ✓ |
| `cli-ai-studio` | 2026-07-28, 31/4/3 | 2026-07-28, **12**/4/3 (scoped) |
| `mcp-colab` | BLOCKED (sandbox bind) | starts here; pairing owner-gated (§8) |

**Why 17/12:** both Studio servers filter `tools/list` by live client scopes
from `/api/whoami` (`candidate/studio_mcp.py:359-365`, `studio_mcp.py:298-304`).
When the API is unreachable they expose the full catalog; when reachable
(`:17802` is live now) the candidate token's scopes restrict the catalog.
`tools/call` re-enforces scope server-side (`studio_mcp.py:438-439`):
`local_chat` → `"tool not permitted for this client: chat:execute"`.
This is correct security behavior — but the Phase 3 report presents the
unscoped superset as the discovered inventory without noting the scoping
(**P1**, Finding QA3-002). Phase 3 tested in the sandbox where `:17802` was
down, so its 36/31 numbers are genuine for that environment; they are not
what a live client sees.

**Live daemon execution (read-only, with approval flow):** `:17802` health
200. Via isolated hub + approved tokens: `get_resource_status` ok (live
memory/status JSON), `list_capabilities` ok, unknown tool → clean
`tool_error`, mutated-args replay → `conflict` ("Arguments or target mutated
after approval request"), `local_chat` → scope denial. Shuttrr `:8484` is
**not listening**: `shuttrr_status` → clean offline `tool_error` naming the
correct URL and remedy; `download_model` without `model`/`confirm` →
clean validation `tool_error`s (no download attempted). All consistent with
report PARTIAL classifications for backend/live-engine execution.

## 6. Regression discrepancy (§7) — EXPLAINED, environment not code

Reproduced exactly: `/usr/bin/python3 -I tests/calc_cases.py` → **32/41**;
`./environments/math/bin/python -I tests/calc_cases.py` → **41/41**.
The 9 failing cases are `km_miles, f_to_c, hours_minutes, kg_lb` (pint unit
conversions, `scripts/calc_engine.py:203`) and `identity, expand,
solve_linear, solve_quadratic, matrix_det` (sympy, `calc_engine.py:300,333`),
all `crash: ModuleNotFoundError` under system Python. `calc_engine.py:7`
documents "Runs under environments/math (sympy, pint)"; the venv provides
pint 0.26.2 + sympy 1.14.0. No calc code changed in Phase 3 (`git log` shows
last touch at 1.5.34). **Not a regression** — an interpreter-selection
artifact. The overall regression claim should read "+ calc 41/41 under the
declared math venv" instead of implying a degraded suite. Owner command in
`reproduction_commands.md`.

## 7. Swift lifecycle & security (§8, §12) — VERIFIED (static), GUI BLOCKED

- `MCPStdioClient.isRunning()` (`MCPToolBridge.swift:55-59`): correctly
  requires `running && process.isRunning` — exited children are never
  reported connected. `isConnected` (`:292-303`) evicts dead clients and
  records an error. `statusSnapshot` (`:305-314`) derives UI state from
  runtime, not persisted flags.
- `stop()` (`:130-149`): clears state, signals **all** pending waiters
  (in-flight requests fail fast, no hang), SIGTERM → 350 ms → SIGKILL.
  `applicationWillTerminate` (`AIStudioApp.swift:5-13`) runs
  `MCPToolBridge.shared.stopAll()` in a detached task with a bounded 2 s
  main-thread wait, then `ColabMCPClient.stop()` — no orphaned children on
  quit by construction. `ColabMCPClient.stop()` (`ColabMCPClient.swift:90-110`)
  mirrors the same pattern.
- **Observation (P2, Finding QA3-005):** `connectServer` (`:359-379`) has no
  in-flight guard — `connect()` checks `isConnected` first, but two
  concurrent connect/restart tasks can both pass the check and spawn two
  clients for one server (the second overwrites `clients[id]`; the first
  child is leaked until app exit). Low probability via single-user UI;
  recommend an in-flight set.
- `IntegrationsView.mcpServerRow` (`ManagementViews.swift:302-395`): live
  CONNECTED/DISCONNECTED/ERROR pill from runtime snapshot, protocol version,
  capability counts, inline error banner, Connect/Disconnect/Restart/
  Approve/Revoke/Remove; disabling or revoking stops the bridge client.
  Buttons are correctly disabled when unapproved/disabled. **P3**
  (Finding QA3-006): Remove has no confirmation dialog.
- Security spotchecks: `candidate/config/mcp_servers.json` mode **0600**
  (verified via `stat`); all commands absolute paths with `-I` isolated
  Python; hub approval tokens are `secrets.token_urlsafe(24)`, HMAC-compared
  (`hmac.compare_digest`), 60 s TTL, bound to server+tool+args hash
  (`hub.py:680-712`) — independently exercised (mutation replay rejected).
  Audit redaction verified in code (`redact_secrets`, `hub.py:671`) and by
  P3-15. Colab vendored server: origin allowlist
  (`websockets.serve(origins=[colab.research.google.com, colab.google.com])`),
  per-session `secrets.token_urlsafe(16)` token, single-client
  `asyncio.Lock` (1013 "Server is busy" for second client) — all present in
  `colab_mcp/websocket_server.py:45-61,111-149`.
- **GUI acceptance: BLOCKED.** No Phase 3 app process was running during
  review and no `owner_ui_evidence/` screenshots/recordings exist. Launching
  the candidate here was not attempted: the app's `NextGenClient` exercises
  `nextgen_cli.py` commands whose constructors migrate the canonical DB
  (Finding QA3-001) — GUI testing is unsafe until that fix lands. Exact
  owner-run steps are in `reproduction_commands.md` §E.

## 8. Colab (§11) — BLOCKED (pairing), transport verified

`candidate/environments/mcp/colab-mcp/bin/colab-mcp` is a standard venv
entry-point shim → FastMCP 2.14.5 server. Started directly here (outside the
engineering sandbox) it binds `ws://localhost` successfully, logs to the
configured dir, and lists session-proxy tools (`trace/fail/sleep`). The
engineering report's sandbox `PermissionError` is environment-specific and
honestly classified. Live browser pairing (signed-in Colab tab + working
`tools/call` against a notebook) was **not** performed and remains
owner-gated; no claim is made for it.

## 9. Findings summary

| ID | Sev | Title | Owner action |
|---|---|---|---|
| QA3-001 | P1 | `nextgen_cli` ignores `AI_STUDIO_DB`; all MCP-*/obs/eval store constructors eagerly migrate canonical DB; P3-18 cannot detect it | **Yes** (approve fix; canonical DB already migrated — additive, integrity ok; no rollback needed) |
| QA3-002 | P1 | Discovery counts 36/31 are unscoped supersets; live scoped catalogs are 17/12; matrix omits `cli-ai-studio` (55/56 PARTIAL) | No (report correction by Gemini) |
| QA3-003 | P2 | Matrix mislabels `get_model_options`/`queue` as `live_stdio_executed` while PARTIAL with "requires :8484" notes | No |
| QA3-004 | P2 | Performance claim "all P95 ≤ 145 ms" contradicted by own evidence (shuttrr_sync p95 = 160.0) | No |
| QA3-005 | P2 | Swift `connectServer` lacks in-flight guard → duplicate client processes possible under concurrent connect/restart | No |
| QA3-006 | P3 | IntegrationsView Remove lacks confirmation dialog | No |
| QA3-007 | P3 | Report inconsistencies: candidate tables 18 vs 19; `SHA256SUMS.txt` bare filenames fail from repo root; trailing partial frame discarded on satisfied-break | No |

Full detail, repro steps, and recommended corrections: `findings.csv`.

## 10. What was run (real execution, this review)

- SHA-256 + `codesign` + `file`/`lsof`/`ps` on both candidates; git
  branch/HEAD/status; evidence `shasum -c` (6/6 from inside dir).
- Read-only SQLite pragmas on canonical + candidate DBs before/after all
  test runs (unchanged: v16/ok/41 canonical).
- Isolated stdio discovery for all 3 Python servers (temp DBs under /tmp).
- Approved read-only live tool calls against `:17802`; scope-denial,
  unknown-tool, and arg-mutation probes; Shuttrr offline probes (`:8484` down).
- Transport stress: 200 KB stderr flood; sleeper `tools/call` timeout kill
  with orphan check (none).
- Calc suite under both interpreters (32/41 system, 41/41 math venv).
- Colab binary startup + log classification; websocket security code audit.
- Swift static review of lifecycle/UI; config permission checks (`stat`).

## 11. Conditions for ACCEPTED (promotion gate)

1. Fix QA3-001 (env-honoring DB path in `nextgen_cli` + P3-18 assertion) —
   implementation defect, Gemini to implement, owner to authorize.
2. Correct QA3-002/003/004 reporting (scoped counts, matrix coverage/labels,
   P95 figure) in the acceptance report + matrix.
3. Owner GUI acceptance per `AI_STUDIO_MCP_OWNER_ACCEPTANCE.md` §3 **after**
   condition 1 (launching earlier risks canonical mutation via CLI paths).
4. Owner Colab pairing (§2 of owner guide) and Shuttrr live-daemon spot-check
   (§1) when `:8484` is running — environment-gated, not defects.

No source was modified by this review. All scratch work is under
`/tmp/p3qa*/`; deliverables are confined to `reports/mcp_phase3_claude_qa/`.

---

## Resolution addendum — QA3-001 FIXED (2026-12-10, owner-authorized)

Owner approved the fix direction; implemented and verified the same day:

- `integrations/core/schema.py`: added `resolve_db_path()` — explicit
  `db_path` wins, else `STUDIO_REGISTRY_DB`, else `AI_STUDIO_DB`, else
  canonical — resolved at **call time** (not import). `get_conn()` and
  `ensure_schema()` now use it, fixing all five `nextgen_cli` store
  constructors (`MCPHub`, `EvalRunner`, `StudioTracer`, `DatasetLab`,
  `ExperimentStore`, `ComfyUIService`) and `schema-init` at one seam.
- `tests/test_mcp_phase3.py` P3-18 strengthened: asserts the temp DB file is
  seeded (user_version > 0) and canonical pragmas are identical before/after.

Verification (real runs):
- Pre-fix repro: `AI_STUDIO_DB=<tmp> mcp-summary` → temp file absent (leak).
- Post-fix: `AI_STUDIO_DB=<tmp> mcp-seed` → temp DB created (3 servers,
  v16/22 tables, integrity ok); canonical unchanged (16/ok/41).
  `STUDIO_REGISTRY_DB=<tmp> schema-init` → isolated; no-env → canonical (default preserved).
- Suites: `test_qa_remediation.py` 13/13, `test_nextgen_integrations.py` 30/30,
  `test_mcp_phase3.py` 18/20 (P3-18 PASS; P3-2/P3-4 fail on QA3-002 scope-count
  assertions now that :17802 is live — expected, pending QA3-002 correction),
  `test_mcp_connectivity.py` 9/12 (same QA3-002 assertions MCP-6/7/9).

Remaining conditions unchanged: QA3-002 reporting correction, QA3-003/004
matrix/perf corrections, QA3-005/006/007 minors, then owner GUI acceptance
(now unblocked) and Colab pairing.

## Resolution addendum 2 — QA3-002/003/004 (+007a) FIXED (2026-12-10, owner-authorized)

- `tests/test_mcp_phase3.py` P3-2/P3-4: counts now environment-aware
  (full catalog 36/31 when :17802 down; scoped subset 17/12 when live),
  detail string records the observed count. Matrix generation: shuttrr
  `get_model_options`/`queue` execution_mode corrected to
  `stdio_discovered` (QA3-003); docs + evidence matrices regenerated.
- `tests/test_mcp_connectivity.py` MCP-6/7/9: same scoped/full tolerance;
  MCP-7 reports scoped-out Phase 2 tools in its detail line.
- `docs/integrations/AI_STUDIO_MCP_PHASE3_ACCEPTANCE.md`: 36 full/17 scoped
  and 31 full/12 scoped stated; P95 corrected to 160.0 ms per evidence JSON
  (QA3-004); candidate DB tables corrected 18→19 (QA3-007a).

Verification (real runs, :17802 live): `test_mcp_phase3.py` 20/20 exit 0;
`test_mcp_connectivity.py` 12/12 exit 0; canonical DB unchanged (16/ok/41).
Note: regenerated evidence JSON records scoped counts (live state) — honest
current values, superseding the sandbox full-catalog snapshot.

Remaining: QA3-005 (Swift connect guard), QA3-006 (Remove confirmation),
QA3-007b/c (manifest paths, hub trailing flush) — all P2/P3 minors; owner
GUI acceptance and Colab pairing still pending.

## Resolution addendum 3 — QA3-005/006/007 FIXED (2026-12-10, owner-authorized)

- **QA3-005** `MCPToolBridge.swift`: `connectingIDs` in-flight guard in
  `connect(_:)` — actor reentrancy can no longer spawn duplicate child
  processes for one server under concurrent connect/restart.
- **QA3-006** `ManagementViews.swift`: Remove now presents a
  `confirmationDialog` ("Remove \<name\>? … files are not deleted") with
  destructive Remove Server / Cancel actions; state-hoisted
  `confirmingRemovalID` with explicit Binding.
- **QA3-007b** `tests/test_mcp_phase3.py`: manifest paths now repo-relative
  (`reports/mcp_phase3_acceptance/<file>`) — `shasum -c` passes from repo root.
- **QA3-007c** `integrations/mcp/hub.py`: `_stdio_rpc_batch` flushes the
  trailing partial frame on the satisfied-break paths, not only EOF.

Verification (real runs): `swift build -c release` rc=0, 0 errors (an
initial binding-syntax error was caught by the build and rewritten);
fresh binary `--unit-tests` 13/13 rc=0; `test_mcp_phase3.py` 20/20;
`test_mcp_connectivity.py` 12/12; manifest from repo root 6/6 OK;
canonical DB unchanged (16/ok/41). Note: `swift build` writes only to
`.build/`; the shipped candidate bundles under `native/AIStudio/build/`
were not repackaged — owner/Gemini repackages at promotion.

**All seven findings (QA3-001..007) are now resolved.** Remaining open
items are owner-gated acceptance only: GUI verification of the Phase 3
candidate (Integrations screen interactions + orphan check on quit) and
live Colab browser pairing, per `AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`.

## Resolution addendum 4 — GUI acceptance EXECUTED (2026-12-10, owner-authorized)

All 7 findings were fixed beforehand; this addendum records the live GUI
verification of the QA3-005/006 fixes. Method: preserved candidate bundles
were **not** touched — a separate test bundle
`native/AIStudio/build/AI Studio 1.5.35-phase3qa.app` (copy of the phase3
bundle with the freshly built QA-fixed binary, ad-hoc signed) was launched
directly. App PID 4250; window 1180×763 pt at (86,30). Screenshots are
genuine captures, filed under `gui_evidence/`; step states were confirmed
independently via OCR text and registry file reads (id/name/flags only).

Verified live:

1. **Initial render (03_integrations.png)** — Integrations & MCP shows all
   three configured servers already CONNECTED with APPROVED pills:
   local-ai-studio `17 tools · 4 res · 3 prompts`, shuttrr `20 · 0 · 0`,
   colab-mcp `1 · 0 · 0` (protocol shown `2025-06-18`, the Swift client's
   initialize version). Exactly one child process per server (`pgrep`).
2. **Disconnect → Connect (04/05)** — DISCONNECTED pill, banner
   `Disconnected local-ai-studio.`, counts collapse to `17 · 0 · 0`, child
   gone; Connect restores `Connected local-ai-studio.`, `17 · 4 · 3`, and
   exactly one new child (PID 8266).
3. **Restart (06_restarted.png)** — banner `Restarted & resynced
   local-ai-studio.`, CONNECTED `17 · 4 · 3`; child swaps 8266→8423 with
   exactly one process immediately and +2s later — **no duplicates**,
   live corroboration of the QA3-005 guard (which is compiled into this
   bundle).
4. **Add→Approve→Connect error path (10/11/12/13)** — temporary server
   `qa-broken` → `/usr/bin/false` added (row + `Added (unapproved)…`
   status, registry count 3→4), approved (registry `approved=true`), then
   Connect produced the ERROR surface: pill `ERROR`, command line shown,
   banner `Error: MCP call timed out: initialize` — clean timeout, no hang
   (the child exits immediately; client fails fast).
5. **Remove confirmation (14/15/16/17)** — Remove presents the
   confirmation dialog (`Remove qa-broken? … files are not deleted`,
   Remove Server / Cancel). **Cancel preserves** the server (row intact,
   registry still 4) — proves QA3-006 GUI-side. Confirm-remove then
   deletes only qa-broken; registry returns to the original 3 servers,
   mode 600, other rows untouched.
6. **Quit orphan check** — `Cmd+Q`: app gone, and `pgrep -f studio_mcp.py /
   shuttrr_mcp.py / colab-mcp` all empty. Zero orphans.
7. **Canonical DB** — re-verified read-only after the whole run:
   `user_version=16, integrity ok, 41 tables` — unchanged.

Method note (not an app defect): synthesized coordinate clicks activated
buttons but did not transfer keyboard focus into the SwiftUI text fields
(proved: AX focused element stayed `AXWindow` after a verified click;
keystrokes then drove sidebar type-select). Fields were filled via a
temporary Swift accessibility tool (AX focus + Unicode key events),
each value verified by AX read-back. **No QA3-008 is filed** — the Add
form accepts input correctly when focus is genuinely set.

Verdict effect: the GUI-acceptance condition is satisfied for the
QA-fixed build. Remaining owner-gated items are unchanged: live Colab
browser pairing (signed-in Chrome tab), Shuttrr live-daemon spot-check
when `:8484` is running, candidate repackaging from `.build`, and the
promotion/install/commit gate. The preserved baseline/phase3 bundles
remain byte-identical to their QA-verified hashes; nothing was committed.

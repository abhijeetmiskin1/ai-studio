# AI Studio Part 3 — Root Cause Analysis

Every defect fixed in Parts 2–3 was traced end-to-end from symptom to root cause before modifying code.

## BUG-008 (P0) — Gateway JSON Schema 500 on MCP Tool Calls
- **Symptom:** Tool-calling requests forwarded through `scripts/gateway.py` (`:17817`) to LM Studio / `llama.cpp` (`:1234`) failed with HTTP 500 `json schema error`.
- **Root Cause:** MCP tool definitions emitted float or invalid values for non-negative integer JSON Schema keys (`minLength`, `maxLength`, `minItems`, `maxItems`, `minProperties`, `maxProperties`) and un-inlined `$defs`/`$ref` nodes rejected by `llama.cpp`'s grammar compiler.
- **Fix:** Added `_NON_NEG_INT_SCHEMA_KEYS` and `_coerce_non_neg_int()` inside `sanitize_json_schema()` in `scripts/gateway.py`, plus automatic retry without `tools` in `_send_upstream_chat()` on `"json schema error"`.
- **Verification:** `tests/test_anthropic_compat.py` case `11j` PASS.

## BUG-009 (P1) — `NameError: name 'info' is not defined` in Gateway
- **Symptom:** `optimized_loaded_model_ids()` in `scripts/gateway.py:389` raised `NameError` when checking optimized runtime models.
- **Root Cause:** Variable renamed to `opt_info` earlier in the function, leaving a stale reference to `info`.
- **Fix:** Replaced `info` with `(opt_info or [])`.
- **Verification:** `tests/test_anthropic_compat.py` case `11k` PASS.

## BUG-010 (P0) — `job-worker` Direct Chat Path Bypassed Schema Sanitization
- **Symptom:** Direct Studio chat jobs (`POST /api/v1/jobs` capability `chat`) with MCP tools still hit LM Studio `:1234` with unsanitized schemas and failed with HTTP 500.
- **Root Cause:** `scripts/job-worker` POSTed directly to `127.0.0.1:1234/v1/chat/completions` without running `gateway.sanitize_openai_request_schemas()`.
- **Fix:** Added a `python3 -I` sanitization pass in `scripts/job-worker` (hardlinked to `candidate/scripts/job-worker`) invoking `gateway.sanitize_openai_request_schemas()` whenever `.tools` is non-empty.
- **Verification:** Live `lfm3-1.7b` job `b9b8254bb03d` **COMPLETED** and successfully invoked `calculator`.

## BUG-011 (P1) — `job-worker` System Message Coalescing `jq` Precedence Failure
- **Symptom:** Every chat job triggered a silent `jq` error (`Cannot index array with string "messages"`) and left 0-byte `${req}.tmp` files in `logs/jobs/`.
- **Root Cause:** In `scripts/job-worker:150`, `(.messages // []) | map(...) as $msgs` bound `as $msgs` to `map(...)` while piping the whole object incorrectly due to missing outer parentheses.
- **Fix:** Wrapped in `((.messages // []) | map(...)) as $msgs` and added `else rm -f "${req}.tmp"` cleanup.
- **Verification:** `bash -n scripts/job-worker` PASS + `tests/test_part3_remediations.py::test_job_worker_syntax_and_jq_coalesce` PASS.

## BUG-012 (P2) — MCP `2026-07-28` `_meta` Envelope Missing `clientCapabilities`
- **Symptom:** `duckduckgo-mcp` rejected requests with JSON-RPC `-32602`: `params._meta must be an object carrying the required 'io.modelcontextprotocol/protocolVersion' and 'io.modelcontextprotocol/clientCapabilities' envelope keys`.
- **Root Cause:** Two-part defect in `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift`:
  1. `server/discover` (line 137) sent `io.modelcontextprotocol/protocolVersion` and `clientInfo` but omitted `"io.modelcontextprotocol/clientCapabilities": .object([:])`.
  2. Subsequent stateless `2026-07-28` requests (`tools/list`, `resources/list`, `prompts/list`, `tools/call`) did not attach `params._meta` at all.
- **Fix:** Added `protocol2026Meta()` containing both required keys (`io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities`) plus `clientInfo`, and injected it automatically inside `MCPStdioClient.request()` whenever `negotiatedVersion == "2026-07-28"`.
- **Verification:** Native Swift test `SWIFT-20` in `RemediationUnitTests.swift` PASS (53/53).

## BUG-013 (P1) — Non-Atomic `job-next` Race Condition Across Concurrent Workers
- **Symptom:** Duplicate execution of job `5606f14029ab` observed in `studio.db` `events`.
- **Root Cause:** `scripts/studio_db.py` `job-next` ran a plain `SELECT ... LIMIT 1` without `BEGIN IMMEDIATE` or atomic state transition, allowing multiple workers to claim the same `QUEUED` job simultaneously.
- **Fix:** Added `--claim` mode to `studio_db.py job-next` wrapping `SELECT` + `UPDATE jobs SET state='CLAIMING', updated_at=? WHERE id=? AND state IN ('QUEUED','WAITING_FOR_MEMORY','WAITING_FOR_LEASE')` inside `BEGIN IMMEDIATE` / `COMMIT`. Updated `scripts/job-worker` to call `db job-next --claim` (after checking `lock_state`) and added `CLAIMING` to `recover_stale()`.
- **Verification:** `tests/test_part3_remediations.py::test_bug013_atomic_job_next_claim` PASS (8-process concurrent 1-job and 3-job races, 0 duplicates).

## UX-001 (P3) — Sidebar Footer `Help` Button Hit Target & Missing Shortcut
- **Symptom:** Clicking `Help` in the bottom-left sidebar footer frequently missed during real-Mac UI navigation.
- **Root Cause:** `.buttonStyle(.plain)` on a `10.5pt` `Label` without padding or `.contentShape(Rectangle())` yielded a tiny hit target with no selection indicator or keyboard shortcut.
- **Fix:** Added `.padding(.horizontal, 6).padding(.vertical, 4)`, `.contentShape(Rectangle())`, active selection pill background (`Theme.sidebarSelection`), `focusedWorkspace = .help`, and `.keyboardShortcut("?", modifiers: .command)` in `ContentView.swift`.

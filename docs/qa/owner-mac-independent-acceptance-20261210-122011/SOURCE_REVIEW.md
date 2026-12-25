# Source Review — Gemini's Production-Recovery Diff

Independent read of the complete diffs (raw: `logs/diff_ai-studio.txt`,
`logs/diff_studio_api.txt`, `logs/B2_config_client.txt`).
AI Studio diffstat (tracked): `scripts/ai-studio` +107ish, `scripts/job-worker`,
`scripts/studio-lib.sh`, `scripts/studio_api.py` (439 insertions / 57 deletions
across the four), plus untracked `tests/test_production_recovery.py` (28 checks)
and `docs/learning/PRODUCTION_API_RECOVERY_PLI.md` (99 lines, exists).

## Per-file findings

### `scripts/ai-studio` — PASS with notes
- `_DEFAULT_STUDIO` derived from `BASH_SOURCE[0]` (fixes PROD-001); no `$HOME/AI-Studio` remnants in any of the three scripts (grep-verified).
- `_pid_matches_cmd()` (kill -0 + `ps` command match) and `_port_listener_pid()` helpers added.
- `cmd_api_start`: stale-PID cleanup, port-conflict refusal **without killing** the unrelated listener (verified live — see LIFECYCLE), duplicated-process adoption when the listener *is* `studio_api.py`, env propagation (`AI_STUDIO_CALC_PORT`, `AI_STUDIO_GATEWAY_PORT`), bounded readiness loop (16×0.25s `/healthz` `ok:true`), PID-file cleanup on failure exit. `sleep 1` removed.
- `cmd_api_stop`: identity-verified `kill`, bounded 10s wait, PID-file removal only after exit.
- `cmd_calc_start`/`cmd_gateway_start`: `AI_STUDIO_ROOT` now propagated; stale PID files cleared; hardcoded `:17806` message fixed to `${CALC_PORT}`.
- Note: `_pid_matches_cmd` returns 0 (match) when `ps` yields empty command — a small fail-open edge; harmless in practice (PID from our own pidfile) and didn't misfire in tests.

### `scripts/studio-lib.sh` — PASS
- Root resolution fixed identically; `lock_acquire`/`lock_release` now call the `db` helper so `AI_STUDIO_DB` propagates (PROD-003).

### `scripts/job-worker` — PASS
- Root resolution fixed before sourcing lib.
- `vision)`: inline `image_b64`+`mime_type` accepted without touching the filesystem; file-path inputs still go through `confine … "$OUTROOT"` + existence check (rc=22) — confinement preserved. MIME allowlist enforced (rc=23). `max_tokens` validated via `is_int`.
- Completion path merges `{"ok": true}` into output JSON for chat-kind results (PROD-005); removes `${id}.request.json` / `.continue.json` temp files (verified live: only `.log` remains).
- Extra (unclaimed, benign): `lms` PATH shim for GUI-launched contexts.

### `scripts/studio_api.py` — PASS with scope note
- `"status": row["state"]` alias on `/api/jobs`, `/api/jobs/{id}`, `/wait` (PROD-004) — **verified in live response**: `job.state == job.status == "COMPLETED"`.
- Default model resolution in `submit_job`: chat → `routing.simple_local`, vision → `routing.image_understanding`, each read from `config/studio.json` at request time with hardcoded last-resort fallbacks (PROD-006) — **verified live** (omitted model resolved correctly both times).
- `image_b64` validation: non-empty string, whitespace-stripped, `b64decode(validate=True)`, decoded size `1..196608`, MIME allowlist → 400s (**verified live**, incl. oversized-by-body-cap rejection, see SECURITY_REVIEW).
- **Scope note**: the diff also contains unclaimed additions (authenticated-request audit logging, legacy `/vantage/v1` route handlers, PATCH/DELETE handlers, `input_asset_id` bridge, request-id generation). They are additive and did not break any acceptance check, but they exceed the "surgical" claim; flagged for Gemini to acknowledge in the register. No secrets, no debug prints/`pdb`, no hardcoded personal paths in the diff (grep-verified); test file writes throwaway tokens only inside temp dirs.

## Cross-checks
- Candidate launcher (`scripts/ai-studio-candidate`) untouched by the diff: separate root/DB/token, ports `17802/17809/17810/17817` — isolation intact live.
- `config/studio.json` routing confirms `simple_local=qwen3.8-9b-distill`, `image_understanding=gemma-4-12b-it-heretic` (read-only inspection; no secrets in file).
- Vantage client contract read directly: `_studio_get_json` requires `ok` truthy (`ai_studio.py:130`); poller reads `job.status` (`:179`); vision submits `image_b64`+`mime_type` (`:704+`). The three wire fixes map exactly onto these reads.

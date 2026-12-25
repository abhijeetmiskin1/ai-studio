# Root-Cause Verification (PROD-001…006)

Each claimed root cause was verified against source **and** live behavior.

| ID | Claim | Source verification | Live verification | Verdict |
|---|---|---|---|---|
| PROD-001 | Bash entrypoints hardcoded `$HOME/AI-Studio` → production targeted nonexistent root | Diff replaces default with `BASH_SOURCE[0]`-derived root in all 3 scripts; grep: no `AI-Studio` remnants | `./scripts/ai-studio api start` from repo root resolved correct root, wrote correct pidfile/logs, bound `:17801` | **PASS** |
| PROD-002 | Launcher lacked PID-identity, port-conflict refusal, bounded readiness, graceful stop wait, env propagation | Diff adds `_pid_matches_cmd`/`_port_listener_pid`, 16×0.25s `/healthz` loop, 40×0.25s stop wait, calc/gateway env | Duplicate start idempotent (PID unchanged); own-disposable-listener conflict refused exit 1, listener untouched; stop waited + freed port; stale pid 96428 recovered | **PASS** |
| PROD-003 | `lock_acquire/release` bypassed `db` helper, dropping `AI_STUDIO_DB` | Diff: both now call `db` | Jobs acquired/released locks against prod DB correctly (events `lock_acquired`, `admitted` in live job records) | **PASS** |
| PROD-004 | `/api/jobs/{id}` lacked `status` alias Vantage polls | Diff adds `"status": row["state"]` on list/get/wait | Live poll: `job.state == job.status == "COMPLETED"` (also `QUEUED`…) | **PASS** |
| PROD-005 | Completed output JSON lacked `"ok": true` | job-worker merges `{ok:true}` on completion | Live `/api/job-output/{id}`: `ok=True` with `choices[0].message.content` intact (chat + both visions) | **PASS** |
| PROD-006 | Vision rejected external fixtures; no default model routing | API validates inline `image_b64` (strict b64, ≤192KiB decoded, MIME allowlist); worker accepts inline w/o filesystem; defaults from `config/studio.json` routing | Both fixtures completed via inline b64 with omitted model → `gemma-4-12b-it-heretic`; chat omitted model → `qwen3.8-9b-distill`; negatives 400 | **PASS** |

## Remaining risks (honest)

- **ASH-01 (new, see DEFECTS.md)**: admission memory window shrinks after large models load; chat jobs then queue `WAITING_FOR_MEMORY` with backoff (attempts increment, retry 10s→20s→30s…). Correct memory-safety behavior, but under sustained pressure chat liveness fails — observed live.
- `_pid_matches_cmd` fail-open on empty `ps` output (see SOURCE_REVIEW) — low risk.
- Unclaimed additive API surface in `studio_api.py` (legacy handlers, asset bridge, audit logging) — regression suites still pass; Gemini should reconcile the register.

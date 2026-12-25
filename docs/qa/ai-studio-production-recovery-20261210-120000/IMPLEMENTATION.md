# Implementation Summary (Phase A4)

All changes were made strictly inside `/Users/abhijeetmiskin/AppData/Ai studio`. Zero files were modified in `/Users/abhijeetmiskin/AppData/Vantage`.

## Modified Files

1. **`scripts/ai-studio`**
   - Resolved `_DEFAULT_STUDIO` dynamically from `BASH_SOURCE[0]` so `STUDIO` defaults to the repository root when `AI_STUDIO_ROOT` is unset, preserving `PORT=17801` and `CALC_PORT=17806`.
   - Added `_pid_matches_cmd()` and `_port_listener_pid()` helpers.
   - Hardened `cmd_api_start()`: verifies PID identity (`studio_api.py`), clears stale PID files, detects port conflicts without killing unrelated processes, passes `AI_STUDIO_CALC_PORT` and `AI_STUDIO_GATEWAY_PORT`, and uses a bounded 16 x 0.25s `/healthz` readiness loop.
   - Hardened `cmd_api_stop()`: verifies PID identity before signaling and waits up to 10s (40 x 0.25s) for clean exit before removing `api.pid`.
   - Updated `cmd_calc_start()` and `cmd_gateway_start()` to pass `AI_STUDIO_ROOT="$STUDIO"` (and dynamic `CALC_PORT`/`AI_STUDIO_GATEWAY_PORT`) and clean stale PID files on failure.

2. **`scripts/studio-lib.sh`**
   - Resolved `_DEFAULT_STUDIO` dynamically from `BASH_SOURCE[0]`.
   - Updated `lock_acquire()` and `lock_release()` to invoke `db` so `AI_STUDIO_DB="$DB"` is always propagated.

3. **`scripts/studio_api.py`**
   - Added `"status": row["state"]` alongside `"state"` on `GET /api/jobs`, `GET /api/jobs/{id}`, and `GET /api/jobs/{id}/wait` (additive, backward-compatible).
   - Added default model resolution in `submit_job()` from `config/studio.json` when `model` is omitted (`routing.simple_local` -> `qwen3.8-9b-distill` for `chat`; `routing.image_understanding` -> `gemma-4-12b-it-heretic` for `vision`).
   - Added strict validation for `vision` `image_b64` + `mime_type` (non-empty valid base64, decoded size `1..196608` bytes, MIME allowlist `image/png|jpeg|webp|gif`).

4. **`scripts/job-worker`**
   - Resolved `_DEFAULT_STUDIO` dynamically from `BASH_SOURCE[0]` before sourcing `studio-lib.sh`.
   - Updated `vision)` in `build_command()` to accept validated inline `image_b64` + `mime_type` directly (no persistent fixture files in `outputs/`) while preserving strict `confine "$vimg" "$OUTROOT"` for file-path inputs (`.image // .image_path`).
   - Updated `RESULT_KIND="chat"` completion handling to merge `{"ok": true}` into `OUTPATH` JSON while keeping all existing OpenAI-compatible fields (`choices`, `usage`, `model`) intact, and to delete temporary `${LOGDIR}/${id}.request.json` and `${LOGDIR}/${id}.continue.json` after execution.

## Added Files

- **`tests/test_production_recovery.py`** — 28 focused regression assertions covering all fixes above.
- **`docs/learning/PRODUCTION_API_RECOVERY_PLI.md`** — Project Learning Intelligence documentation.

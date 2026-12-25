# Root Cause Analysis

## Summary

Investigation of AI Studio source code, launcher scripts, configuration, runtime logs, and Vantage's read-only interop client (`/Users/abhijeetmiskin/AppData/Vantage/jarvis/interop/ai_studio.py`) proved **two interlocking defect layers**:

1. **Production Startup & Lifecycle Defects** — why `127.0.0.1:17801` was not listening and failed to start cleanly.
2. **Vantage Gate 3 Wire-Contract Defects** — why Vantage chat and vision requests would have failed even after `:17801` started listening.

---

## Layer 1: Production Startup & Lifecycle Defects

### 1.1 Stale Hardcoded Root Path in Bash Entrypoints
- `scripts/ai-studio:7`, `scripts/studio-lib.sh:5`, and `scripts/job-worker:7-9` all defaulted `STUDIO="${AI_STUDIO_ROOT:-${HOME}/AI-Studio}"`.
- Unlike the Python services (`studio_api.py`, `studio_db.py`, `gateway.py`, `calc_service.py`), which derive `_DEFAULT_STUDIO` from `__file__`, the Bash scripts ignored their own location.
- Because the repository lives at `/Users/abhijeetmiskin/AppData/Ai studio`, invoking `./scripts/ai-studio start` without explicitly exporting `AI_STUDIO_ROOT` pointed at the nonexistent/stale `~/AI-Studio` path.
- Meanwhile, the native macOS app (`native/AIStudio/Sources/AIStudio/Core/Services/ServiceManager.swift:9`) intentionally launches `scripts/ai-studio-candidate` (`:17802`), so launching the app never started production `:17801` (last started `2026-12-05`, leaving stale `logs/run/api.pid` = `96428`).

### 1.2 Launcher Lifecycle & Environment Gaps
- `cmd_api_start()` did not verify that an existing `api.pid` belonged to `studio_api.py` (recycled PID hazard), did not detect TCP port conflicts on `127.0.0.1:${PORT}`, did not propagate `AI_STUDIO_CALC_PORT` or `AI_STUDIO_GATEWAY_PORT`, used a single `sleep 1` instead of a bounded `/healthz` readiness loop, and left stale PID files behind on startup failure.
- `cmd_api_stop()` did not verify PID identity before `kill` and did not wait for process exit before returning, risking port-bind races during `restart`.
- `cmd_calc_start()` and `cmd_gateway_start()` omitted `AI_STUDIO_ROOT="$STUDIO"` (and `cmd_calc_start()` hardcoded `127.0.0.1:17806` in output even when `CALC_PORT` was overridden).
- `scripts/studio-lib.sh` `lock_acquire()` and `lock_release()` called `$PY "$DBTOOL"` directly instead of `db`, dropping `AI_STUDIO_DB="$DB"`.

---

## Layer 2: Vantage Gate 3 Chat & Vision Contract Defects

### 2.1 Missing `status` Field on `GET /api/jobs/{id}`
- `scripts/studio_api.py` returned SQLite `jobs` rows with `"state": "COMPLETED"` but no `"status"` key.
- Vantage's `AiStudioClient._studio_post_job()` (`jarvis/interop/ai_studio.py:158`) polls `jobj.get("status")` for completion; without `"status"`, Vantage received `""` and polled until timeout.

### 2.2 Missing `"ok": true` Envelope on `/api/job-output/{id}`
- `scripts/job-worker` copied raw LM Studio completion JSON (`{"choices": [...]}`) into `outputs/chat/{id}.json` without `"ok": true`.
- Vantage's `_studio_get_json("/api/job-output/{id}")` (`jarvis/interop/ai_studio.py:115`) requires `parsed.get("ok")` to be truthy, rejecting valid completions otherwise.

### 2.3 Vision `image_b64` & Default Model Routing
- Vantage's `_vision_studio_api()` submits `{"prompt": ..., "image": "<fixture-path>", "image_b64": "<base64>", "mime_type": "image/png"}` without always specifying `model`.
- `scripts/job-worker` `vision)` only checked `.image` with `confine "$vimg" "$OUTROOT"` (returning error `22` for external fixture paths) and ignored `image_b64` and `image_path`.
- `scripts/studio_api.py` `submit_job()` did not resolve default `chat` or `vision` models from `config/studio.json` when `model` was omitted, nor validate inline `image_b64` / `mime_type`.

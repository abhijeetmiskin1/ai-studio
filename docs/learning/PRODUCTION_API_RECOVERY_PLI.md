# AI Studio Production API Recovery — Project Learning Intelligence (PLI)

**Updated:** 2026-12-10  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Scope:** Production API frontend (`127.0.0.1:17801`), job worker (`scripts/job-worker`), launcher (`scripts/ai-studio`), shared library (`scripts/studio-lib.sh`), and Vantage Gate 3 interoperability.

---

## 1. Architecture of AI Studio Production vs. Candidate Stacks

AI Studio runs two deliberately isolated local stacks sharing the same codebase:

| Stack | Launcher | Root | API Port | Calc Port | Gateway Port | Compute Port | Primary Consumer |
|---|---|---|---:|---:|---:|---:|---|
| **Production** | `scripts/ai-studio` | Repo root (`/Users/abhijeetmiskin/AppData/Ai studio`) | `17801` | `17806` | `17807` | N/A (candidate-only) | Vantage (`127.0.0.1:17801`), external local integrations, CLI |
| **Candidate** | `scripts/ai-studio-candidate` | `<repo>/candidate` | `17802` | `17809` | `17817` | `17810` | Native macOS AI Studio app (`ServiceManager.swift` / `StudioPortConfig.swift`) |

Both stacks share the LM Studio inference backend on `127.0.0.1:1234` and use SQLite (`registry/studio.db` vs `candidate/registry/studio.db`) as the single source of truth for jobs, events, leases, and usage analytics.

## 2. Service Port Map & Ownership

- **`127.0.0.1:1234`**: LM Studio OpenAI-compatible server (external; started by `ai-studio start` if absent, never killed on `stop` unless `--unload-external` is passed).
- **`127.0.0.1:17801`**: Production `scripts/studio_api.py` (authenticated, loopback-only, `X-Studio-Request: 1` required on mutations).
- **`127.0.0.1:17806`**: Production `scripts/calc_service.py` (deterministic math service).
- **`127.0.0.1:17807`**: Production `scripts/gateway.py` (opt-in managed OpenAI gateway).
- **`127.0.0.1:17802` / `17809` / `17810` / `17817`**: Candidate stack (isolated; **never** substitute `:17802` for production `:17801`).

## 3. Root Cause of the Production `:17801` Outage & Gate 3 Contract Gaps

Two interlocking layers caused the outage and would have blocked Vantage Gate 3:

1. **Stale Hardcoded Root Path + Lifecycle Gaps (`scripts/ai-studio`, `scripts/studio-lib.sh`, `scripts/job-worker`)**:
   - All three Bash entrypoints hardcoded `STUDIO="${AI_STUDIO_ROOT:-${HOME}/AI-Studio}"` even after the repository moved to `/Users/abhijeetmiskin/AppData/Ai studio`. Running `scripts/ai-studio start` without explicitly setting `AI_STUDIO_ROOT` targeted the stale `~/AI-Studio` path.
   - Meanwhile, the native macOS app (`ServiceManager.swift`) launches `scripts/ai-studio-candidate` (`:17802`), leaving production `:17801` dark since `2026-12-05 01:14:10` with a stale `logs/run/api.pid` (`96428`).
   - `cmd_api_start()` lacked PID-identity verification, port-conflict detection, bounded `/healthz` readiness polling, and `AI_STUDIO_CALC_PORT`/`AI_STUDIO_GATEWAY_PORT` propagation; `cmd_api_stop()` did not verify PID identity or wait for exit; `studio-lib.sh` `lock_acquire`/`lock_release` bypassed `AI_STUDIO_DB="$DB"`.
2. **Vantage Gate 3 Wire-Contract Gaps (`scripts/studio_api.py`, `scripts/job-worker`)**:
   - `GET /api/jobs/{id}` and `GET /api/jobs/{id}/wait` returned `job.state` without a `job.status` alias; Vantage's `AiStudioClient._studio_post_job()` reads `jobj.get("status")` and would poll until timeout.
   - `job-worker` wrote raw LM Studio JSON (`{"choices": [...]}`) to `outputs/chat/{id}.json` without `"ok": true`; Vantage's `_studio_get_json("/api/job-output/{id}")` requires `parsed.get("ok")` truthy.
   - `job-worker` `vision)` only accepted `.image` confined inside `outputs/` and ignored Vantage's inline `image_b64` + `mime_type` payload (as well as `image_path` from `input_asset_id`), and `submit_job()` did not resolve default chat/vision models when `model` was omitted.

## 4. Production Startup & Shutdown Procedures

From `/Users/abhijeetmiskin/AppData/Ai studio`:

- **Start full production stack**: `./scripts/ai-studio start`
- **Start API only**: `./scripts/ai-studio api start`
- **Start worker only**: `./scripts/ai-studio worker start`
- **Check status**: `./scripts/ai-studio status`
- **Stop production stack (leaves LM Studio running)**: `./scripts/ai-studio stop`
- **Restart production stack**: `./scripts/ai-studio restart`

## 5. Authentication & Security Invariants

- Loopback-only binding (`127.0.0.1:17801`) by default (`AI_STUDIO_REMOTE_ENABLED=0`).
- `Host` and `Origin` header validation (`ALLOWED_HOSTS`, `ALLOWED_ORIGINS`).
- Bearer token (`config/api_token`, mode `0600`) or scoped `api_clients` tokens; `X-Studio-Request: 1` mandatory on all `POST`/`PATCH`/`DELETE`.
- Path confinement (`confine "$vimg" "$OUTROOT"`) remains strictly enforced whenever `vision` reads from a file path; inline `image_b64` is validated at ingress (strict base64 decode, `1..196608` decoded bytes, MIME allowlist `image/png|jpeg|webp|gif`), never written as a persistent file in `outputs/`, and temporary request JSONs under `logs/jobs/` are deleted after execution.
- Launcher never kills unrelated processes: both `cmd_api_start` (port conflict) and `cmd_api_stop` (recycled PID) verify process identity (`studio_api.py`) before acting.

## 6. Model Routing & Readiness

Defined in `config/studio.json` under `routing`:
- **`chat` default (`simple_local`)**: `qwen3.8-9b-distill` (GGUF Q4_K_M, ~5.78 GB)
- **`vision` default (`image_understanding`)**: `gemma-4-12b-it-heretic` (GGUF Q4_K_M, ~7.56 GB, `vision: true`)

When a client omits `model` on `POST /api/jobs` for `chat` or `vision`, `studio_api.py` resolves the default from `config/studio.json`.

## 7. Vantage Interoperability Contract (`127.0.0.1:17801`)

Vantage's `jarvis/interop/ai_studio.py` interacts with production AI Studio via:
1. `GET /healthz` (unauthenticated health probe)
2. `GET /api/status`, `GET /api/capabilities`, `GET /api/models` (Bearer auth)
3. `POST /api/jobs` (`X-Studio-Request: 1` + Bearer auth) with `capability: "chat"` or `"vision"`
4. `GET /api/jobs/{id}` polling `job.status` (and `job.state`) until `COMPLETED`
5. `GET /api/job-output/{id}` expecting `{"ok": true, "choices": [{"message": {"content": "..."}}]}`

## 8. Regression & Verification Suite

Run before any release or launcher change:
```bash
bash -n scripts/ai-studio scripts/ai-studio-candidate scripts/studio-lib.sh scripts/job-worker
python3 -m py_compile scripts/studio_api.py tests/test_production_recovery.py
python3 tests/test_production_recovery.py
python3 tests/test_central_platform.py
python3 tests/test_qa_remediation.py
```

## 9. Troubleshooting Playbook

- **Port `17801` refused to start with `already in use by PID ...`**: Run `lsof -nP -iTCP:17801 -sTCP:LISTEN` to inspect the owner. Do not blindly kill unknown services.
- **`API failed readiness check`**: Inspect `logs/api.log` for Python import/config/DB errors.
- **Jobs stay `QUEUED`**: Check `./scripts/ai-studio status` and `logs/worker.log` / `logs/worker.out`; verify `job-worker` is running and LM Studio is listening on `127.0.0.1:1234`.
- **Vision returns `400`**: Check that `image_b64` is valid base64, decoded size `<= 196608` bytes, and `mime_type` is one of `image/png`, `image/jpeg`, `image/webp`, `image/gif`.

## 10. Non-Regression Guardrails

- Never edit `/Users/abhijeetmiskin/AppData/Vantage` to work around AI Studio defects.
- Never point Vantage production defaults to candidate `:17802`.
- Never log or echo raw contents of `config/api_token`, `config/compute_token`, or `config/mcp_client_token`.

## 11. Independent Acceptance Additions (2026-12-10, owner-Mac verified)

1. **Admission windows move.** A job system admitting by current free memory
   behaves differently before/after large models load. Chat completed in ~5s
   at 06:52Z (admission 15,114MB) and starved at 07:00Z (admission ~2,600MB)
   with zero code change. Acceptance must test under both cold and warm
   memory states; clients need a queued-state story (`WAITING_FOR_MEMORY`).
2. **`lsof` free ≠ bindable.** Orphaned `TIME_WAIT` sockets from a just-stopped
   server block a fresh bind without `SO_REUSEADDR` even though no listener
   exists. Diagnose with `netstat -anv -p tcp | grep <port>`. Servers using
   reuse restart instantly; naive probes fail with EADDRINUSE.
3. **Poll the shape the client reads.** `GET /api/jobs/{id}` nests state under
   `job.*`. A poller reading top-level `state` hallucinates a hang. Print one
   raw terminal response before writing any poll loop.
4. **Budget clamps are product decisions.** Vantage clamps interop exchanges
   to 60s. Honest semantics, wrong fit for queued local inference — surface
   job ids for resumption instead of dead-end timeouts.
5. **Negotiate protocols; don't string-match errors.** Falling back to the
   native API only on `"HTTP 404"` missed the server's real 403 refusal.
   Discover once, pin the protocol, then call.
6. **76/76 automated ≠ production-accepted.** The suite passed in-process
   while `:17801` had been down for five days. Live lifecycle checks
   (duplicate start, stale PID, port conflict, restart) are where launcher
   defects actually hide.

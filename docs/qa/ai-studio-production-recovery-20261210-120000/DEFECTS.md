# Defects Register

| ID | Severity | Component | Description | Status |
|---|---|---|---|---|
| **PROD-001** | Blocker | `scripts/ai-studio`, `scripts/studio-lib.sh`, `scripts/job-worker` | Hardcoded `${HOME}/AI-Studio` default root path caused production CLI/worker to target stale path after repo relocation to `/Users/abhijeetmiskin/AppData/Ai studio`. | **FIXED (Part A)** — verified by unit test; live startup awaiting Part B |
| **PROD-002** | High | `scripts/ai-studio` | `cmd_api_start`/`cmd_api_stop` lacked PID-identity check, port-conflict refusal, bounded `/healthz` readiness poll, graceful stop wait, and calc/gateway env propagation. | **FIXED (Part A)** — verified by unit test; live lifecycle awaiting Part C4 |
| **PROD-003** | Medium | `scripts/studio-lib.sh` | `lock_acquire` and `lock_release` bypassed `db` helper, dropping `AI_STUDIO_DB="$DB"`. | **FIXED (Part A)** — verified by isolated DB test |
| **PROD-004** | Blocker (Gate 3) | `scripts/studio_api.py` | `GET /api/jobs/{id}` and `/wait` returned `state` without `status` alias; Vantage's `AiStudioClient` polls `job.status`. | **FIXED (Part A)** — verified by in-process wire test; live check awaiting Part C2/D |
| **PROD-005** | Blocker (Gate 3) | `scripts/job-worker` | Completed chat/vision output JSON omitted `"ok": true`; Vantage's `_studio_get_json` requires `ok` truthy. | **FIXED (Part A)** — verified by unit test; live check awaiting Part C2/D |
| **PROD-006** | Blocker (Gate 3) | `scripts/studio_api.py`, `scripts/job-worker` | Vision jobs rejected external fixture paths with `image_b64` and lacked default model routing when `model` was omitted. | **FIXED (Part A)** — verified by unit & wire tests; live check awaiting Part C3/D |

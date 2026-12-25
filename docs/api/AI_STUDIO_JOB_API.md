# AI Studio Job & Execution API

## Asynchronous Job Contract
Long-running generation and model lifecycle operations (`chat`, `image`, `image_edit`, `tts`, `stt`, `music`, `audio_op`, `vision`, `codegen`, `training`, `fastmetal_video`, `model_load`, `model_unload`, `benchmark`, `mode_set`) execute asynchronously via `scripts/job-worker`:
- `POST /api/jobs` — Submit job with `capability`, optional `model`, `payload`, and optional `Idempotency-Key` header (deduplicates retries per client). Server computes `est_memory_mb`; caller-supplied `est_mb` is rejected (`400`).
- `GET /api/jobs` — Master sees all jobs; scoped clients see only their own jobs.
- `GET /api/jobs/{id}` — Job status (`QUEUED`, `WAITING_FOR_MEMORY`, `WAITING_FOR_LEASE`, `LOADING`, `RUNNING`, `COMPLETED`, `FAILED`, `CANCELLED`) + lifecycle `events`.
- `GET /api/jobs/{id}/wait?timeout=20` — Long-poll up to 60s until terminal state.
- `POST /api/jobs/{id}/cancel` (`jobs:cancel`) — Sets `cancel_requested=1` on active jobs owned by caller.
- `GET /api/artifacts/{id}/file` — Streams job output with `O_NOFOLLOW` containment under `outputs/`.

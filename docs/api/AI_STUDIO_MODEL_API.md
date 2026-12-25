# AI Studio Model API

## Endpoints
- `GET /api/v1/models?modality=&provider=&state=&q=` — Returns merged catalog with `id`, `provider`, `capabilities`, `state` (`busy`/`loaded`/`available`/`installed`/`listed`), `active_jobs`, `active_leases`, and `can_unload_safely`.
- `GET /api/v1/models/providers` — Summarizes each provider (`lmstudio`, `mlx`, `mflux`, `acestep`, `whisper`, `qwen_tts`, `comfyui`) with health and count.
- `POST /api/v1/models/route` — Body: `{"task_type": "text_generation", "model": null, "require_capabilities": []}`. Returns `200` with selected model, `404` (`MODEL_NOT_FOUND`), or `422` (`CAPABILITY_MISMATCH`).
- `POST /api/models/{id}/load` / `unload` / `activity` / `benchmark` — Requires `models:manage` scope; lifecycle mutations enqueue asynchronous jobs in `studio.db`.

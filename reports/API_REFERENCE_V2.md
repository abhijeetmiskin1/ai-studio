# API Reference V2

Base URL: `http://127.0.0.1:17801` — loopback only.
Auth: `Authorization: Bearer <token>` where the token is in
`~/AI-Studio/config/api_token` (0600). The browser UI exchanges it for an
HttpOnly `SameSite=Strict` cookie at `POST /api/login`.

Mutations require the header `X-Studio-Request: 1` (CSRF defence) **and**
authentication. Bodies are JSON, capped at 256 KB.

| Code | Meaning |
|---|---|
| 200/201 | success |
| 400 | invalid parameter |
| 401 | missing/incorrect token |
| 403 | missing `X-Studio-Request` |
| 404 | unknown path / object |
| 409 | job not active (cancel) |
| 501 | action not supported over HTTP |

## Read

### `GET /healthz` (no auth)
```json
{"ok": true, "worker": true, "lock": "free"}
```

### `GET /api/status`
```json
{"ok":true,"status":{
  "at":"2026-11-28T14:23:07Z","mode":"balanced",
  "memory":{"free_pct":40,"headroom_mb":4892,"admission_mb":6758,
            "swap_used_mb":11340.5,"loaded_models":1},
  "disk":{"free_gb":1467.2,"total_gb":1863.0},
  "models_available":8,
  "models_loaded":[{"id":"mist-8b","state":"loaded","quantization":"Q4_K_S"}],
  "active_jobs":[],"job_counts":{"COMPLETED":12},
  "approvals_pending":0,"lock":"free","worker":true}}
```

### `GET /api/models`
LM Studio catalogue with `state` (`loaded` / `not-loaded`), `arch`,
`quantization`, `max_context`, `publisher`.

### `GET /api/capabilities`
Allowlisted capabilities plus notes.

### `GET /api/jobs?` / `GET /api/jobs/<id>`
`job` object plus `events[]` for a single job.

### `GET /api/job-output/<id>`
Returns the job's output file (JSON or text), confined to `outputs/`.
Use this instead of reading paths directly.

### `GET /api/outputs` / `GET /api/outputs/<name>`
Gallery listing and individual file (images, audio) with `O_NOFOLLOW`.

### `GET /api/approvals`
Pending and decided approvals.

### `GET /api/benchmarks`
Parsed benchmark JSON files.

### `GET /api/downloads` / `GET /api/storage` / `GET /api/security`
Snapshots written by the CLI (`ai-studio downloads refresh`,
`ai-studio storage-json`, `ai-studio security audit`).

## Write

### `POST /api/login`
```json
{"token":"<token>"}
```
Sets `studio_session` cookie (HttpOnly, SameSite=Strict, 24 h).

### `POST /api/jobs`
```json
{"capability":"image","model":"z-image-turbo",
 "payload":{"prompt":"a robot","width":512,"height":512,"steps":8,"seed":42}}
```
→ `201 {"ok":true,"id":"a86caa608289"}`

Capabilities: `chat image image_edit tts stt benchmark model_load model_unload
rag_ingest rag_query mode_set`.

### `POST /api/jobs/<id>/cancel`
→ `{"ok":true,"cancel_requested":"<id>"}` or `409` if not active.

### `POST /api/models/<model>/load`
Body `{"context":8192}` → queues a `model_load` job.

### `POST /api/models/<model>/unload`
Queues `model_unload` (`lms unload --all`). This is a studio action; pair it with
an approval if other apps use the server.

### `POST /api/models/<model>/benchmark`
Queues a benchmark job.

### `POST /api/mode`
```json
{"mode":"eco"}
```
Queues `mode_set`; the worker rewrites `config/studio.json`.

### `POST /api/approvals/<id>`
```json
{"decision":"approved"}
```

## Payload contracts (validated by the worker)

| Capability | Fields |
|---|---|
| chat | `messages[]`, `max_tokens` (≤2048), `reasoning_effort` |
| image | `prompt`, `width/height` 128–1536, `steps` 1–50, `seed` |
| image_edit | `image` (path under outputs/images), `prompt`, `steps`, `seed` |
| tts | `text`, `voice` (allowlist), `lang_code` (2 letters) |
| stt | `audio` (path under outputs), `language` |
| rag_ingest | `path` (under $HOME, not secret), `collection` |
| rag_query | `query`, `collection`, `k` (≤20) |
| model_load | `context` 512–131072, `parallel`, `ttl` |
| model_unload | — |
| mode_set | `mode` ∈ eco/balanced/power/creative |

Anything else is rejected with `400 unsupported capability` or `FAILED
invalid parameters`, never silently coerced.

## LM Studio (unchanged, separate origin)

`http://127.0.0.1:1234/v1` — OpenAI-compatible; `:1234/api/v0/models` — native
catalogue with `state`. See `reports/API_REFERENCE.md` for chat/JSON/tools/embeddings
examples.

## Client examples

```bash
TOKEN=$(cat ~/AI-Studio/config/api_token)
curl -s -H "Authorization: Bearer $TOKEN" http://127.0.0.1:17801/api/status | jq .status.memory
curl -s -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
     -H 'X-Studio-Request: 1' -X POST http://127.0.0.1:17801/api/jobs \
     -d '{"capability":"tts","payload":{"text":"hello","voice":"serena"}}'
```

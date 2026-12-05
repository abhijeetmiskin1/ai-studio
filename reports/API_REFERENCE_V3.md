# API Reference V3

Changes from V2 are marked **new**. Everything is loopback-only at
`http://127.0.0.1:17801`.

## 1. Transport security (new)

| Rule | Behaviour |
|---|---|
| `Host` allowlist | only `127.0.0.1:17801`, `localhost:17801`, `[::1]:17801`; anything else → **421** |
| `Origin` allowlist | mutations with a foreign `Origin` → **403** |
| Auth | `Authorization: Bearer <token>` or HttpOnly `SameSite=Strict` session cookie |
| CSRF | mutations require `X-Studio-Request: 1` → otherwise **403** |
| Body cap | 256 KB → **400** |
| Model ids | reject `..` and traversal-shaped values → **400** |

## 2. New read endpoints

### `GET /api/leases`
```json
{"ok":true,"leases":[{"id":"ba5cf5e86e70","model":"qwen3.8-9b-distill",
  "job_id":"5c2f37b0aa82","owner":"studio","acquired_at":"…",
  "renewed_at":"…","expires_at":"…","state":"active"}]}
```
Only unexpired active leases are returned.

### `GET /api/usage`
Per-model last use and best observed peak:
```json
{"ok":true,"usage":[{"model":"qwen3.8-9b-distill",
  "last_used_at":"2026-11-28T19:36:08Z","last_job_id":"…",
  "peak_memory_mb":5800,"load_count":2}]}
```

### `GET /api/memory`
```json
{"ok":true,"current":{"free_pct":44,"compressor_pct":44,
  "swap_used_mb":4803,"swap_growth_mb":-16,"admission_mb":7249,
  "pressure":"green","recommendation":"Headroom is adequate…",
  "top":"Virtualization.VirtualMachine:1314MB qemu…:644MB Claude:434MB"},
 "history":[ … up to 60 samples … ]}
```

### `GET /api/route?task=<text>` (new)
```json
{"ok":true,"decision":{"model":"mist-8b","reason":"cybersecurity knowledge",
  "est_mb":6000,"admission_mb":7249,"fallback":false,"context":4096,
  "warning":""}}
```

## 3. Job object additions (new fields)

`attempts`, `next_attempt_at`, `wait_reason`, `lease_id`.

New state: `WAITING_FOR_LEASE`.

Example of an explainable wait:
```json
{"state":"WAITING_FOR_LEASE","attempts":2,
 "wait_reason":"model qwen3.8-9b-distill is leased or used within 30s",
 "next_attempt_at":"2026-11-28T19:36:40Z"}
```

## 4. Capabilities (new entries)

`music` — **currently always fails** with
`music backend incompatible: mlx-audio 0.6.8 has no acestep music support`.

`audio_op` — payload `{op, input, format?, rate?}` where `op` ∈
`normalize|trim|convert|resample|extract|waveform`, `input` must be under
`outputs/`, `format` ∈ `wav|mp3|flac|m4a|ogg`, `rate` 8–96 kHz.

`rag_answer` — payload `{query, collection, k, model?}`; returns a grounded
answer with citations, or `NOT_FOUND`.

## 5. Status additions

`/api/status` now includes `leases_active`, `jobs_waiting`, and `unavailable`
(e.g. the music blocker text) so the UI can disable unsupported controls instead
of pretending they work.

## 6. Error semantics

| Code | Meaning |
|---|---|
| 400 | validation failure (capability, model id, payload, body size) |
| 401 | missing/wrong token |
| 403 | missing CSRF header, or cross-origin |
| 404 | unknown path/object, or symlink refused |
| 409 | cancel of a non-active job |
| 421 | unexpected `Host` |
| 501 | action not exposed over HTTP |

A job rejected for invalid parameters ends `FAILED` with a specific message; it
is never silently coerced.

## 7. Example session

```bash
T=$(cat ~/AI-Studio/config/api_token)
curl -s -H "Authorization: Bearer $T" http://127.0.0.1:17801/api/memory | jq .current.pressure
curl -s -H "Authorization: Bearer $T" "http://127.0.0.1:17801/api/route?task=write%20python" | jq .decision
curl -s -H "Authorization: Bearer $T" -H 'Content-Type: application/json' \
     -H 'X-Studio-Request: 1' -X POST http://127.0.0.1:17801/api/jobs \
     -d '{"capability":"audio_op","payload":{"op":"normalize","input":"/Users/abhijeetmiskin/AI-Studio/outputs/audio/x.wav"}}'
```

# API Acceptance — `127.0.0.1:17801` Basics

Raw: `logs/API_BASICS_RAW.txt`. Token read from `config/api_token` into the
harness only (len 43, never printed).

| Check | Result |
|---|---|
| `GET /healthz` (no auth) | **200** `{"ok": true, "worker": true, "lock": "free", "api_version": "v1"}` (~1.5ms) |
| `GET /api/status` (no auth) | **401** `{"ok": false, "error": …}` — auth enforced |
| `GET /api/status` (auth) | **200**, `ok:true`, `status.worker=true`, `models_available=12` (6ms) |
| `GET /api/capabilities` (auth) | **200**, `ok:true`; `chat` (POST `/api/jobs`, models incl. `qwen3.8-9b-distill`) + `vision` + others listed |
| `GET /api/models` (auth) | **200**, `ok:true`; 12 model ids incl. `gemma-4-12b-it-heretic`, `qwen3.8-9b-distill` |

Structure validated (keys/envelope), not merely HTTP 200. Loopback-only
bind confirmed via `lsof` (`127.0.0.1:17801`).

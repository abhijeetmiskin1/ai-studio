# Live Production API Acceptance (`127.0.0.1:17801`)

**Status:** `NOT RUN (AWAITING CLAUDE CODE DESKTOP OWNER-MAC EXECUTION)`

## Pre-Flight In-Process Verification (Part A)

Verified via in-process HTTP/1.1 wire shim in `tests/test_production_recovery.py` (**15/15 PASS**):
- `GET /healthz` -> `200 {"ok": true, ...}`
- Unauthenticated `GET /api/status` -> `401`
- Authenticated `GET /api/status`, `GET /api/capabilities`, `GET /api/models` -> `200 {"ok": true, ...}`

## Part C1 Live Verification Procedure (For Claude Code Desktop)

Against `http://127.0.0.1:17801` (using the local API bearer token without printing or logging its value):
1. Confirm unauthenticated `GET /api/status` returns HTTP `401`.
2. Confirm authenticated `GET /api/status` returns HTTP `200` with `ok: true`, `status.worker: true`, and `status.models_available > 0`.
3. Confirm authenticated `GET /api/capabilities` returns HTTP `200` with `ok: true` and `chat` + `vision` capabilities listed.
4. Confirm authenticated `GET /api/models` returns HTTP `200` with `ok: true` and available LM Studio models.

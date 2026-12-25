# AI Studio 1.5.35 — Owner Live Acceptance Checklist (Phase 2)

These 5 live-environment checks were classified as `BLOCKED` inside the sandbox (local TCP bind restriction, missing `lms` CLI in sandbox PATH, Vantage repo outside connected folders, and macOS WindowServer `-10827` restriction). Run them on your Mac to complete live verification.

## 1. Localhost HTTP Verification & Group 2 Latency
- Start AI Studio so the local API listens on `127.0.0.1:17802`.
- Verify `GET /healthz`, `GET /api/v1/openapi.yaml`, `GET /api/v1/models/providers`, and `GET /api/v1/models` return `200`.
- Measure 20 sequential localhost HTTP requests to `/healthz`, `/api/v1/models`, and `/api/v1/requests?limit=20` and record p50/p95/max latency separately from Group 1 in-process benchmarks.

## 2. Live LM Studio Lifecycle (Load, Safe Unload, Switch)
- Ensure LM Studio (`127.0.0.1:1234`) and the AI Studio worker are running.
- Verify `GET /api/v1/models/{id}` reports `supports_load`, `supports_unload`, and `supports_switch`.
- Queue `POST /api/v1/models/{id}/load` (`201 QUEUED`) and confirm completion.
- Verify `POST /api/v1/models/{id}/unload` returns `409 ACTIVE_WORKLOAD_CONFLICT` while an active lease or job exists, and `201 QUEUED` when idle or `{"force": true}`.
- Verify `POST /api/v1/models/{id}/switch` returns `202` with `unload_jobs` and `load_job_id`.

## 3. Group 3 — Second Device Pairing & Access
- In **AI Studio → API Server → Device pairing**, generate a 10-minute one-time pairing code.
- Claim the code from a second device on your private LAN or VPN via `POST /api/v1/pairing/claim` to obtain a scoped device credential.
- Call `GET /api/v1/models` from the second device and confirm the entry appears in **API Server → Operational activity & request attribution** with the paired `device_id`, `app_name`, and `request_id`.

## 4. Live Vantage Integration
- Pair Vantage with scopes `status:read,models:read,chat:execute,jobs:read,artifacts:read,assets:upload,vision:analyze`.
- Point `integrations/vantage/vantage_adapter.py` (`StudioClient`) at `http://127.0.0.1:17802` with the paired credential.
- Verify `list_models()`, image upload + `GET /api/v1/assets/{id}/verify` (`intact: true`), and submitting a `vision` job using `input_asset_id` (`201` with `app_name="Vantage"` logged in `/api/v1/requests`).

## 5. Manual macOS GUI Visual Acceptance
Open `native/AIStudio/build/AI Studio 1.5.35.app` and check:
- **API Server → Device pairing**: Code generation, expiry display, and Copy button.
- **API Server → Operational activity & request attribution**: `All / Completed / Denied / Failed` filter, Refresh button, HTTP status pills, model/client/device columns, latency (`ms`), and `request_id` (zero secrets/prompts displayed).
- **Media Library (`LibraryView`)**: Image preview, audio playback, SHA-256 metadata, favorite/sharing toggles.
- **Live Models & Model Library**: Provider badges and lifecycle state pills render cleanly.

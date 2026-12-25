# AI Studio Central Platform API Reference

- **Base URL (Control Plane)**: `http://127.0.0.1:17802` (default candidate port; loopback-only unless `AI_STUDIO_REMOTE_ENABLED=1`)
- **Base URL (Managed OpenAI Gateway)**: `http://127.0.0.1:17817`
- **Machine-Readable Spec**: `GET /api/v1/openapi.yaml` (`docs/api/AI_STUDIO_OPENAPI.yaml`)
- **Correlation Header**: Every response includes `X-Request-Id: req_<16-hex>` matching `request_logs.request_id`.
- **CSRF / Mutation Guard**: All `POST`, `PATCH`, and `DELETE` requests require `X-Studio-Request: 1`.

## Endpoint Summary
| Method | Path | Required Scope | Purpose |
|---|---|---|---|
| `GET` | `/healthz` | Public | Health, worker status, API version |
| `GET` | `/api/v1/models` | `status:read` or `models:read` | Unified model catalog with live states |
| `GET` | `/api/v1/models/providers` | `status:read` or `models:read` | Provider availability & counts |
| `POST` | `/api/v1/models/route` | `status:read`, `models:read`, or `models:use` | Modality-safe routing decision |
| `POST` | `/api/v1/pairing/create` | Master or `devices:manage` | Generate 1-time 10-min pairing code |
| `POST` | `/api/v1/pairing/claim` | Public (`X-Studio-Request: 1`) | Exchange pairing code for scoped token |
| `GET` | `/api/v1/devices` | Master or `devices:manage` | List paired devices and status |
| `POST` | `/api/v1/devices/{id}/rotate` | Master or `devices:manage` | Rotate device token immediately |
| `POST` | `/api/clients/{id}/revoke` | Master | Revoke client token immediately |
| `GET` | `/api/v1/assets` | `artifacts:read` or `assets:read` | List owned + shared media assets |
| `POST` | `/api/v1/assets` | `assets:upload` | Upload validated binary asset (<=100 MB) |
| `GET` | `/api/v1/assets/{id}` | `artifacts:read` or `assets:read` | Inspect asset metadata & SHA-256 |
| `PATCH` | `/api/v1/assets/{id}` | Owner or Master | Update `sharing_scope`, tags, collection, favorite |
| `DELETE` | `/api/v1/assets/{id}` | `assets:delete` + Owner/Master | Permanently delete owned asset |
| `GET` | `/api/v1/assets/{id}/stream` | `artifacts:read` or `assets:read` | Stream/download with HTTP `206` Range support |
| `GET` | `/api/v1/requests` | `status:read` or `requests:read` | Query request attribution ledger |
| `GET` | `/api/v1/activity/stream` | Master or `status:read` | Live SSE event stream |
| `POST` | `/v1/chat/completions` (`:17817`) | `chat:execute` | Scheduler-aware OpenAI chat completions |
| `POST` | `/v1/embeddings` (`:17817`) | `embeddings:execute` or `chat:execute` | OpenAI-compatible embeddings proxy |

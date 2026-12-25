# AI Studio Authentication, Scopes & Device Pairing

## 1. Token Types
1. **Master Token**: Stored in macOS Keychain / `config/api_token` (`0600`). Full `*` privileges. Never share with remote laptops or mobile apps.
2. **Scoped Client / Device Token (`ais_*`)**: Issued once via `POST /api/clients` or `POST /api/v1/pairing/claim`. Only its SHA-256 digest is stored in `api_clients.token_sha256`.

## 2. One-Time Device Pairing Flow
1. Owner generates a 10-minute one-time code in **API Server -> Device pairing** or via `POST /api/v1/pairing/create`.
2. Remote device calls `POST /api/v1/pairing/claim` with `X-Studio-Request: 1` and `{"pairing_code": "ais_pair_..."}`.
3. AI Studio atomically marks the code claimed, creates `api_clients` + `client_devices` rows, and returns the scoped Bearer token once. Re-claiming returns `401`.

## 3. Anti-Spoofing, Rotation, Revocation & Rate Limits
- **Anti-Spoofing**: For scoped tokens, `X-Studio-Client` headers are **strictly ignored**; identity (`client_id`, `client_name`, `device_id`, `app_name`) is bound to the verified SHA-256 token record.
- **Rotation**: `POST /api/v1/devices/{client_id}/rotate` immediately invalidates the previous token (`401`) and returns a new token once.
- **Revocation**: `POST /api/clients/{client_id}/revoke` immediately blocks all requests (`401`).
- **Rate Limiting**: Per-client sliding-window `rate_limit_rpm` returns HTTP `429` with `Retry-After` when exceeded.

# AI Studio Central Platform — Project Learning Intelligence (PLI) Report

## 1. What Was Built
- **Additive Schema v16** (`integrations/core/schema.py`, `scripts/studio_schema_canonical.sql`): Added `device_pairings`, `client_devices`, `media_assets`, and `request_logs` without disrupting existing v15 tables.
- **Modular Platform Package (`integrations/platform/`)**: Separated model control (`models_hub.py`), media storage (`media_service.py`), device auth/attribution (`device_auth.py`), and HTTP routing (`v1_routes.py`) so `scripts/studio_api.py` stays clean and testable.
- **Gateway & Adapter Upgrades**: Added `X-Request-Id`, `POST /v1/embeddings` proxy, and opt-in remote host handling to `scripts/gateway.py`; modernized `integrations/vantage/vantage_adapter.py` from stale port `17801` to v1 central API on `17802`.
- **Native SwiftUI Upgrades**: Fixed the ignored `$newClientScopes` bug in `APIServerView.swift`, added Device Pairing & Token Rotation UI, and upgraded `LibraryView.swift` with Search, Grid/List toggle, inline audio playback, and SHA-256 provenance.

## 2. Key Engineering Issues Found & Solved
1. **Short-Circuit Scope Bug in `v1_routes.py`**: Calling `h.scope_denied("status:read") and h.scope_denied("models:read")` would emit a `403` prematurely if the client only held `models:read`. Fixed by checking `not (h.has_scope(...) or h.has_scope(...))` before sending `403`.
2. **Client Header Spoofing**: Legacy `studio_api.py` trusted `X-Studio-Client` on master tokens, and scoped clients lacked a verified `client_id`. Fixed by binding `client_id` + `client_name` + `device_id` directly from `api_clients`/`client_devices` and ignoring `X-Studio-Client` on scoped tokens.
3. **Sandbox TCP `bind()` Restriction**: macOS sandbox blocked `socket.bind(("127.0.0.1", 0))` during automated tests. Built an exact raw HTTP/1.1 wire shim in `tests/test_central_platform.py` that exercises `studio_api.Handler` byte-for-byte (including `206 Partial Content` headers) while supporting live TCP mode outside the sandbox.

## 3. What Remains (Requires Owner Machine Outside Sandbox)
- Live GUI visual spot-check of `APIServerView` and `LibraryView` in `build/AI Studio 1.5.35.app`.
- Live cross-device LAN/Tailscale pairing test from a second laptop or iPhone.
- Owner approval to commit, push, and install `AI Studio 1.5.35.app` to `~/Applications/AI Studio.app`.

# AI Studio Central Platform Architecture

**Version**: `1.5.35` (Build 1, `com.abhijeet.aistudio.native`, `arm64`, Schema v16)  
**Candidate Binary SHA-256**: `cf440b89cc24fd5db5c8cc8851c08e1386ae83edd44a0a7ac4200471b023ae06`

## 1. Architectural Strategy
AI Studio evolves into a unified central AI platform **by extending its existing control plane** (`scripts/studio_api.py`, `scripts/gateway.py`, `registry/studio.db`, and native SwiftUI views) rather than spawning competing servers or duplicate databases.

```
[Native macOS UI]  [Vantage]  [Remote Laptop]  [Mobile App]
        \               |            |              /
         +--------------+------------+-------------+
                        |  Bearer Token + X-Studio-Request + X-Request-Id
                        v
        +-------------------------------------------+
        |  Studio API (:17802, StudioAPI/3)         |
        |  - Host/Origin Gate + Opt-In Remote Bind  |
        |  - Device Auth, Rotation, Rate Limiter    |
        |  - /api/v1/* Central Platform Dispatcher  |
        |  - Legacy /api/* Backward Compatibility   |
        +-------------------------------------------+
           |                  |                   |
           v                  v                   v
 [integrations/platform]  [Managed Gateway]   [SQLite v16]
  - models_hub.py         :17817              registry/studio.db
  - media_service.py      - /v1/chat/comp..   - device_pairings
  - device_auth.py        - /v1/embeddings    - client_devices
  - v1_routes.py          - Admission/Leases  - media_assets
                                              - request_logs
```

## 2. Core Platform Modules (`integrations/platform/`)
- **`models_hub.py` (`ModelControlCenter`)**: Merges primary `MODEL_REGISTRY.json`, local overlay `MODEL_REGISTRY.local.json`, and live LM Studio `:1234` probes into a unified catalog with distinct states (`busy`, `loaded`, `available`, `installed`, `listed`), active job/lease awareness, `can_unload_safely`, and modality-safe routing (`route_request()`).
- **`media_service.py` (`MediaAssetService`)**: Central asset registry and isolated binary store under `outputs/uploads/<client_id>/` with 100 MB upload cap, MIME + magic-byte validation, SHA-256 integrity hashing, non-destructive `outputs/` indexing, and strict `private`/`shared`/`studio` access control.
- **`device_auth.py` (`DeviceAuthAndAttribution`)**: One-time SHA-256-hashed pairing codes (`ais_pair_*`), device identity records, instant token rotation/revocation, per-client sliding-window RPM rate limiter, metadata-only `request_logs`, and thread-safe SSE `ActivityEventBus`.
- **`v1_routes.py` (`CentralPlatformV1`)**: Versioned `/api/v1/*` dispatcher supporting zero-copy HTTP `206 Partial Content` range streaming and live SSE `/api/v1/activity/stream`.

## 3. Database Schema v16 (`integrations/core/schema.py` & `scripts/studio_schema_canonical.sql`)
Additive, idempotent migration from v15 to v16 introducing four indexed tables:
1. `device_pairings` — one-time hashed pairing codes with TTL and single-claim enforcement.
2. `client_devices` — per-client device metadata (`device_id`, `platform`, `app_name`, `credential_id`, `expires_at`, `rate_limit_rpm`, `last_ip`, `rotated_at`).
3. `media_assets` — central asset catalog with owner attribution, SHA-256, modality, sharing scope, tags, collections, and favorites.
4. `request_logs` — metadata-only request ledger (zero prompt/secret storage) linked by `X-Request-Id`.

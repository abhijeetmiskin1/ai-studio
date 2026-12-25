# Phase L — 04 PK-CAP-404 Route Contract & Remediation

**Finding:** `PK-CAP-404` (P1 — six API v1 MCP tools failed against the running API process, plus permanent route/method/payload/scope mismatches in source code)  
**Status:** All permanent source defects remediated and verified in isolated HTTP E2E tests (`L-API-01..08`). Host daemon (`PID 1166`, started Dec 8) restart remains an owner action.

## 1. Root Cause Decomposition

Phase K observed 404 errors on `/api/v1/*` against the running Dec-8 daemon (`"unknown path"` instead of `"unknown v1 path"`). Deep inspection uncovered **five permanent code defects** hidden behind that process skew:

| # | Defect | Caller (`studio_mcp.py` / `candidate/studio_mcp.py`) | Handler (`integrations/platform/v1_routes.py`) | Fix Applied |
|---|---|---|---|---|
| 1 | Providers path mismatch | `list_providers` & `studio://providers` called `GET /api/v1/providers` | Registered only `GET /api/v1/models/providers` | Added `GET /api/v1/providers` alias in `v1_routes.py` AND aligned `studio_mcp.py` / `candidate/studio_mcp.py` |
| 2 | Model switch path/body mismatch | `switch_model` called `POST /api/v1/models/switch` with `target_model` | Expected `POST /api/v1/models/{mid}/switch` | Added `POST /api/v1/models/switch` accepting `target_model` or `model_id` alongside `/api/v1/models/{mid}/switch` |
| 3 | Asset verify HTTP verb mismatch | `verify_asset` called `POST /api/v1/assets/{aid}/verify` | Registered only `GET /api/v1/assets/{aid}/verify` | Supported both `GET` and `POST` on `/api/v1/assets/{aid}/verify` in `v1_routes.py` |
| 4 | Model route payload key mismatch | `route_model` sent `{"task": ...}` | Read only `body.get("task_type")` | Accepted both `task_type` and `task` alias in `v1_routes.py` |
| 5 | Devices read scope mismatch | `list_devices` scoped to `status:read` | `GET /api/v1/devices` required `devices:manage` or `master` (would 403 default candidate token) | Permitted `status:read` on read-only `GET /api/v1/devices` while keeping mutating `POST /api/v1/pairing/create` restricted to `devices:manage`/`master` |

## 2. Canonical API v1 Route Contract (Verified)

| Method & Path | Required Scope | Contract Behavior |
|---|---|---|
| `GET /api/v1/models` | `status:read` | Returns registered model inventory (`200`) |
| `GET /api/v1/models/{id}` | `status:read` | Returns model detail (`200`), `404` if unknown, `400` on path traversal (`..`) |
| `GET /api/v1/models/providers` & `GET /api/v1/providers` | `status:read` | Returns provider health/inventory (`200`) |
| `POST /api/v1/models/route` | `status:read` | Accepts `task_type` or `task`; returns routed model (`200`) |
| `POST /api/v1/models/switch` & `POST /api/v1/models/{id}/switch` | `models:manage` | Enforces `models:manage` (`403` for read-only tokens), validates body (`400`) |
| `GET /api/v1/assets` & `POST /api/v1/assets/upload` | `status:read` / `assets:write` | Lists / uploads assets with SHA-256 verification |
| `GET /api/v1/assets/{id}/verify` & `POST /api/v1/assets/{id}/verify` | `status:read` | Verifies asset integrity (`200`, `intact: true`) |
| `GET /api/v1/requests` | `status:read` | Returns recent platform requests (`200`) |
| `GET /api/v1/devices` | `status:read` | Returns paired devices (`200`); `POST /api/v1/pairing/create` still enforces `devices:manage` (`403` for read-only) |
| `POST /api/v1/tools/execute` | `compute:execute` or `master` | Central `ToolGateway` execution endpoint (`PK-SEC-001`) |
| Unauthenticated `/api/v1/*` | — | Fails closed (`401`) |
| Unknown `/api/v1/*` | Authenticated | Returns `404` with `"unknown v1 path"` discriminator |
| Legacy `/api/capabilities` | Unchanged | Backward compatibility preserved (`200`) |

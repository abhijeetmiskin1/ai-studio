# Phase L — 05 PK-CAP-404 Live-Isolated Verification

**Test Suite:** `tests/test_phase_l_release_blockers.py` (`L-API-01` through `L-API-08`)  
**Execution Evidence:** `raw/phase_l_tests_standalone.txt`  
**Result:** **8/8 PASS** (including all 8 `candidate/studio_mcp.py` v1 tools and `studio://providers` end-to-end against an isolated live-bound HTTP server).

## 1. Isolated Live HTTP Verification Matrix

| Test ID | Endpoint / Tool Flow Verified | Observed Result |
|---|---|---|
| `L-API-01` | `GET /api/v1/models`, `GET /api/v1/models/providers`, and `GET /api/v1/providers` alias | **PASS** (`200`, `models=24`, `providers=6`) |
| `L-API-02` | `GET /api/v1/models/{id}` for valid ID, unknown ID, and `..` traversal | **PASS** (`ok=200`, `missing=404`, `trav=400`) |
| `L-API-03` | `POST /api/v1/models/route` with both `task_type` and `task` alias | **PASS** (`200`, `coding=gemma-4-e4b-it-mlx-4bit`, `chat=gemma-4-e4b-it-mlx-4bit`) |
| `L-API-04` | `POST /api/v1/models/switch` scope check (`models:manage`) and body validation | **PASS** (`ro=403`, `bad=400`) |
| `L-API-05` | `POST /api/v1/assets/upload`, `GET /api/v1/assets`, `GET` & `POST /api/v1/assets/{id}/verify` | **PASS** (`200`, `intact=True`) |
| `L-API-06` | `GET /api/v1/requests` & `GET /api/v1/devices` with `status:read`; `POST /api/v1/pairing/create` denied for read-only | **PASS** (`req=200`, `dev=200`, `pair_ro=403`) |
| `L-API-07` | End-to-end `candidate/studio_mcp.py` invocation of all 8 v1 tools + `studio://providers` | **PASS** (`tools_ok=8/8`, zero `404`/`403`) |
| `L-API-08` | Unauthenticated `/api/v1/*`, unknown `/api/v1/*`, and legacy `/api/capabilities` | **PASS** (`unauth=401`, `unk=404`, `legacy=200`) |

## 2. Live Host Daemon Boundary

Per Phase L preservation rules, the host's long-running candidate API daemon (`PID 1166`, started Dec 8 on `:17802`) was **not** restarted or killed. That running process therefore still serves pre-v1 code (`"unknown path"`). Live verification against `:17802` requires the owner to restart the Studio API daemon (exact command in `11_OWNER_ACTIONS.md`).

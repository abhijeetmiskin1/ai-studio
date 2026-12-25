# Phase M — 10 API and Backend Acceptance

**Evidence:** `raw/01_baseline_and_runtime.txt`, `raw/10_live_host_acceptance.txt`, `raw/12_final_regression_18_suites.txt`

## 1. Live Host Services Observed

| Service | Port | Live PID | Observed Response | Status |
|---|---|---|---|---|
| **LM Studio** | `1234` | `67306` | `GET /v1/models` -> `200`; `POST /v1/chat/completions` -> `200` (`LIVE OK`) & SSE streaming (`21` chunks) | **UP & LIVE VERIFIED** |
| **Studio API** | `17802` | `91160` | `GET /api/capabilities` -> `401 unauthorized`; `GET /api/v1/does-not-exist` -> `401 unauthorized` | **UP (Auth Enforced)** |
| **Calculator Service** | `17809` | `91148` | Listening (`GET /health` -> `404 unknown path`; `calc_cases.py` 41/41 PASS) | **UP** |
| **Compute Fabric** | `17810` | `91233` | `GET /health` -> `401 unauthorized` | **UP (Auth Enforced)** |
| **Managed Gateway** | `17817` | — | Not listening | **STOPPED** (optional; start via UI/ServiceManager) |
| **ACE-Step Music** | `8001` | — | Not listening | **STOPPED** (optional media service) |

## 2. Isolated API v1 Contract Verification (`L-API-01..08` & `L-SEC-01..12`)

All 8 API v1 contract tests (`L-API-01..08`, including all 8 `candidate/studio_mcp.py` v1 tools and `studio://providers` E2E) and all 12 `/api/v1/tools/execute` security/concurrency tests (`L-SEC-01..12`) pass 100% against an isolated live-bound `ThreadingHTTPServer`.

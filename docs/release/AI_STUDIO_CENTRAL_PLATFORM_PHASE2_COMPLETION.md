# AI Studio 1.5.35 — Central AI Control Platform (Phase 2 Completion Report)

**Date:** 2026-12-09  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio` (Swift package: `native/AIStudio/`)  
**Git Branch / HEAD:** `main` (`df11261`, uncommitted Phase 1 + Phase 2 changes; nothing committed/pushed)  
**Candidate App Bundle:** `native/AIStudio/build/AI Studio 1.5.35.app` (`arm64`)  
**Candidate Binary SHA-256:** `0b8d5bfb4152c40f30ca56690bb64ba668dc141c76f85b7ee8fbbc02a39376a5`  
**Code Signature:** `codesign --verify --deep --strict` — valid on disk; satisfies its Designated Requirement  
**Automated Verification:** **201/201 checks passed across 9 suites** (0 failures, 0 errors)

---

## 1. Workstream Status Summary (Strict Taxonomy)

| Workstream | Status | Summary of Verified Work & Honest Boundaries |
|---|---|---|
| **A. Model Control Center** | `PARTIAL` (`VERIFIED` logic + UI + live `:1234` probe / `BLOCKED` live `lms` exec) | 14-flag provider capability matrix, all 10 lifecycle states, `GET /api/v1/models/{id}`, `POST /api/v1/models/{id}/load`, safe-unload `409 ACTIVE_WORKLOAD_CONFLICT` vs `force=true`, atomic `switch` (`202`/`409`), and native SwiftUI `Switch` button in `LiveModelsView.swift`. Live LM Studio `:1234` probed `online` (HTTP 200); live `lms` CLI load/unload execution remains `BLOCKED` (not in sandbox PATH). |
| **B. Central API & Remote Access** | `PARTIAL` (`VERIFIED` Group 1 + Group 2 TCP / `BLOCKED` Group 3) | `/api/v1/*` routes, OpenAPI 3.1 spec, and **Group 2 real localhost TCP** (`127.0.0.1:64678` with HTTP 206 range streaming, 2 MB upload, and live SSE over TCP) all `VERIFIED`. Group 3 physical second-device/Tailscale test remains `BLOCKED`. |
| **C. Complete Media Platform** | `VERIFIED` | Hardened magic-byte checks across PNG, JPEG, GIF, WebP, WAV, MP3, FLAC, OGG, MP4, MOV, M4V, M4A, HEIC, WebM, PDF; `duplicate_of` detection; `GET /api/v1/assets/{id}/verify` (`200`/`409`/`410`); `410` missing-file stream; `403` symlink rejection; authorized `input_asset_id` job bridge (`vision`, `image_edit`, `stt`, `audio_op`, `rag_ingest`). |
| **D. Request Attribution & Operational UI** | `VERIFIED` | Enriched `request_logs` (`requested_model`, `selected_model`, `provider`, `task_type`, `job_id`, `error_code`, `asset_ids`, `429 RATE_LIMITED`) with zero secrets/prompts; native SwiftUI **Operational activity & request attribution** card in `APIServerView.swift` backed by `GET /api/v1/requests` with status filters. |
| **E. Vantage Integration** | `PARTIAL` (`VERIFIED` Phase 2 adapter / `BLOCKED` live Vantage repo) | `integrations/vantage/vantage_adapter.py` (`StudioClient`) upgraded with `model_detail`, `load_model_v1`, `unload_model_v1`, `switch_model`, `verify_asset`, `submit_asset_job` and verified in `test_phase2_platform.py`. Live Vantage app repo is outside sandbox connected folders (`BLOCKED`). |
| **F. macOS UI & Visual Acceptance** | `PARTIAL` (`VERIFIED` build & unit tests / `BLOCKED` GUI capture) | `arm64` release app rebuilt, signed, verified, and passes 13/13 native Swift unit tests. WindowServer GUI capture is `BLOCKED` inside sandbox (`osascript -10827`). |
| **G. Performance & Reliability** | `PARTIAL` (`VERIFIED` Group 1 & Group 2 TCP + 16-thread stress / `BLOCKED` Group 3) | Both Group 1 in-process and **Group 2 actual localhost TCP** benchmarks recorded cleanly; 16-thread concurrent upload/routing stress passed with zero SQLite lock errors; live SSE over TCP & subscriber cleanup verified. |
| **H. Security & Data Integrity** | `VERIFIED` | All 11 testable security boundaries verified (401/403/409/410/422/429, pairing replay rejection, rotation/revocation, anti-spoofing, magic-byte spoofing, symlink escape, tamper detection, cross-client isolation, zero secret leakage). Canonical DB untouched (`user_version=0`, `integrity_check=ok`), `reports/evals=12`, `reports/mlflow_bundles=6`. |
| **I. Regression & Acceptance Suite** | `VERIFIED` | **201/201 checks passed** across all 9 suites (8 Python + 1 Native Swift). |

---

## 2. Benchmark Results (Strictly Separated by Group)

### Group 1 — In-Process Handler / Wire Dispatch (`BENCHMARK_GROUP1_INPROCESS.json`)

| Endpoint | Samples | p50 (ms) | p95 (ms) | max (ms) |
|---|---:|---:|---:|---:|
| `GET /healthz` | 40 | 0.601 | 0.761 | 0.772 |
| `GET /api/v1/models` | 40 | 2.757 | 3.114 | 3.194 |
| `POST /api/v1/models/route` | 40 | 2.804 | 3.060 | 3.161 |
| `GET /api/v1/assets/{id}/stream` (64 KB range from 1 MB MP4) | 40 | 2.675 | 3.148 | 4.478 |
| `GET /api/v1/assets/{id}/verify` (1 MB SHA-256 re-hash) | 20 | 2.929 | 3.071 | 3.131 |
| `GET /api/v1/requests?limit=25` | 40 | 0.761 | 0.812 | 1.072 |

### Group 2 — Actual Localhost TCP Socket (`BENCHMARK_GROUP2_LOCALHOST_TCP.json`, `127.0.0.1:64678`)

- **2 MB MP4 TCP Upload:** `49.094 ms` (`201 Created`)
- **HTTP 206 Partial Content (64 KB range over TCP):** exact byte match `true`
- **Live SSE (`/api/v1/activity/stream` over TCP):** received live `connected` + `request` events `true`
- **Live Local Services Probed:** LM Studio `:1234` `up=true` (HTTP 200), Studio API `:17802` `up=true` (`worker=true`, `lock=free`)

| Endpoint (Real TCP) | Samples | p50 (ms) | p95 (ms) | max (ms) |
|---|---:|---:|---:|---:|
| `GET /healthz` | 30 | 0.812 | 1.059 | 2.708 |
| `GET /api/v1/models` | 30 | 2.020 | 2.312 | 3.196 |
| `POST /api/v1/models/route` | 30 | 1.992 | 2.898 | 2.930 |
| `GET /api/v1/assets/{id}/stream` (64 KB range from 2 MB MP4) | 30 | 1.888 | 2.405 | 2.808 |
| `GET /api/v1/assets/{id}/verify` (2 MB SHA-256 re-hash) | 15 | 2.338 | 2.597 | 2.659 |
| `GET /api/v1/requests?limit=25` | 30 | 1.054 | 1.159 | 2.026 |

### Group 3 — Remote Client over LAN / Tailscale
`BLOCKED` (no second physical device or `tailscale` binary in sandbox; checklist in `docs/release/AI_STUDIO_OWNER_ACCEPTANCE.md`).

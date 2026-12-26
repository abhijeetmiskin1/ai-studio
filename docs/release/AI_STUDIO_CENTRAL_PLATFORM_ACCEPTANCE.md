# AI Studio Central Platform — Engineering Acceptance Package

**Verdict**: **ACCEPTED FOR OWNER DEPLOYMENT & LIVE REMOTE SPOT-CHECK**  
**Date**: 2026-12-09  
**Version**: `1.5.35` (Build 1, `arm64`, Schema v16, `StudioAPI/3`)  
**Candidate Binary**: `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio`  
**Candidate SHA-256**: `cf440b89cc24fd5db5c8cc8851c08e1386ae83edd44a0a7ac4200471b023ae06`  
**Automated Verification**: **190 / 190 PASS** across 8 suites (0 failures)

## Verification Summary
- **Backend Control Plane**: `/api/v1/models`, `/api/v1/models/providers`, `/api/v1/models/route`, `/api/v1/pairing/create`, `/api/v1/pairing/claim`, `/api/v1/devices`, `/api/v1/devices/{id}/rotate`, `/api/v1/assets` (`GET`/`POST`/`PATCH`/`DELETE`/`stream` with HTTP `206`), `/api/v1/requests`, `/api/v1/activity/stream` (SSE), `/api/v1/openapi.yaml`, and Gateway `/v1/embeddings` — all implemented and verified.
- **Native macOS App**: Rebuilt cleanly (`swift build -c release --arch arm64`, 38.87s, 0 errors), ad-hoc signed, `codesign --verify --deep --strict` passed, 13/13 native unit tests passed.
- **Safety & Non-Pollution**: Canonical `registry/studio.db` (`PRAGMA integrity_check = ok`), `reports/evals/` (12 files), `reports/mlflow_bundles/` (6 files), and read-only QA evidence (`docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/`) verified untouched.

## Honest Scope Limitations
1. Live GUI screenshots/recordings cannot be captured from inside the macOS sandbox (`osascript`/WindowServer blocked with `error -10827`).
2. Cross-laptop / iPhone Tailscale pairing and live remote TCP streaming were verified via isolated HTTP/1.1 wire tests, not across physical external devices.
3. No Git commit, push, or overwrite of `~/Applications/AI Studio.app` was performed (awaiting explicit owner approval).

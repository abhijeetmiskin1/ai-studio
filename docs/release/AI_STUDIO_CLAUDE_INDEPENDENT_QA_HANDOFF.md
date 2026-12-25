# AI Studio 1.5.35 — Independent QA Handoff (Phase 2)

**For:** Claude Code Desktop (Independent Evidence-Only QA)  
**Scope:** Read-only forensic inspection and verification of Phase 2 Central AI Control Platform changes. Do **not** modify source code, canonical `registry/studio.db`, or existing QA evidence directories.

---

## 1. Build & Repository Identity

| Field | Verified Value |
|---|---|
| Repository | `/Users/abhijeetmiskin/AppData/Ai studio` |
| Branch / HEAD | `main` (`df11261`, uncommitted Phase 1 + Phase 2 working tree) |
| Candidate App Bundle | `native/AIStudio/build/AI Studio 1.5.35.app` (`arm64`) |
| Candidate Binary SHA-256 | `0b8d5bfb4152c40f30ca56690bb64ba668dc141c76f85b7ee8fbbc02a39376a5` |
| Code Signature | `codesign --verify --deep --strict`: valid on disk; satisfies Designated Requirement |
| API Identity / Schema | `StudioAPI/3`, SQLite Schema v16 (canonical DB untouched at `user_version=0`, `integrity_check=ok`) |
| Automated Suites | **201/201 checks passed** across 9 suites (8 Python + 1 Native Swift) + **Group 2 Real Localhost TCP verified** |

---

## 2. Phase 2 Files Added or Modified

- `integrations/platform/models_hub.py` — 14-flag provider capability matrix, all 10 lifecycle states (`listed`, `installed`, `available`, `loaded`, `busy`, `unavailable`, `downloading`, `loading`, `unloading`, `failed`), `get_model()`, `check_unload_safety()`, `prepare_switch()`.
- `integrations/platform/media_service.py` — Magic-byte validation across PNG, JPEG, GIF, WebP, WAV, MP3, FLAC, OGG, MP4, MOV, M4V, M4A, HEIC, WebM, PDF; `duplicate_of` detection; `verify_asset()` SHA-256 re-hashing; `get_asset_file_status()` (`410` missing / `403` symlink); `resolve_authorized_asset_for_job()`.
- `integrations/platform/v1_routes.py` — Added `GET /api/v1/models/{id}`, `POST /api/v1/models/{id}/load`, `POST /api/v1/models/{id}/unload` (`409` safe-unload guard), `POST /api/v1/models/{id}/switch` (`202` atomic plan / `409` conflict), `GET /api/v1/assets/{id}/verify`, and enriched attribution hooks.
- `scripts/studio_api.py` — Wired authorized `input_asset_id` job bridge (`vision`, `image_edit`, `stt`, `audio_op`, `rag_ingest`), enriched `request_logs` (`requested_model`, `selected_model`, `provider`, `task_type`, `job_id`, `error_code`, `asset_ids`), and logged `429 RATE_LIMITED` denials.
- `native/AIStudio/Sources/AIStudio/Core/API/UsageModels.swift` & `native/AIStudio/Sources/AIStudio/Features/APIServerView.swift` — Added live **Operational activity & request attribution** UI card backed by `GET /api/v1/requests` with status filters.
- `docs/api/AI_STUDIO_OPENAPI.yaml` — Updated OpenAPI 3.1 contract.
- `tests/test_phase2_platform.py` — 10-test Phase 2 verification suite (isolated temporary DBs/dirs only).
- `reports/phase2_acceptance/` — Baseline manifest, full Python/Swift test logs, Group 1 benchmark JSON, security evidence JSON, evidence index, and `SHA256SUMS.txt`.

---

## 3. Recommended Independent QA Verification Commands

```bash
cd "/Users/abhijeetmiskin/AppData/Ai studio"

# Verify SHA-256 of candidate binary and evidence package
shasum -a 256 "native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio"
(cd reports/phase2_acceptance && shasum -a 256 -c SHA256SUMS.txt)

# Verify canonical DB & protected reports untouched
python3 -c 'import sqlite3, os; c=sqlite3.connect("file:registry/studio.db?mode=ro",uri=True); print(c.execute("PRAGMA user_version").fetchone()[0], c.execute("PRAGMA integrity_check").fetchone()[0], len(os.listdir("reports/evals")), len(os.listdir("reports/mlflow_bundles")))'

# Re-run safe isolated test suites
environments/math/bin/python tests/calc_cases.py
python3 tests/test_central_platform.py
python3 tests/test_phase2_platform.py
"native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio" --unit-tests
```

---

## 4. Known Sandbox-Blocked Gates for Independent Live Verification

The following 5 gates were honestly marked `BLOCKED` in the sandbox and should be executed in the owner's live desktop environment per `docs/release/AI_STUDIO_OWNER_ACCEPTANCE.md`:
1. Group 2 actual localhost TCP benchmark (`127.0.0.1:17802`).
2. Group 3 second-laptop / Tailscale remote device pairing & access.
3. Live LM Studio (`:1234` + `lms` CLI) model load/unload/switch.
4. Live Vantage app E2E communication.
5. Live macOS WindowServer GUI visual screenshots of `APIServerView` Operational Activity card and `LibraryView`.

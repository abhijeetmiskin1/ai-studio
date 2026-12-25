# AI Studio — Forensic Baseline Manifest

Captured: 2026-12-08 22:53 +0530 (Asia/Kolkata) by Lead QA (read-only)

## Repository
- Path: /Users/abhijeetmiskin/AppData/Ai studio
- Branch: main
- HEAD: 738b4c2022148ca92fd1e40c22c08185bf328cf9
- Latest commit: "Add native Evaluation Run Inspector with per-sample pass/fail, OTel trace IDs, and report JSON reveal" (2026-12-08 20:06:17 +0530, Abhijeet Miskin)
- Previously reported baseline 71b6845 is superseded by current HEAD above.

## Working tree (pre-existing, preserved untouched)
Modified (tracked):
- candidate/reports/MODEL_REGISTRY.local.json
- native/AIStudio/Sources/AIStudio/Features/APIServerView.swift
- native/AIStudio/Sources/AIStudio/Features/ManagementViews.swift
- tests/acceptance_v3.sh
- tests/acceptance_v4.sh

Untracked:
- candidate/kaggle/jobs/aistudio-gpusmoke-0f96ecbc/
- candidate/kaggle/jobs/aistudio-unslothsmoke-0eb8239f/
- candidate/kaggle/jobs/aistudio-unslothsmoke-808789cf/
- native/AIStudio/build/AppIcon-1024.png, AppIcon.iconset/
- reports/evals/ (8 eval JSONs), reports/mlflow_bundles/ (4 bundles)

Note: candidate/reports/MODEL_REGISTRY.local.json listed as 1B by one tool — verify byte size during DB phase (possible sparse/common-dir artifact).

## Applications
- Installed: /Users/abhijeetmiskin/Applications/AI Studio.app — com.abhijeet.aistudio.native, v1.5.35 (build 1), adhoc-signed, arm64, binary SHA-256 8c00db62…fde2d4b (19,431,136 bytes, mtime 2026-12-08 20:06:39 +0530)
- Candidate: native/AIStudio/build/AI Studio 1.5.35.app — v1.5.35 (build 1), adhoc-signed, arm64, SHA-256 8c00db62…fde2d4b (identical bytes), mtime 2026-12-08 20:01:52 +0530
- Conclusion: installed == candidate byte-for-byte. Testing the running installed app tests the candidate build.
- NOT in /Applications (no /Applications/AI Studio.app).
- Running: PID 690 since 2026-12-08 22:08:40 +0530 (~20% CPU, 0.3% MEM at probe).
- Backend children running: candidate/scripts/compute_fabric.py (PID 1239), job-worker x2 (1218, 1189), studio_api.py via CLT Python 3.9 (1166), calc_service.py via Homebrew Python 3.15 (1102).

## Environment
- macOS 26.3 (25D2125), arm64, Apple M5 Pro, 18 CPUs, disk 1.8Ti / 1.3Ti avail
- Swift 6.3.3 (clang-2100.1.1.101), target arm64-apple-macosx26.0
- python3: Homebrew 3.15.2 (/opt/homebrew/bin/python3); CLT Python 3.9.6 also present (used by studio_api.py)
- xcodebuild: unavailable (CommandLineTools only) — SwiftPM CLI builds only
- No .venv/venv at repo root
- System python3 optional deps ABSENT: mlflow, inspect_ai, datasets, promptfoo, unsloth, langfuse, opentelemetry, pyarrow, pandas (all False)
- ffmpeg present (/opt/homebrew/bin/ffmpeg); screencapture present; probe screenshot succeeded (Screen Recording likely granted)

## Data locations
- registry/studio.db (+ wal/shm), registry/compute.db
- reports/MODEL_REGISTRY.json, candidate/reports/MODEL_REGISTRY.local.json, MODEL_INVENTORY.json
- candidate/scripts/studio_api.py, compute_fabric.py, studio_db.py, schemas v3/v11/v12

## QA constraints applied
READ-ONLY: no source edits, no installs, no DB writes (mode=ro), no Kaggle submissions, no telemetry enablement. Evidence dir: see EVIDENCE_INDEX.json.

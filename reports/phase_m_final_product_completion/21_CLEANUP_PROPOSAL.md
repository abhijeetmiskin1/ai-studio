# Phase M — 21 Cleanup Proposal (PROPOSAL ONLY — NOT EXECUTED)

**Status:** **READ-ONLY PROPOSAL — ZERO FILES DELETED DURING PHASE M**  
**Total Repository Footprint Observed (`raw/03_db_perf_and_disk_inventory.txt`):** `93G` (dominated by local model weights, Python virtual environments, and historical QA evidence/media).

## 1. Strictly Protected Assets (DO NOT DELETE)

| Path | Observed Size | Reason to Keep |
|---|---:|---|
| `registry/studio.db` | `6.2M` (dir) | Canonical SQLite ledger (`user_version=16`, 40 tables, 336 jobs, 834 request logs) |
| `candidate/registry/studio.db` | `36K` (dir) | Protected candidate runtime DB |
| `native/AIStudio/build/AI Studio 1.7.0.app` & `AI Studio 1.7.0-phaseD-acceptance.app` | `41M` (dir) | Frozen historical/baseline macOS `.app` bundles until release ownership is resolved |
| `reports/phase_d_acceptance`, `phase_g*`, `phase_k*`, `phase_l*`, `phase_m*` | `~270M` | Immutable audit trail & SHA-256 evidence |
| `reports/screenshots`, `reports/native11`, `reports/native12` | `~26M` | Historical QA visual evidence |
| `candidate/environments/nextgen` | Inside `1.1G` | Must not be deleted merely because grep found no script reference |

## 2. Candidate Review Items for Future Owner-Authorized Cleanup

| Path | Observed Size | Recoverability | Owner Confirmation Required |
|---|---:|---|---|
| `native/AIStudio/.build` | SwiftPM cache | Fully regenerable via `swift build` | Confirm no active Xcode/SwiftPM build is running |
| `**/__pycache__` & `*.pyc` | Small (~MBs) | Fully regenerable by Python | Confirm no active daemon reload dependency |
| `docs/` large media archives (`docs/qa/AI_STUDIO_QA_EVIDENCE_*`, `docs/media/`) | `1.0G` | Archive to external backup before pruning | Explicit owner approval per subfolder |
| `environments/` (`1.5G`) & `candidate/environments/` (`1.1G`) | `2.6G` | Re-creatable via `uv`/`pip` if lockfiles exist | Audit active venv references (`environments/math/bin/python` IS actively used by `calc_cases.py`!) |
| Local model directories (bulk of `93G` footprint) | `~89G` | Re-downloadable from Hugging Face / LM Studio | Never delete staging models without explicit owner check against LM Studio & registry |
| `scripts/job-worker.bak-20261209-holo2` | `<50K` | Historical backup file | Owner confirmation before removing |

# AI Studio Part 5 — Implemented Features & Engineering Changes

**Release Candidate:** `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app`  
**Binary SHA-256:** `5f49b17deed040e4bb800467f6a3704a57d94f3512f0070f7bf4bf55f82bb678`  
**Frozen Baseline Preserved:** `native/AIStudio/build/AI Studio 1.7.0.app` (untouched)

## 1. Zero-Cloud Hybrid RAG (`scripts/rag.py`)

- **WAL & Durability:** Enabled `PRAGMA journal_mode=WAL` and `PRAGMA synchronous=NORMAL` on every connection in `conn()`.
- **Unified Retrieval Pipeline (`retrieve()`):** Eliminated duplicated retrieval code between `cmd_query` and `cmd_answer`. Combines SQLite FTS5 `bm25(chunks_fts)` rankings with dense cosine similarity via **Reciprocal Rank Fusion (`RRF_K = 60`)**.
- **Automatic Offline Resilience:** When LM Studio (`127.0.0.1:1234`) is unreachable, `cmd_ingest` indexes chunks into FTS5 (`index_mode: "fts5_bm25_only"`) and `retrieve()` transparently falls back to `effective_mode: "bm25_fallback"` instead of failing.
- **Quantitative Evaluation Harness (`rag.py eval`):** Evaluates known-answer JSON datasets (`[{"query": ..., "expected_substring": ...}]`) and reports `Recall@k`, `MRR`, `p50_ms`, and per-query rank/mode telemetry.

## 2. Inventory- & Resident-Aware Explainable Router (`scripts/router.py`, `scripts/studio_api.py`, `Models.swift`)

- **Backwards-Compatible Upgrade:** Extended `route()` with optional `installed_models`, `resident_models`, and `prefer_resident=True`.
- **Cold-Load Avoidance:** In `eco` and `balanced` modes, non-specialized everyday prompts reuse an already-resident installed model (`resident_hit: true`), avoiding multi-second model loads.
- **Strict Precedence & Safety:** Manual `override` strictly supersedes resident reuse; admission headroom enforcement downgrades oversized models (e.g., `qwen3.8-27b-mlx` 21.5 GB → `qwen3.8-9b-distill` 6.98 GB when `admission_mb=8478`).
- **Transparency & Privacy Attribution:** Every routing decision includes `explanation`, `privacy_boundary: "local_only"`, `resident_hit`, and `candidates_considered`.
- **Live API Wiring:** `GET /api/route` in `scripts/studio_api.py` passes live `installed_ids` and `resident_ids` from `lms_models()` plus optional `override` query parameter.

## 3. Unified Privacy-Redacted Self-Diagnostics (`scripts/studio_diagnostics.py`, `scripts/studio_api.py`, `APIClient.swift`, `Models.swift`, `ContentView.swift`)

- **Telemetry Engine (`scripts/studio_diagnostics.py`):** Collects Apple Silicon hardware/OS/disk headroom, SQLite `PRAGMA quick_check` / `journal_mode` / `synchronous` / table counts / job states / active leases, loopback service probes (aligned to candidate ports `17802/17817/17809/17810/1234/8001/10100`), MCP server governance (`approved`/`unapproved`), redacted recent job failures, and actionable recommendations.
- **Secret Redaction & Secure Export:** Regex scrubber strips `Bearer ...`, `sk-...`, `ghp_...`, `api_token=...`, `password=...`, and `secret=...` before serialization. `export_diagnostics()` writes JSON under `reports/diagnostics/` with `0o600` POSIX permissions.
- **Authenticated API Endpoint:** Added `GET /api/diagnostics` (`status:read` scope, supports `?probe=0|1` and `?export=1`) in `scripts/studio_api.py`.
- **Native SwiftUI Integration:** Added `DiagnosticsBundle`/`DiagnosticsEnvelope` in `Models.swift`, `APIClient.diagnostics(export:probe:)` in `APIClient.swift`, and a **Self-Diagnostics (Privacy-Redacted)** section with **Run Check** and **Export JSON** controls inside `ProcessesPopover` in `ContentView.swift`.

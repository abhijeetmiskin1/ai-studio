# AI Studio Part 5 — Architecture & Gap Analysis

**Audit Date:** 2026-12-15  
**Repository Root:** `/Users/abhijeetmiskin/AppData/Ai studio`

## 1. Verified Current Architecture

- **Native macOS Client (`native/AIStudio`):** SwiftUI app (`arm64`) with **33 workspaces** across 3 sidebar groups (`Control Center`, `AI Workspace`, `Management`) + dedicated `Help` footer (`⌘?`). Communicates strictly over loopback (`127.0.0.1`) with scoped Bearer tokens (`0o600`).
- **Control Plane & APIs (`scripts/`):**
  - `studio_api.py` (`127.0.0.1:17802`): Scoped management API, SQLite state (`studio.db`, WAL + `synchronous=NORMAL`), routing, and now unified self-diagnostics.
  - `gateway.py` (`127.0.0.1:17817`): OpenAI-compatible managed streaming gateway.
  - `job-worker`: Dual-lane (`control` + `main`) background job executor with atomic `BEGIN IMMEDIATE` claiming (`BUG-013`) and adaptive idle backoff (`0.2s -> 1.5s`, `-85.3%` idle wakeups).
  - `calc` (`127.0.0.1:17809`): Exact symbolic/matrix/unit calculator (`41/41` tests passing under `environments/math/bin/python3`).
  - `compute` (`127.0.0.1:17810`): Hybrid compute fabric (Kaggle/Colab).
  - `rag.py`: Zero-cloud local RAG backed by SQLite + FTS5.
  - **Repository Topology Verified:** `candidate/scripts` is a symlink to `scripts`, ensuring zero drift between canonical and candidate backend scripts.

## 2. High-Value Gaps Identified on Reinspection

| Gap ID | Subsystem | Concrete Defect / Bottleneck Found | Impact |
|---|---|---|---|
| **GAP-P5-01** | `scripts/rag.py` | Duplicated retrieval loops between `cmd_query` and `cmd_answer`; naive `+0.15` boolean keyword bonus instead of BM25 + RRF; hard crash when LM Studio embeddings (`:1234`) were offline; no retrieval evaluation harness (`Recall@k`/`MRR`). | Poor lexical+semantic ranking, total RAG outage when LM Studio is stopped, and zero quantitative retrieval quality visibility. |
| **GAP-P5-02** | `scripts/router.py` & `scripts/studio_api.py` | Pure static keyword router ignored live installed/resident model inventory from `lms_models()`, ignored cold-load avoidance in `eco`/`balanced` modes, and returned no human-readable `explanation`, `privacy_boundary`, or `candidates_considered` breakdown. | Unnecessary multi-second model swaps, opaque model selection, and unverified recommendations when a model isn't installed locally. |
| **GAP-P5-03** | Observability & Native SwiftUI | Zero unified self-diagnostics engine (`scripts/*diagnostic*.py` absent) and no one-click privacy-redacted health check / `0o600` JSON export in the native macOS UI. | Users and maintainers had to manually inspect SQLite PRAGMAs, disk headroom, MCP approvals, and raw logs (risking accidental secret exposure). |

## 3. Non-Goals (Avoided Feature Bloat)

- Did **not** add external vector databases (Qdrant/Chroma/Milvus) — SQLite FTS5 + dense cosine RRF preserves single-file local-first simplicity.
- Did **not** rebuild working workspaces or alter frozen `AI Studio 1.7.0.app` or user databases.
- Did **not** introduce cloud telemetry or external network calls — all Part 5 additions remain strictly `local_only` and loopback-isolated.

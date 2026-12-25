# AI Studio Part 5 — Security & Performance Review

**Audit Date:** 2026-12-15  
**Target Binary:** `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app`

## 1. Security & Privacy Verification

| Boundary | Enforcement Mechanism | Verified Result |
|---|---|---|
| **Loopback-Only Isolation** | All Part 5 HTTP probes (`studio_diagnostics.py`), API routes (`/api/diagnostics`, `/api/route`), and Swift `APIClient` calls bind strictly to `127.0.0.1`. Router stamps `privacy_boundary: "local_only"`. | **PASS** — zero external cloud calls. |
| **API Auth Scope** | `GET /api/diagnostics` enforces `status:read` Bearer token scope in `studio_api.py`. | **PASS** — unauthenticated access rejected. |
| **Secret Redaction in Diagnostics** | `redact_text()` scrubs `Bearer ...`, `sk-...`, `ghp_...`, `api_token=...`, `password=...`, and `secret=...` from job error snippets before JSON output or file export. | **PASS** — verified by `test_secret_redaction_and_export_0600`. |
| **Export File Permissions** | `export_diagnostics()` creates `reports/diagnostics/` with `0o700` and writes JSON via `os.open(..., 0o600)`. | **PASS** — verified `stat.S_IMODE == 0o600`. |
| **RAG Path Traversal & Secret-File Guard** | `rag.py` `safe_path()` enforces `$HOME` containment, `O_NOFOLLOW`, blocks `.ssh`/`.aws`/Keychains/studio-sensitive subdirs (`config`, `registry`, `logs`, `scripts`, etc.) and `.env`/`api_token`. | **PASS** — enforced during `TestPart5RAG`. |
| **MCP Governance & Protocol 2026-07-28** | Preserved `BUG-012` `_meta` envelope (`SWIFT-20`) and fail-closed `ToolGateway` (`SWIFT-13a..13d`); live DB reports `12/12` approved MCP servers (`0` unapproved). | **PASS** — verified live and in unit tests. |
| **Code Signature & Baseline Preservation** | `AI Studio 1.7.0-part5-rc.app` ad-hoc signed (`codesign --verify --deep --strict`: `valid on disk`, `satisfies its Designated Requirement`). Frozen `AI Studio 1.7.0.app` untouched. | **PASS**. |

## 2. Performance & Resource Measurements

- **Live Machine Snapshot (`2026-12-15T17:08:49Z`):**
  - `Mac17,9`, Apple M5 Pro, 18 cores, 24.0 GB unified memory, macOS 26.3, `1381.5 GB` free / `1995.2 GB` total.
  - `candidate/registry/studio.db`: `5.75 MB`, `integrity: ok`, `journal_mode: wal`, `synchronous: 1 (NORMAL)`, `168` jobs (`155 COMPLETED`, `11 FAILED`, `2 CANCELLED`), `3286` request logs, `0` active leases.
- **Part 3 + Part 5 Cumulative Efficiency:**
  - SQLite `req_logs_by_endpoint` p50: `0.3068 ms -> 0.0931 ms` (`3.30x` speedup; `73.9x` vs pre-prune `7.615 ms`).
  - `job-worker` adaptive idle polling (`0.2s -> 1.5s`): `-85.3%` steady-state idle wakeups (`~545/min -> ~80/min` across 2 lanes).
  - `rag.py` WAL + `synchronous=NORMAL` eliminates write-lock contention during ingestion/evaluation.
  - `router.py` resident-model reuse in `eco`/`balanced` modes avoids cold-load latency (~3–12s per swap on 7B–27B weights) for everyday prompts.
  - Full Python Part 5 + Phase 2 `unittest` suite (`16` tests) runs in **0.783s**; `QA-F1-001` 128 KB stderr pipe drain (`SWIFT-12f`) completes in **27 ms**.

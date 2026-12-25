# Phase G.2 — Addendum (continuation check, 2026-12-11)

Owner said "continue" after the PARTIAL verdict. QA re-checked every blocker before
attempting anything further. Nothing was launched, started, or modified.

## Re-check results (this continuation)

| Blocker from §00 | Re-check | Result |
|---|---|---|
| LM Studio down | `lsof :1234` → none; curl refused; no process; app present at `/Applications/LM Studio.app`, `lms` CLI present | **Still down** — starting it is owner action (§2: no environment repair, no manufactured PASS) |
| Candidate not running | No AIStudio process (both apps exited after the audit window; owner action, QA sent no signals) | Launching it = state change outside read-only scope; also pointless without a model runtime |
| Canonical DB integrity | `9734a341…` byte-identical; candidate DB logical identity identical (uv0/ok/19) | Intact |
| Candidate binary | `915087ea…` exact | Intact |
| Git HEAD | `df112617…`, 106 status entries (evidence package growth only) | Unchanged |

## Alternative runtime paths exhausted

- Chat backend is hard-wired to LM Studio `:1234` (`scripts/studio_api.py:112,160`) — no MLX/llama sidecar route exists in the API.
- Managed gateway `:17817`: no listener. Compute `:17810`: listener present but compute-only (no chat capability).
- `candidate/environments/` holds acestep/colab/kaggle/math/mcp/nextgen/prism/rag/shuttrr/training — no chat inference runtime.

## Scratch-DB launch feasibility (documented for the owner-gated retry)

Mechanically feasible, **not executed** (launching = state change; and inference stays
blocked without LM Studio regardless):

1. Foundation `Process` inherits parent env (no explicit `environment` set in
   `NextGenClient.swift`/`PluginModels.swift` — grep clean).
2. Python backend honors overrides: `resolve_db_path()` (`integrations/core/schema.py:17-29`)
   reads `STUDIO_REGISTRY_DB` → `AI_STUDIO_DB` → canonical; `nextgen_cli.py:39-42` propagates both.
3. Therefore: `STUDIO_REGISTRY_DB=/tmp/scratch.db AI_STUDIO_DB=/tmp/scratch.db open <candidate>`
   would run the full UI against a disposable DB.

**Retry recipe for PASS-grade acceptance (owner-authorized session):**
start LM Studio + load a small model → launch candidate with both env vars pointing at a
scratch DB → execute §19 items 3–10 (prompt submit, tool-assisted request, approval
dialog, audit inspection) → capture screenshots → verify scratch DB rows → discard scratch DB.
Protected DBs/bundle remain untouched by construction.

## Disposition

Verdict stands: **PARTIAL — CORE FUNCTIONALITY VERIFIED, ACCEPTANCE INCOMPLETE**.
No new evidence could be produced under the read-only contract; the remaining legs are
owner-gated exactly as §00 listed. QA stopped here deliberately (§30: do not loop).

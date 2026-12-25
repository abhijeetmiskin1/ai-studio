# Phase K — 00 Executive Verdict

**Assignment:** AI Studio 1.7.0 — Phase K Independent Complete-Product Acceptance, Security, MCP/Plugin, Computer-Use & Evidence Audit (read-only; inspect and report only).
**Candidate:** `AI Studio 1.7.0.app` build 2, PID 14997 (rebuilt 11:37, 2026-12-11; exe SHA-256 `710f2322…e68a4`), scratch-DB posture. HEAD `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (main).
**Evidence:** this package (`reports/phase_k_independent_complete_product_review/`): files 00–19, 41 fresh screenshots (all content-verified by sequential Read), 16 raw probe files, machine-readable inventory/matrix, `SHA256SUMS.txt`. **0 recordings** (none claimed).

## VERDICT: PARTIAL — CORE FUNCTIONALITY EXISTS, ACCEPTANCE INCOMPLETE

Per §19, a release PASS (including conditional) is forbidden when (a) a known P1 security issue remains unresolved — PK-SEC-001 (Swift UI path bypasses the Python ToolGateway's durable audit/approval tokens/rate limits) is a confirmed P1; and (b) essential workflows were not adequately tested — live inference E2E could not be demonstrated (LM Studio server OFF, and §2 forbids starting it or sending chat). Acceptance is therefore incomplete even though the security/architecture core is genuinely implemented and suite-proven. **Do not promote until PK-SEC-001 and PK-CAP-404 are fixed and the inference workflow is owner-verified live.**

## What genuinely works (Phase K evidence level)

- **Automated/security core — VERIFIED AUTOMATED ONLY (fresh runs):** G.3 security suite 11/11; approval-token lifecycle (server+tool+args-hash bound, single-consume, replay denial), atomic rate limiting, dual durable audit on the Python gateway path. Full regression runner fresh: **416 passed / 1 failed**, `DB_PRESERVED: True` (single failure = P4-10 test-environment assumption, root-caused; not a product defect). Swift unit tests on the running 1.7.0 binary: **42/42**.
- **Live API reads — VERIFIED LIVE (fresh):** `:17802` legacy routes (`/healthz`, `/api/jobs`, `/api/jobs/{id}` detail 200 with events, `/api/usage/summary`, `/api/usage/coverage`) against the candidate ledger; Usage screen's 43 requests proven = candidate `usage_events` Dec 5–11 window (25C/10F/8X).
- **GUI surfaces — PRESENT, fresh-captured (PID 14997):** all 31 sidebar destinations + Settings captured and content-verified; status indicators corroborated against `lsof`/`lms status` (LM OFF grey dot honest). No mutating control was operated (§2), so execution legs remain unverified this audit.
- **Prior-audit live claims reviewed and largely corroborated** (native tools, Parallel search/fetch, Playwright, cricket fixture, approval lifecycle) — see file 02 for claim-by-claim adjudication; native-20 was reviewed, not re-executed (§3).

## What is broken

- **PK-CAP-404 (P1):** six local-studio v1 tools 404 — running API (Dec 8) predates the v1 router **plus** a permanent wrong-path bug (`/api/v1/providers` vs handler `/api/v1/models/providers`).
- **PK-SEC-001 (P1):** Swift Chat tool path (`MCPToolBridge.call`) executes directly against stdio MCP servers with in-memory-only audit; bypasses ToolGateway approval tokens, atomic rate limits, durable audit, correlation IDs.
- **PK-MCP-001 (P2):** DuckDuckGo MCP handshake fails (`-32022`, serves only 2026-07-28; hub fallback 2025-11-25 refused) + catalogue protocol drift.

## Blocked by environment (not product defects)

LM Studio server OFF → inference/vision/embeddings/TTS/STT/music execution NOT VERIFIED; Brave key absent; Shuttrr daemon down; Colab unpaired. Recordings: 0 (driver captures stills only; none fabricated).

## Counts

P0: 0 · P1: 2 · P2: 1 · P3: 7 · P4: 5 (file 15). Suites fresh: G.3 11/11 rc0; runner 416/1 rc1 (P4-10); Swift 42/42 rc0.

## File map

01 baseline · 02 previous-audit review · 03 architecture · 04 feature inventory · 05 MCP servers · 06 MCP tool-by-tool · 07 plugins · 08 security · 09 Swift boundary · 10 API/jobs/models · 11 GUI acceptance · 12 workflow matrix · 13 reliability · 14 test integrity · 15 defect register · 16 acceptance matrix · 17 limitations/owner actions · 18 release decision · 19 reproductions · raw/ · screenshots/ · SHA256SUMS.txt

# Phase K — 19 Independent Reproductions (§3/§17 Phase N)

Each reproduction: exact action, raw output location, result. All read-only or isolated-temp-DB; no production state touched.

| # | Claim tested | Action (fresh, Phase K) | Raw evidence | Result |
|---|---|---|---|---|
| R1 | CAP-404: v1 absent on running API | Authenticated GETs `:17802` (token len 43, value unprinted): legacy vs `/api/v1/models|providers|models/providers|devices|requests|models/{bad}` | `raw/proofs_pk_final.txt` | legacy **200**; every v1 **404** `{"ok":false,"error":"unknown path"}` — REPRODUCED |
| R2 | Permanent providers-path bug | Source grep both trees + handler | `raw/proofs_pk_final.txt` (§ candidate providers calls) | calls `/api/v1/providers` (`studio_mcp.py:395,457`) vs handler `/api/v1/models/providers` (`v1_routes.py:100`) — REPRODUCED (restart-independent) |
| R3 | Process-age fingerprint | Compare live 404 body vs current source strings | `raw/proofs_pk_final.txt`; `studio_api.py:571,1035` | live `"unknown path"` ≠ source `"unknown v1 path"` → running code predates source — REPRODUCED |
| R4 | Jobs ledger identity | Auth GET `/api/jobs` + `/api/jobs/{id}`; mode=ro ID/timestamp match candidate vs canonical | `raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt` | 50 rows (LIMIT), top `59e591590c8b` 07:58:38Z = candidate; detail **200** job+2 events — REPRODUCED |
| R5 | Usage ledger identity | Auth GET summary/coverage; mode=ro window counts both DBs | `raw/proofs_pk_final.txt` | summary 43/25/10/8 + tokens/p50/p95/top-model **= screen pk_16**; candidate window 43, canonical 10 — REPRODUCED (candidate ledger) |
| R6 | Observability read path | Source: NextGenClient Process (no env override) → resolve_db_path; mode=ro otel counts 3 DBs | `raw/proofs_pk_final.txt` | path = scratch (inherited env); counts 0/0 scratch+canonical, candidate absent — REPRODUCED; label defect PK-UI-006 |
| R7 | PK-SEC-001 Swift bypass | Source re-read `call()` gates/audit/timeouts; grep correlation IDs; scratch audit counts | file 09; `raw/proofs_pk_final.txt` | enabled+approved only, in-memory audit, no token/rate/durable/correlation — CONFIRMED |
| R8 | DDG handshake | Isolated hub sync on temp DB (same seed: colab/local/shuttrr) | `raw/ddg_probe.txt` | DDG **FAIL `-32022`** (2026-only server refuses 2025-11-25 fallback); others healthy incl. local-studio **2026-07-28** — REPRODUCED |
| R9 | Colab sync healthy (P4-10 probe) | Isolated sync `mcp-colab` | file 14 (449 ms JSON quoted); `raw/ddg_probe.txt` (837 ms) | healthy 2025-11-25 tools=1 — REPRODUCED (test-assumption inversion proven) |
| R10 | G.3 suite | Direct run, isolated temp DBs | `raw/suite_g3_fresh.txt` | **11/11 PASS rc0** — REPRODUCED |
| R11 | Swift units (running binary) | `AI Studio 1.7.0 --unit-tests` | `raw/swift170_fresh.txt` | **42/42 PASS rc0** — REPRODUCED |
| R12 | Full runner | `run_phase_e_regression.py --csv …` w/ SHA guards | `raw/regression_runner_pk.txt/.csv` | **416/1, DB_PRESERVED True, RC=1** (P4-10 only) — REPRODUCED |
| R13 | Canonical integrity | Streaming SHA-256 before/after all probes | `raw/proofs_pk_final.txt` | `9734a341…` unchanged, 1,409,024 B — REPRODUCED |
| R14 | Prior-package checksums | `shasum -a 256 -c` on Layer-6 manifest | `raw/prior_sha_verify.txt` | **76/76 OK** (77 files incl. manifest) — REPRODUCED |
| R15 | GUI surfaces ×31 + Settings | PID-targeted captures + sequential Read verification | `screenshots/pk_00…pk_41` (41) | all destinations captured; 5 intent≠content recorded honestly — REPRODUCED |
| R16 | LM off / no loaded model | `lms status`; `lsof :1234`; `lms ls` | `raw/proofs_pk_final.txt` + session output | OFF / empty / no loaded marker — REPRODUCED |
| R17 | Registry states | mode=ro enumeration 3 DBs (presence-only creds) | `raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt` | canonical mcp14/plugins11; scratch mcp12/plugins12; orphans/dup confirmed — REPRODUCED |

Not reproduced (honestly scoped, §3): prior native-20/Parallel/Playwright/cricket live executions (accepted as documented raw evidence, file 02); approval-token forgery edges (suite-only); GUI mutating operations (forbidden §2); recordings (tooling stills-only).

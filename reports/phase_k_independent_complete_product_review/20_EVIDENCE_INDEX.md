# Phase K — Evidence Index (claim → source)

| Claim | Source(s) |
|---|---|
| Verdict PARTIAL (§19 gates) | 00, 18; blockers PK-SEC-001 (09), PK-CAP-404 (10/19 R1–R3), LM OFF (10/19 R16) |
| Candidate identity PID 14997 / exe `710f2322…` | 01; `raw/phaseA_baseline.txt`, `raw/phaseA_api_identity.txt` |
| Canonical DB unchanged `9734a341…` | 01, 14; `raw/proofs_pk_final.txt` (fresh re-hash), runner `DB_PRESERVED` |
| Prior package 76/76 checksums; 35 gui_pass PNGs; 0 recordings | 02; `raw/prior_sha_verify.txt`, `raw/prior_package_files.txt` |
| 78 = 58 MCP + 20 native; 13-vs-10 scope; "38" zero-hit | 02; prior `phaseC_discovery_run.txt` (reviewed), fresh grep record in 02 |
| G.3 9→11 growth; 415→417 reconciliation | 02, 14; `tests/test_phase_g3_security_remediation.py` (11 checks), G.3 package 00/09 (reviewed) |
| Runner 416/1 fresh, RC=1, per-suite table | 14; `raw/regression_runner_pk.txt`, `raw/regression_runner_pk.csv` |
| P4-10 root cause (inversion) | 14, 15 (PK-TST-001), 19 R9; `tests/test_mcp_phase4.py:189-197` |
| G.3 11/11 rc0; Swift 42/42 rc0 | 08, 14; `raw/suite_g3_fresh.txt`, `raw/swift170_fresh.txt` |
| CAP-404 + providers wrong path | 05, 06, 10, 15, 19 R1–R3; `raw/proofs_pk_final.txt` |
| Jobs = candidate ledger, LIMIT 50, detail 200 | 10, 12, 19 R4; `raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt`, pk_09/pk_10 |
| Usage 43 = candidate window (exact JSON match) | 10, 11 (pk_16), 19 R5; `raw/proofs_pk_final.txt` |
| Observability = scratch via env inheritance; label false | 03, 10, 15 (PK-UI-006), 19 R6; `NextGenClient.swift:167`, `schema.py:17-29`, pk_17 |
| PK-SEC-001 bypass (gates/audit/timeouts/redaction) | 03, 09, 15, 19 R7; `MCPToolBridge.swift:467,474,603,227,429,516`; scratch audit=0 counts |
| DDG `-32022` + catalogue drift | 05, 06, 15 (PK-MCP-001), 19 R8; `raw/ddg_probe.txt`, `catalogue.json` |
| Registry states (14/11 canonical; 12/12 scratch; orphans/dup) | 05, 07, 10; `raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt` |
| 31 destinations + Help; "32 Workspaces" card | 02, 04, 11, 15 (PK-UI-005); pk_12, `ContentView.swift`, `AppState.swift` |
| Model counts 19/16/12/11-cached | 04, 10, 15 (PK-UI-004); pk_00/01/03/05/32, `lms ls` |
| GUI 41 captures content-verified; 5 intent≠content | 11 (manifest), 19 R15; `screenshots/`, `raw/proofs_pk_final.txt` (times/sizes) |
| Recordings 0 (none claimed) | 11, 17; screenshots-only driver record |
| LM OFF; no loaded marker | 10, 17, 19 R16; `raw/proofs_pk_final.txt` (`lms status`, lsof) |
| PLI untouched; proposals only | 17 (§18 list); PLI mtime unchanged (no edit performed) |
| No source/DB/service/model/Git mutation | 01 preservation statement; 00 integrity; canonical hash R13 |

Package inventory: files 00–19 (20 markdown) + `raw/` (18 files: 16 probes/logs + 2 CSV) + `screenshots/` (41 PNG) = 79 files + `SHA256SUMS.txt`. All checksums verified after freeze (see SHA256SUMS verification note in final report).

# Phase K — 14 Regression & Test Integrity (§14 Phase K)

Runner inspected before execution (`scripts/run_phase_e_regression.py`): 17 suites; each child isolated to a fresh temp DB (`STUDIO_REGISTRY_DB`/`AI_STUDIO_DB` → `TemporaryDirectory(prefix="aistudio_regression_iso_")`); SHA-256 guards on canonical+candidate before/after every suite (canonical byte-change = mutation; candidate byte-change with identical logical snapshot = WAL-churn note via `_logical_db_snapshot` mode=ro). No test was modified. No bundle rebuilt (Swift row runs frozen F.2 binary by design).

## Fresh runs (this phase, raw-verbatim)

| Run | Command (essence) | Result | Exit |
|---|---|---|---|
| G.3 security suite | `python3 tests/test_phase_g3_security_remediation.py` | **11 passed / 0 failed** (`raw/suite_g3_fresh.txt`) | rc0 |
| Swift unit tests (running 1.7.0 binary) | `AI Studio 1.7.0 --unit-tests` | **42/42 passed** incl. SWIFT-11 use-after-move (`raw/swift170_fresh.txt`) | rc0 |
| Full regression runner | `python3 scripts/run_phase_e_regression.py --csv raw/regression_runner_pk.csv` | **416 passed / 1 failed**, `DB_PRESERVED: True` (`raw/regression_runner_pk.txt`) | **RC=1** |

Per-suite (fresh): G.3 11/0 · G1 14/0 · E1 59/0 · E 49/0 · D 10/0 · ABC 19/0 · Phase3 20/0 · **Phase4 11/1** · connectivity 12/0 · central 35/0 · nextgen 30/0 · Phase2 11/0 · recovery 28/0 · QA-remediation 13/0 · Kaggle 11/0 · calc 41/0 · F.2 Swift 42/0. Canonical identical before/after (`9734a341…`); candidate WAL-churn only (G1/Phase3/connectivity).

## The single failure — P4-10 (PK-TST-001, P4 test defect, NOT product)

`tests/test_mcp_phase4.py:189-197` asserts Colab classification == `BLOCKED` (requires `hub.sync_server("mcp-colab")` to **fail** in sandbox). On this unrestricted host sync succeeds → classification `PARTIAL` (or healthy) → assertion fails. **Proof (fresh, isolated):** `{"ok":true,"protocol_version":"2025-11-25","health_status":"healthy","tools_count":1,"duration_ms":449}` (837 ms in DDG seed). Root cause class: test-environment-assumption inversion. Colab *pairing* remains unverified either way (sync ≠ paired). Caution recorded: an earlier isolated re-run piped through `tail` masked RC — suite output (11/12) is authoritative, RC claim not cited.

## Integrity statement

Canonical DB byte-identical across all runs; totals reconcile (415 G.3-era + 2 new G.3 checks = 417 = 416+1); no suite skipped silently (all 17 rows enumerated with durations). Automated passes are **not** presented as live acceptance (§19).

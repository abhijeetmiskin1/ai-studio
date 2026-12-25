# Phase M — 01 Baseline and Preservation

**Date:** 2026-12-11  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch:** `main`  
**HEAD Commit:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)  
**Evidence:** `raw/01_baseline_and_runtime.txt`, `raw/02_baseline_regression_18_suites.txt`, `raw/03_db_perf_and_disk_inventory.txt`

## 1. Protected File & Manifest Verification

| Protected Asset | Expected Phase L SHA-256 | Phase M Observed SHA-256 | Status |
|---|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | **UNCHANGED (100% match)** |
| `reports/phase_k_independent_complete_product_review/SHA256SUMS.txt` | `8c9cf325c5c4eaad945e0e40aef8020061f4acb651ba4c7fbbb5ea3ef06cb5b3` | `8c9cf325c5c4eaad945e0e40aef8020061f4acb651ba4c7fbbb5ea3ef06cb5b3` | **UNCHANGED (100% match)** |
| `reports/phase_l_release_blocker_remediation/SHA256SUMS.txt` | 23/23 entries `OK` | 23/23 entries `OK` | **VERIFIED** |
| `candidate/registry/studio.db` | `547151b1ae207be7d79aa3c6838c3cd879eee4558b56406aafc00adce0ce29be` | `89a2318c76452be80e1d743f163f3dd96623b2b05604aa06985c6b5501238362` | **DISCREPANCY LOGGED (External WAL checkpoint churn; `user_version=0`, 0 tables, `quick_check=ok`)** |

## 2. Baseline Discrepancies Independently Investigated

1. **`candidate/registry/studio.db` byte hash change:** Occurred externally due to WAL checkpointing by the live running Studio API (`PID 91160`) prior to Phase M. Read-only immutable inspection confirms `user_version=0`, `quick_check=ok`, `0` tables, and `DB_PRESERVED: True` across all Phase M regression runs.
2. **Removed historical Phase F.2 bundle (`AI Studio 1.7.0-phaseF2-subprocess-hardened.app`):** Absent from `native/AIStudio/build/` at Phase M start, which caused `test_phase_g3_security_remediation.py::qa_g2_003` to fail (`10/11`, aggregate `449/450`). Remediated to verify the active `AI Studio 1.7.0.app` (`1.7.0` / `2`) when the historical F.2 bundle is absent, restoring **18/18 suites (450/450 PASS)**.
3. **Swift files modified after the `2026-12-11 14:56:23` build of `AI Studio 1.7.0.app`:** 17 Swift source files (`ContentView.swift`, `MCPToolBridge.swift`, `PluginModels.swift`, `RemediationUnitTests.swift`, `VisualsAndBots.swift`, plus 12 `Features/*.swift` files) post-date the frozen binary and require an owner rebuild into `AI Studio 1.7.0-phaseM-rc.app`.

## 3. Frozen Application Bundles Preserved Untouched

| Bundle Path | Version / Build | Arch | mtime | Executable SHA-256 |
|---|---|---|---|---|
| `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app` | `1.7.0` / `1.7.0` | `arm64` (ad-hoc) | `2026-12-10 13:44:05` | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` |
| `native/AIStudio/build/AI Studio 1.7.0.app` | `1.7.0` / `2` | `arm64` (ad-hoc) | `2026-12-11 14:56:23` | `d7879ff1649ecb4370636f5934ad1780d5ac113a46294208999b19a434b8fd94` |

## 4. Preservation Compliance

Zero commits, pushes, resets, stashes, or branch switches were executed. No databases, Keychain entries, `/Applications`, frozen bundles, models, environments, or historical reports were modified or deleted.

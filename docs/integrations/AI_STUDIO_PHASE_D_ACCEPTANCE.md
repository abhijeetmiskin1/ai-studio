# AI Studio 1.7.0 — Phase D Live Integration Acceptance & Release Readiness Report

**Date:** 2026-12-10  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / Base Commit:** `main` @ `df11261` (working tree preserved; zero commits, pushes, resets, cleans, or `/Applications` installs performed)  
**Frozen Phase D Candidate:** `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app`  
- Architecture / Version / Signature: `Mach-O 64-bit executable arm64` · `1.7.0` · Ad-hoc signed (`codesign --verify --deep --strict` valid)  
- Executable SHA-256: `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e`  
**Evidence Directory:** `reports/phase_d_acceptance/` (verified via `SHA256SUMS.txt`)

---

## 1. Executive Verdict

**Overall Phase D Release Verdict:** **PARTIAL (Automated Engineering, Security Hardening, Red-Team & Frozen Candidate VERIFIED at 284/284 Checks; Live Networked Services, Live Playwright Chromium, Live Local LLM `:1234`, and Live macOS GUI Acceptance Remain BLOCKED in Sandbox and Require Owner Desktop Execution)**

No blocked live integration is claimed as passed. Every component below is classified strictly by direct execution evidence.

| Domain / Acceptance Gate | Classification | Grounded Evidence |
|---|---|---|
| Baseline & Prior Bundle Preservation (5 prior `.app` bundles) | **VERIFIED** | All 5 prior `.app` bundles preserved byte-for-byte (`baseline.txt`, `candidate_freeze.txt`). |
| Test-Total Discrepancy Reconciliation (251 vs 161) | **VERIFIED** | Reconciled cleanly with zero double-counting: **284/284** passing checks across 13 isolated runnable suites (`test_reconciliation.txt` + `redteam_results.txt`). |
| Database Identity & Isolation (`registry/studio.db`, `candidate/registry/studio.db`) | **VERIFIED** | Zero drift across Phase 4, Phase A+B+C, and Phase D. `registry/studio.db` SHA-256 `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (`user_version=16`, `integrity_check=ok`, `41` tables); `candidate/registry/studio.db` SHA-256 `f90bce6d294053cbc7c5454f6b7b3af712ab4fe7cf3015551095799ab29fd701` (`user_version=0`, `integrity_check=ok`, `19` tables). |
| Stage D Security Red-Team & Root-Cause Hardening (`D-SEC-001..003`) | **VERIFIED** | Discovered & fixed 3 real security defects (`wrap_untrusted_content` tag-breakout, empty-scope tool bypass in `LocalAgentRuntime`, and loader env-key/command-sub injection in `validate_manifest`). `tests/test_phase_d_security_redteam.py` passes **10/10**. |
| Phase A/B/C Core Automated Suite (`test_abc_plugin_agent_ecosystem.py`) | **VERIFIED** | **18/18** passed post-hardening; all 7 native stdio MCP servers pass JSON-RPC `initialize` + `tools/list`. |
| Native Swift Unit Tests (`AI Studio 1.7.0-phaseD-acceptance.app --unit-tests`) | **VERIFIED** | **23/23** passed (`SWIFT-1a..10d`). |
| Performance & Subprocess Lifecycle | **VERIFIED** | Catalogue load `4.62ms` median, discovery `4.43ms`, routing `0.003ms`, gateway exec `3.13ms`, stdio MCP roundtrip `41.93ms` with clean exit `rc=0`. |
| Live Brave Search API (`BRAVE_API_KEY` + outbound HTTPS) | **BLOCKED** | `BRAVE_API_KEY` unset and sandbox blocks outbound sockets (`Errno 1 Operation not permitted`). Owner runbook provided in `AI_STUDIO_PHASE_D_OWNER_GUIDE.md`. |
| Live Web Fetch to Public Internet URLs | **BLOCKED** | Sandbox blocks outbound sockets. SSRF guard, redirect-hop blocking, HTML-to-Markdown, truncation, and untrusted wrapping are **VERIFIED** offline; live public HTTPS fetch requires owner desktop run. |
| Live Playwright Browser Automation (`npx` / Chromium) | **BLOCKED** | `node`/`npx` not installed on PATH in sandbox and outbound downloads blocked. Session isolation, tab caps, read-only guards, and SSRF checks are **VERIFIED** offline. |
| Live Local Model E2E (`127.0.0.1:1234` LM Studio) | **BLOCKED** | Localhost `:1234` unreachable in sandbox (`Errno 1`). 3-tier compatibility (`native_tool_calling`, `json_compat_adapter`, `safe_chat_fallback`), multi-step Search->Fetch provenance upgrade, loop prevention, and crash recovery are **VERIFIED** via deterministic adapters. |
| Live macOS GUI Acceptance & Screenshots (`WindowServer`) | **BLOCKED** | Headless sandbox has no WindowServer / Screen Recording session. Must be executed on owner desktop using `AI Studio 1.7.0-phaseD-acceptance.app`. |
| Independent Claude Code Desktop QA | **NOT EXECUTED** | Frozen candidate and read-only handoff (`AI_STUDIO_PHASE_D_CLAUDE_HANDOFF.md`) ready. |

---

## 2. Test-Total Reconciliation (251 vs 161 -> Authoritative 284/284)

The prior difference between "251/251" (Phase 4) and "161/161" (Phase A+B+C) was **not** a regression — Phase A+B+C executed a focused 7-suite subset whereas Phase 4 executed a broader 12-suite set. In Phase D, every standalone runnable suite was executed cleanly with zero double-counting:

| # | Suite | Interpreter / Binary | Result |
|---:|---|---|---|
| 1 | `tests/test_phase_d_security_redteam.py` *(new Phase D)* | `/usr/bin/python3` | **10/10** |
| 2 | `tests/test_abc_plugin_agent_ecosystem.py` | `/usr/bin/python3` | **18/18** |
| 3 | `tests/test_mcp_phase4.py` | `/usr/bin/python3` | **12/12** |
| 4 | `tests/test_mcp_phase3.py` | `/usr/bin/python3` | **20/20** |
| 5 | `tests/test_mcp_connectivity.py` | `/usr/bin/python3` | **12/12** |
| 6 | `tests/test_central_platform.py` | `/usr/bin/python3` | **35/35** |
| 7 | `tests/test_nextgen_integrations.py` | `/usr/bin/python3` | **30/30** |
| 8 | `tests/test_phase2_platform.py` | `/usr/bin/python3` | **11/11** |
| 9 | `tests/test_production_recovery.py` | `/usr/bin/python3` | **28/28** |
| 10 | `tests/test_qa_remediation.py` | `/usr/bin/python3` | **13/13** |
| 11 | `tests/compute_scheduler_test.py` | `/usr/bin/python3` | **31/31** |
| 12 | `tests/calc_cases.py` | `environments/math/bin/python` | **41/41** |
| 13 | `AI Studio 1.7.0-phaseD-acceptance.app --unit-tests` | Native `arm64` Swift | **23/23** |
| | **Authoritative Runnable Total** | **13 Suites** | **284/284 PASS** |

Non-standalone / blocked scripts in `tests/`:
- `tests/codegen_lru_tests.py`: Evaluation snippet expecting model-generated `LRUCache` prepended (not a standalone suite).
- `tests/security_audit.py`: **BLOCKED** in sandbox (live loopback HTTP socket `Errno 1 Operation not permitted`).

---

## 3. Preserved & Frozen `.app` Bundle Checksums

| Bundle Path | Version | Executable SHA-256 | Status |
|---|---|---|---|
| `native/AIStudio/build/AI Studio 1.5.35.app` | 1.5.35 | `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-phase3.app` | 1.5.35 | `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-phase3qa.app` | 1.5.35 | `5841c785336057fb8e9a6c747677b48b6a14f102879bb270ec5dcd99b3d151e9` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app` | 1.5.35 | `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app` | 1.7.0 | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app` | 1.7.0 | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` | **Frozen Phase D Candidate** |

---

## 4. Performance Comparison (Phase D vs Phase A+B+C Baseline)

| Metric | Phase A+B+C Baseline | Phase D Median | Phase D Max | Status |
|---|---:|---:|---:|---|
| Catalogue load (10 plugins) | `4.88 ms` | `4.62 ms` | `6.58 ms` | **VERIFIED (No regression)** |
| Tool discovery (enabled tools) | `8.90 ms` | `4.43 ms` | `11.31 ms` | **VERIFIED (Faster)** |
| Intent-to-tool routing | `0.07 ms` | `0.003 ms` | `0.072 ms` | **VERIFIED (No regression)** |
| Gateway `fs_read_file` + SQLite audit | *(new)* | `3.13 ms` | `6.04 ms` | **VERIFIED** |
| Stdio MCP spawn + init + `tools/list` + exit | *(new)* | `41.93 ms` | `42.29 ms` | **VERIFIED (`rc=0`)** |

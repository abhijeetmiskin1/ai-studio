# AI Studio 1.5.35 — Complete Engineering Acceptance Executive Summary

**Package:** `AI_STUDIO_COMPLETE_ENGINEERING_ACCEPTANCE_20261209`  
**Date:** 2026-12-09  
**Application:** `AI Studio` v1.5.35 (Build `1`, `com.abhijeet.aistudio.native`, `arm64`)  
**QA Baseline:** `738b4c2022148ca92fd1e40c22c08185bf328cf9` (Claude Code Desktop independent read-only QA: `PASS WITH LIMITATIONS`, 18 bugs)  
**Candidate Binary SHA-256:** `06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f`  
**Overall Engineering Verdict:** **PASS — READY FOR OWNER VISUAL SPOT-CHECK & COMMIT/INSTALL APPROVAL**

---

## Key Outcomes

1. **All 18 Independent QA Bugs Resolved (`BUG-0001`..`BUG-0018`):** Root-cause fixes implemented across Swift and Python (`d4eb343`, `3afc817`, working tree) with dedicated unit & regression coverage.
2. **Visual & UX Polish Across 32 Workspaces:** Audited all filed QA screenshots and resolved 9 UI/layout/honesty defects (`WorkspaceHeroHeader` vertical blowout, `FloatingAssistant` orb blocking Chat Send, `ModelLibraryView` MLX mislabeling & truncation, Overview `32 Workspaces`, `IntegrationsView` MCP Approve/Revoke UI, Voice/Transcription Language picker clipping, Observability Lab KPI height alignment, Eval Lab honesty subtitle).
3. **MCP Integration Completed End-to-End:** Both Native Swift (`MCPRegistry`, `MCPToolBridge`, `IntegrationsView`) and Python (`MCPHub`, `studio_mcp.py`) stacks now support `tools/list`, `resources/list`, and `prompts/list` discovery, explicit user approval (`APPROVED`/`UNAPPROVED` + 60s `args_sha256`-bound token gate), command-injection protection, legacy bare-executable resolution (`python3`), and secret-redacted audit logs.
4. **155 / 155 Automated Regression Checks Passing (100%):** Across all 7 suites (`calc_cases.py` 41/41, `compute_scheduler_test.py` 31/31, `deep_regression_test.py` 16/16, `test_nextgen_integrations.py` 30/30, `test_kaggle_gpu_pipeline.py` 11/11, `test_qa_remediation.py` 13/13, `AIStudio --unit-tests` 13/13).
5. **Zero Canonical Pollution & Honest Boundaries:** `registry/studio.db` (`integrity_check == ok`), `reports/evals/` (12 files), `reports/mlflow_bundles/` (6 files), and `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/` remain 100% untouched. Sandbox-blocked live GUI screenshots (`osascript -10827`), optional uninstalled SDKs/CLIs, and unstarted/external services are explicitly disclosed rather than fabricated.

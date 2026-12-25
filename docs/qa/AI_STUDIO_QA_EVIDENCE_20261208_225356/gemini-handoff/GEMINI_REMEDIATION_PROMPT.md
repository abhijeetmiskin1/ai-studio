# GEMINI_REMEDIATION_PROMPT — AI Studio Forensic QA Handoff (copy-ready)
You are Gemini (with Neon), the application developers. Claude Code Desktop performed INDEPENDENT READ-ONLY forensic QA. Do not blindly trust suspected causes in bug reports — reproduce first, then root-cause, then fix verified defects only.

## 1. Inspect the evidence package
Root: AI_STUDIO_QA_EVIDENCE_20261208_225356/ — start at FINAL_QA_VERDICT.md, EXECUTIVE_SUMMARY.md, EVIDENCE_INDEX.json, SHA256SUMS.txt. Screenshots: screenshots/SCREENSHOT_INDEX.csv (19 filed, OCR+visual verified). Logs: screenshots/_redo_logs/ (nav_map.txt, ocr_map.txt). Tests: automated-tests/AUTOMATED_TEST_REPORT.md + logs/. DB: feature-acceptance/database-row-inspection.txt. Integrations: integrations/INTEGRATION_AVAILABILITY_MATRIX.md.
PRIVACY: screenshots/_invalid_sweep2_quarantine/UI-022-jobs.png (legacy) contains third-party personal names from an occluding window — DELETE it, never ship. No credentials exist anywhere in this package; do not add any.

## 2. Verify baseline and build
Repo main @ 738b4c2022148ca92fd1e40c22c08185bf328cf9, app v1.5.35 (1) adhoc arm64, installed app == candidate build (SHA-256 8c00db62...). Uncommitted team changes existed at baseline (APIServerView.swift, ManagementViews.swift, acceptance_v3.sh, acceptance_v4.sh, MODEL_REGISTRY.local.json) — preserve them. Rebuild only in your own workflow; QA made zero source changes.

## 3. Read bugs in priority order
High: BUG-0001, BUG-0002, BUG-0003, BUG-0004, BUG-0009. Medium: BUG-0005..0008, BUG-0010, BUG-0011, BUG-0015. Low: BUG-0012..0014. Full template per bug in bugs/BUG-XXXX.md (expected/actual/repro/evidence/impact/hypothesis-labeled cause/remediation/regression/acceptance).

## 4. Review media
19 verified screenshots (see SCREENSHOT_INDEX.csv). 16 destinations + all recordings were BLOCKED by macOS lock screen (owner unlock + recapture loop required — scripts pattern in _redo_logs/nav_map.txt; verify each capture by OCR heading /tmp/ocr_head crop 500,60,900,320, lower crop for Jobs/Library-style hero cards). Never file a capture by filename alone — sweep2 mislabels proved why.

## 5-7. Reproduce, inspect source, root-cause (per defect, evidence paths in each bug report)
- BUG-0009 (Reproduced): AX entire-contents hangs on Usage (3x, ~0 CPU). Isolate which subtree blocks; bounded fix.
- BUG-0001/0002 (Reproduced): Eval detect-only + mock artifacts + shared-dir pollution (lead's own test run grew reports/evals 10->12 — expected, QA preserved it; do not delete history silently).
- BUG-0003..0006 (UNCONFIRMED static): reproduce native MCP behavior at runtime before fixing. Recommended tests in REGRESSION_REQUIREMENTS.md #2.
- BUG-0007 (Reproduced): port contract — decide single source of truth; document how live 17802/17809/17810 overrides are set (not in repo today).
- BUG-0008 (Reproduced): Jobs ID column wrap — inspect Jobs view sizing.
- BUG-0010 (Reproduced): registry disjointness — decide mirror vs namespace; document load precedence.
- BUG-0011 (Reproduced): MLflow fallback bundle presentation.
- BUG-0012/0014 (Reproduced): schema completeness + run timestamps. BUG-0013/0015: verify then fix copy/scripts.

## 8. Prioritize
Data-integrity/security first: BUG-0002 (test pollution/misleading artifacts), BUG-0003/0004 (MCP), BUG-0007 (startup contract), BUG-0009 (a11y hang), then Medium, then Low.

## 9-11. Fix verified defects only; preserve architecture
Stdlib-first, loopback-only, zero-egress defaults, token 0600 discipline, gated-hub controls, honest OPTIONAL labeling, and Kaggle/Unsloth guardrails must be preserved. Smallest correct change per defect. If supported, use parallel agents with EXCLUSIVE file ownership per bug; one integrator; no two agents on same files.

## 12. Regression tests (REGRESSION_REQUIREMENTS.md)
Rerun SAFE 129 checks. Add native Swift test target (none exists). Eval honesty, port contract, registry precedence, bundle markers, AX smoke, Jobs layout, MCP parity/dead-path tests. Never run acceptance_v3/v4/security_audit against canonical DB.

## 13. Preserve security/privacy
No hardcoded secrets; env-only keys; never print tokens; keep 127.0.0.1 binds; keep remote OTLP blocked by default.

## 14. Validate integrations after fixes
MCP (both stacks), Eval (real run vs LM Studio), Observability (local trace appears), Kaggle (existing artifacts only — NO new paid/GPU submissions without owner approval), Unsloth T4 guards, MLflow fallback honesty, ComfyUI offline honesty, Dataset Lab formats + tamper block.

## 15-17. Rebuild + test
swift build (CLT only — no xcodebuild on QA machine; use team's full toolchain), run SAFE suites + new tests, capture before/after screenshots with OCR verification, diff against this package.

## 18-19. Reopen app; repeat workflows
Unlock Mac, recapture 16 missing destinations + nested/resized states, record REC-001..013 (test screencapture -v / Screen Recording permission first), file via SCREENSHOT_INDEX + RECORDING_INDEX updates.

## 20. Independent review
Fresh reviewer pass on diff: no canonical-DB mutations in tests, no weakened assertions, no fabricated evidence.

## 21. Unresolved / owner actions
Owner: unlock Mac for recapture; decide CAUTION-suite window (security_audit, bench_suite); decide port-override mechanism; approve any Kaggle submissions; restore Gemini/Music window visibility (hidden reversibly during QA, none quit).


## Addendum — 2026-12-09 recapture round (supersedes PARTIAL-era notes above)
- **Coverage now complete:** all 32 destinations screenshot-verified (35 filed stills, SCREENSHOT_INDEX.csv updated) and 7 genuine tours recorded (REC-001/002/005/008/010/011/013 Complete; REC-003/004/006/007/009/012 Blocked with reasons — see recordings/RECORDING_INDEX.csv). The earlier "16 destinations blocked / lock screen" blocker is RESOLVED (owner unlocked twice; display held awake with reversible caffeinate during sweeps).
- **New defects:** BUG-0016 (sidebar scroll/keyboard), BUG-0017 (Cmd+K), BUG-0018 (latency-probe artifact — methodology honesty, not an app bug). Read bugs/BUG-0016.md..0018.md.
- **False-positive discipline example:** walk save v5-audio-editor.png was a Voice Studio frame (matcher tripped on subtitle word "audio"); renamed v5-audio-editor-FALSEPOS-voice.png and re-captured genuinely. Do not file matcher-only evidence without heading verification.
- **Interesting corroborations:** Help screen service map (17802/17809/17810/1234, gateway opt-in) matches live lsof; Runtimes screen shows 7/10 active; Integrations shows 1 MCP while DB mcp_servers=0 (registry file vs DB divergence — relevant to BUG-0003/0005); Model Library shows 20 models (10+11 split across registries per QA-A counts — reconcile in BUG-0010 work).
- **Privacy:** screenshots/_invalid_sweep2_quarantine/ still contains the privacy-sensitive legacy UI-022 (third-party names from an occluding contacts window). Delete that file before any external distribution, then regenerate SHA256SUMS.txt. Raw lock-screen diagnostics (_full.png/_full2.png) and _probe.mov are in _redo_raw/recordings respectively — keep or delete per your judgment; they are not filed evidence.
- Occluder windows were hidden reversibly (AX visible=false) throughout; none quit/killed. caffeinate assertion (PID 22360) was stopped at QA end.

# Executive Summary — AI Studio Forensic QA (FINAL)

- **App:** AI Studio v1.5.35 (build 1), bundle com.abhijeet.aistudio.native, adhoc arm64
- **Repo / branch / HEAD:** /Users/abhijeetmiskin/AppData/Ai studio · main · 738b4c2022148ca92fd1e40c22c08185bf328cf9 (main)
- **Verdict:** PASS WITH LIMITATIONS (see FINAL_QA_VERDICT.md for the 25-item accounting). The app's local surface is broadly functional and honestly labeled in most places; the limitations are specific, reproduced defects (18 bug reports), not coverage gaps — all 32 destinations were captured, 7 genuine tours recorded, 129/129 checks in the 5 runnable suites passed (with internal counts verified, not just exit 0).

## Headline verified facts
- 35 filed screenshots covering all 32 destinations (heading-OCR verified, single-read visual checks where needed); 31 invalid sweep2 files quarantined (incl. 1 privacy-sensitive occlusion — DELETE before distribution).
- 7 genuine recordings REC-001/002/005/008/010/011/013 (h264, 26–181s, frame-verified); REC-003/004/006/007/009/012 Blocked with honest reasons (no fabrication).
- Automated: 129 checks passed / 0 failed across calc_cases (41/41), compute_scheduler (31), deep_regression (16/16), nextgen integrations (30/30), kaggle pipeline (11/11). CAUTION suites (security_audit, bench_suite) and DO-NOT-RUN suites (acceptance_api/v3/v4) intentionally not run against canonical state.
- Live services: Studio API :17802 UP, Calculator :17809 UP, Compute :17810 UP, LM Studio :1234 UP (0 loaded), Gateway :17817 DOWN, ComfyUI :8188 DOWN (optional). DB copies: integrity ok, FK pass, 36 user tables, user_version 0.
- Bugs: 18 reports — Critical 0, High 5 (0001 eval detect-only, 0002 mock artifacts+pollution, 0003 native MCP ungated, 0004 MCP dead path, 0009 AX hang), Medium 8 (0005,0006,0007,0008,0010,0011,0015,0016), Low 5 (0012,0013,0014,0017,0018).

## Honest positives (verified, not marketing)
Loopback-only binds (lsof-proven), auth-gated health (401), 0600 token + hashed clients + constant-time compare, zero-egress telemetry defaults with remote-block test, no hardcoded secrets, hardened job-worker + AST calc engine, Kaggle T4 CUDA artifacts real (2xT4, fp16 verified, QLoRA step training), Unsloth Apple-Silicon refusal correct, Help screen's known-limitations list is candid.

## Limitations that remain (owner/Gemini actions)
Security_audit + bench_suite need an owner window (they mutate live state); VoiceOver pass needs owner enabling AT; nested dialogs/resized-window captures not taken (read-only geometry); ca­nonical-DB-touching suites remain prohibited. Git integrity: HEAD unchanged; the only delta vs baseline is reports/evals/ growing 8→12 files because the app's own safe suite writes mock artifacts there (BUG-0002) — preserved as evidence, not reverted.

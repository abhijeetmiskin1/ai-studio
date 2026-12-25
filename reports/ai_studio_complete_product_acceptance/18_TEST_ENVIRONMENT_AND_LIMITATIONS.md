# Complete Product Acceptance — 18 Test Environment & Limitations

## Environment (measured 2026-12-11, repo `/Users/abhijeetmiskin/AppData/Ai studio`, HEAD df112617 main)
- Running app: `AI Studio 1.7.0.app` build 2, PID 85328, scratch-DB env (owner-launched). API PID 1166 (Dec 8) on candidate ledger. LM Studio server OFF throughout. Screen LOCKED throughout (`CGSSessionScreenIsLocked`, screencapture rc=1, 0 windows) — rechecked at audit resumption, still locked.
- Protected assets verified intact at end: canonical `registry/studio.db` SHA-256 `9734a341…` unchanged; candidate DB logical identity intact (runner DB_PRESERVED True; byte churn = WAL checkpoint only, pre-existing behavior). Frozen F.2 bundle untouched. No commit/push/install/restart/load performed by QA.

## Limitations (what this audit could NOT do, and why)
1. **GUI/Computer Use**: RESOLVED in GUI pass (file 19): owner unlocked, PID 14997 tour captured (31+1 screens), Calculator + Chat operated. Residual: 0 recordings (stills only); Jobs detail-selection produced no pane; chat "View job"/"Details" unresponsive (P3).
2. **Model inference**: LM server OFF; starting it = owner action (environment repair forbidden in spirit; also 27B never-load rule). Retry: owner starts `lms server start`, QA loads smallest (lfm3-1.7b) only if separately authorized... note: load itself routes through API jobs writing candidate DB — needs explicit owner OK under Part 3.
3. **Job creation**: writes protected candidate ledger → not executed. Retry needs owner waiver or API pointed at scratch DB (API currently hard-resolves its DB; STUDIO_REGISTRY_DB does not redirect PID 1166).
4. **Authenticated external**: Brave/GitHub keys absent (owner-gated Keychain entry). Parallel keyless path used instead — proven working.
5. **Cleanup deletion**: permission layer denied `rm -rf`; NOTHING deleted. Manifest stale re `.playwright-mcp/` (QA's own Playwright runs added files Dec 11 — re-manifest before any deletion). Owner commands in file 01.

## Cleanup final accounting (Part 3 requirement)
- **Deleted by QA: nothing.**
- **Preserved: everything**, including all G.1/G.2/G.3 security evidence, all bundles, DBs, configs, credentials.
- QA-generated this audit: this evidence package + `.playwright-mcp/` page snapshots from live Playwright navigations (repo root, harmless, listed in raw logs).

## Reproducibility
All probes in `/tmp/l6_phase*.py` + preserved G.2 probes; raw outputs in `raw_test_results/`. Isolated temp DBs throughout; product scratch registry never written by QA (approvals/installs were isolated-DB only).

# Phase K — 17 Environment Limitations & Owner Actions (§17/§18 Phase O input)

## Environment limitations (exact blockers, nothing inferred)

| Limitation | Exact blocker | Effect |
|---|---|---|
| LM Studio inference | `lms status` = OFF; no `:1234` LISTEN (fresh `lsof` empty) | Chat/vision/embeddings/RAG-embed/TTS/STT/music execution NOT VERIFIED; starting server forbidden to QA (§2) |
| Recordings | Capture driver is stills-only (`screencapture` frames); no genuine continuous-walkthrough tooling exercised | 0 recordings; status NOT VERIFIED, none claimed |
| Brave authenticated search | No Brave credential present (`MISSING_API_KEY` prior live; credential tables 0 rows presence-only) | Native web/news search BLOCKED (auth) |
| Shuttrr execution | Daemon down (prior live); discovery healthy fresh | 20 tools discovered, 0 executed |
| Colab execution | Notebook session unpaired (`browser_paired: False` prior; sync healthy fresh ≠ paired) | 1 tool blocked |
| Mutating GUI operations | §2 forbids clicks that persist state (send/compute/generate/load/install/approve/settings edits) | Execution legs of feature screens PRESENT BUT UNVERIFIED this phase |
| Approval-dialog live test | Granting approvals mutates approval state (forbidden) | Dialog leg NOT VERIFIED; backend lifecycle suite-proven |
| Prompt-injection/provenance testing | No benign isolated harness exercised this phase | Recorded NOT VERIFIED (file 08), no claim made |
| External re-verification (Parallel/Playwright/cricket) | Prior isolated raw accepted per §3 anti-rerun rule | Marked VERIFIED AUTOMATED ONLY / prior-live, honestly scoped |

## Owner actions required (outside QA authority)

1. **Restart Studio API on current source** (and fix `/api/v1/providers` path in both `studio_mcp.py` copies) → then re-execute the six CAP-404 tools. [PK-CAP-404]
2. **Decide PK-SEC-001 remediation**: route Swift UI calls through ToolGateway (preferred) or port controls; add durable-audit regression. [release-blocking]
3. **Start LM Studio server** (`lms server start`) if inference acceptance is wanted; load smallest model only (never 27B in QA without explicit separate authorization); note load writes candidate-ledger jobs. [unblocks §9 gate]
4. **Registry reconciliation** (owner-run migration): Brave-official orphan + `local-ai-studio`/`mcp-local-studio` duplication. [PK-REG-001]
5. **Optional**: provide Brave credential via Keychain owner-path; pin/fix DuckDuckGo server version. [PK-MCP-001]
6. **Evidence commit**: package is uncommitted per §2 (no authorization to commit). Owner may commit `reports/phase_k_independent_complete_product_review/`.

## PLI proposals (§18 — proposals only; PLI NOT edited)

Evidence-tied additions proposed for `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` §8 (new), each sourced to a Phase K file:

1. **Two execution paths, one audit hole** — Swift direct vs Python gateway control table (file 09); lesson: *suite-green ≠ path-covered*.
2. **Stale-process skew diagnosis** — 404 body string (`unknown path` vs `unknown v1 path`) as process-age fingerprint; mtime vs start-time comparison (file 10).
3. **LIMIT-as-total trap** — badge counts must name their denominator (file 10/15 PK-UI-002).
4. **Env-inheritance tracing** — subprocess without `environment` override inherits app posture; hardcoded labels lie under scratch (file 03/10 PK-UI-006).
5. **Registry divergence** — API honors `AI_STUDIO_ROOT` only; "isolated posture" claims must be traced per-process (PK-OBS-001).
6. **Protocol negotiation matrix** — hub speaks three eras; catalogue promises ≠ server reality (file 05 PK-MCP-001).
7. **Computer-Use attribution discipline** — intent filename ≠ content 5/41; sequential-Read rule; driver `BAD`-filter hazard (file 11).
8. **Test-environment inversion** — P4-10 pattern: assertion requiring failure flips on real host (file 14 PK-TST-001).
9. **Count-surface reconciliation** — 19/16/12/11 models and 31-vs-32 destinations: name the backing registry every time (files 02/10/15).
10. **Verified-vs-unverified claim hygiene** — presence ≠ execution (Downloads cache, Video READY, gallery history) (files 04/11/16).

No PLI file was modified by this review (§18/§2).

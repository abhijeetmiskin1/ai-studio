# Complete Product Acceptance — 00 Executive Summary & Verdict

**Assignment:** AI Studio 1.7.0 — Complete Product Capability, MCP, Plugin, Computer-Use & Live Feature Acceptance Audit (independent, read-only).
**Candidate:** `AI Studio 1.7.0.app` build 2 (PID 85328, scratch-DB posture, owner-launched). HEAD `df112617` main.
**Evidence:** this package (`reports/ai_studio_complete_product_acceptance/`), raw probe outputs, GUI pass (files 10/19, screenshots/gui_pass 00–33), 0 recordings (none claimed).

## VERDICT: CONDITIONAL PASS — IMPORTANT LIMITATIONS REMAIN

(Part 18 option 2 of 5. Not PASSED: CAP-404 breaks model listing/routing through MCP; the UI's own tool path lacks durable audit; GUI/Computer-Use acceptance could not be executed. Not PARTIAL/FAIL: the gateway core, native toolset, search/fetch, approvals, and subprocess hardening are all live-proven; zero P0 defects; zero fake successes found.)

## Answer to the assignment's final question
*Which exact features genuinely work today, through the actual application/backend, and what proves it?*
- **Backend-proven live (L3):** 15 native tools (fs/sqlite/terminal/github×5/fetch/browser-session); local-studio 7 reads; compute providers/quota/jobs; Parallel web search+fetch (keyless, incl. the confirmed India v Pakistan CWC-2027 fixture: 10 Oct 2027, Johannesburg, ODI — official ICC source); Playwright navigate/snapshot; approval lifecycle with replay denial; calculator engine; dual-audit gateway.
- **Suites fresh:** G.3 security 11/11; regression runner 416 pass / 1 fail (test-assumption P4-10, root-caused); Swift unit tests on the NEW binary 42/42.
- **Broken (P1):** CAP-404 — six local-studio tools 404 because the running API (Dec 8) predates the v1 router, plus one permanent wrong-path bug (`/api/v1/providers`). DuckDuckGo MCP handshake broken. Swift UI path has no durable audit (L6-SEC-001, P1).
- **Blocked honestly:** Brave search (no key), Shuttrr daemon down, Colab pairing absent, LM Studio OFF (no inference/VLM/embeddings executed), image/TTS/STT/music weights absent.

## Why conditional, in one paragraph
The security/architecture core is real and live-verified; the product around it has a stale-process API, a scope-filtered toolset whose "36" claim is false, unequal exposure (working search not in the app's toolset), and an unaudited UI execution path. GUI acceptance (32 screens, 12 recordings, model workloads) remains NOT VERIFIED solely because the screen stayed locked and LM Studio stayed off — both owner-actionable. Promote only after: API restart + providers-path fix + CAP-404 re-execution, and the unlocked GUI/model pass.

## Preservation
Deleted by QA: **nothing** (cleanup `rm` denied by permission layer; manifest + owner commands filed in 01/`manifests/`). Preserved: everything else, all G.1/G.2/G.3 historical security evidence included. Canonical DB byte-identical (`9734a341…`). No source, bundle, config, credential, or settings modified; no commit/push/install/restart/load performed.

## File map
01 baseline · 02 inventory · 03 MCP servers · 04 tool-by-tool · 05 plugins · 06 plugin actions · 07 models/routing · 08 web/research (+cricket) · 09 features · 10 Computer Use · 11 workflows A–H · 12 suites · 13 security · 14 errors · 15 broken/missing · 16 defects+fixes order · 17 matrix · 18 environment/limitations · raw_test_results/ · SHA256SUMS.txt

# Complete Product Acceptance — GUI Pass Addendum (2026-12-11, second session)

**Trigger:** owner unlocked the screen and authorized ("Yes, do the GUI pass") the Computer-Use tour + workflow operations deferred in the main audit.
**Candidate:** `AI Studio 1.7.0.app` build 2, PID 14997 (rebuilt 11:37 by owner, scratch-DB env intact). LM Studio server still OFF throughout (owner did not start it); QA did not start it.
**Method:** PID-targeted driver `/tmp/g2_gui.py` (CAND=14997), region captures (86,30,1180,763) filed in `screenshots/gui_pass/`. QA modified no source/bundle/DB/config/settings.

## Tour (step 2) — complete
All 31 named sidebar destinations + Settings captured and visually verified (00_overview through 29_settings): Overview, Live Models, Usage, Observability, Evaluation, Compute, Training, Experiments, Dataset, Workflows, Performance, Jobs, API Server, Image Studio, Chat, Video Studio, Developer, 3D Studio, Library, Voice Studio, Transcription, Music Studio, Audio Editor, Knowledge, Calculator, Model Library, Downloads, Runtimes, Integrations, Security, Settings. G2-UI-001 successor confirmed: Overview MLX/GGUF dot is grey/"0 Loaded" while LM off — honest status.

## Operated workflows (step 3, this session)
1. **Calculator Compute — PASS (UI-verified).** `17*23+9` evaluated in the real UI; result displayed (screenshot 31_calculator_compute_result). Engine on 127.0.0.1:17809; `/health` is not a route (JSON "unknown path") but the UI round-trip worked.
2. **Chat New chat + send — HONEST FAILURE (expected, LM off).** Typed "QA probe: which model is loaded and what tools can you use?" and sent via UI. Assistant card: "Failed — empty assistant response" with Retry / View job / Copy error / Model settings. Screenshot 32_chat_probe_failure.png. No fake success — correct behavior with no inference server.
3. **Chat error-card actions — PARTIAL.** "View job" click produced no navigation (screenshot 33_chat_viewjob_noop.png, pre/post identical); "Details" disclosure stayed collapsed after two precise clicks (Details label at 659,692). Recorded as minor UI responsiveness defects (P3), not blockers.
4. **Jobs detail-row selection — NOT SELECTABLE.** Two row-click attempts produced no selection/detail pane; resolved at top-of-sidebar row-count level earlier; not retried per plan.

## Not executed (unchanged blockers)
- Model loads / inference / vision / embeddings / TTS / STT / music generation: LM Studio OFF + weights absent; starting LM Studio is an owner action QA did not take. 27B load remains prohibited.
- Screen recordings: 0 captured (driver captures stills only; no recording claimed).
- Destructive/credentialed actions: none attempted.

## Status changes vs main audit
- GUI screens row: NOT VERIFIED → **tour captured (L4 visual) for 31+1 destinations**; workflow operations L4 for Calculator + Chat-failure path.
- Calculator row: PARTIALLY WORKING → **FULLY VERIFIED (UI)** for eval+compute.
- Chat inference row: unchanged BLOCKED — ENVIRONMENT (LM off).
- New minor defects: chat "View job" no-op; chat "Details" disclosure unresponsive to automation clicks (may be hit-test geometry; P3).

**Verdict unchanged: CONDITIONAL PASS — IMPORTANT LIMITATIONS REMAIN** (CAP-404 + L6-SEC-001 P1s stand; LM-off blocks inference/VLM legs).

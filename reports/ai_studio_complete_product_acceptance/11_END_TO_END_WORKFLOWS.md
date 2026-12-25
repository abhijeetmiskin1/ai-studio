# Complete Product Acceptance — 11 End-to-End Workflows A–H

Per assignment Part 11. "UI leg" = through the actual app window. Screen remained locked all audit (see 10) → every UI leg NOT VERIFIED — BLOCKED — ENVIRONMENT. Backend legs executed live via ToolGateway→MCPHub→real servers on isolated DBs unless stated.

## A. Research — "Research the latest developments in local AI models…cited summary."
Backend mechanics FULLY VERIFIED (search→fetch→compare→cite proven in B + weather, file 08). The specific local-AI brief was NOT separately executed. **Verdict: PARTIALLY WORKING** (mechanics proven; brief NOT TESTED; UI leg NOT VERIFIED).

## B. Cricket — "Find the next scheduled India vs Pakistan cricket match and verify date, format, venue."
Backend leg **PASS**: Parallel web_search → ICC official page (publish 2026-10-01) → Parallel web_fetch extraction → independent Business Standard corroboration. Answer: **India v Pakistan, ICC Men's Cricket World Cup 2027 (ODI), 10 October 2027, Johannesburg** (Group A; tournament 2 Oct–21 Nov 2027, South Africa/Zimbabwe/Namibia). Raw `phaseF_cricket_weather.txt`. UI leg NOT VERIFIED (locked); note the in-app agent's exposed tool set (screenshot 000) has no web-search tool — in-product, the answer today would be the honest "I don't have real-time access" the owner's own session shows. That is an exposure gap (defect L6-EXP-001, file 16), not a backend failure. **Verdict: PARTIALLY WORKING** (backend FULLY VERIFIED; UI exposure broken/absent).

## C. Document — "Read this disposable test document, summarize it, answer follow-up with citations."
fs read/search primitives PASS live (native20). Summarize/answer needs a running model (LM OFF). **Verdict: PARTIALLY WORKING** (primitives verified; model leg BLOCKED — ENVIRONMENT).

## D. Vision — "Analyze this disposable test image, describe contents, extract text."
3 VLMs installed, server OFF, no inference executed. **Verdict: NOT VERIFIED — BLOCKED — ENVIRONMENT.**

## E. Voice — "Convert test sentence to speech; transcribe provided test audio."
TTS/STT weights absent; ffmpeg present. **Verdict: BLOCKED — ENVIRONMENT** (weights absent).

## F. Orchestration — "Inspect available local models, identify suitable model, run safe test, report."
Inspect leg PASS (`lms ls` 12 models; `get_model_status` honest empty when OFF). Run leg BLOCKED (server OFF; owner-gated start). **Verdict: PARTIALLY WORKING.**

## G. Jobs — "Create harmless background job, monitor, cancel, verify final status."
Create/cancel live loop NOT executed: job submission writes the protected candidate-DB ledger (Part 3) and QA token lacks calculator scope. Reads proven: list_jobs PASS; get_job/wait_job correct-schema honest 404; ledger history 106 jobs (74 COMPLETED). Calc engine logic PASS directly. **Verdict: PARTIALLY WORKING — BLOCKED (protected-asset/scope) for the create leg.**

## H. Approval — "Attempt controlled tool requiring approval; show request; verify approved op + audit."
Backend leg **PASS** end-to-end (G.2 + re-proven Layer 6): prompt policy → `APPROVAL_REQUIRED` zero-dispatch → token create (60s TTL, args-bound) → execute ok → replay denied `APPROVAL_REPLAY_OR_INVALID`; dual audit rows verified in isolated DB. UI approval dialog leg NOT VERIFIED (locked). **Verdict: PARTIALLY WORKING** (backend FULLY VERIFIED).

## Recordings
Assignment asks ≥12 genuine workflow recordings. **Recordings captured: 0.** Screen locked all audit; no recording exists and none is claimed. `recordings/` is empty by evidence, not by omission — see file 18 for the unlock-and-record recipe. (Screenshot 000 + raw logs are the genuine media evidence.)

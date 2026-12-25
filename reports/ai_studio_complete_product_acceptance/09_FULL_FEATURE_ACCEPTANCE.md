# Complete Product Acceptance — 09 Full Feature Acceptance (backend + honest UI gaps)

UI legs for every row below: **NOT VERIFIED — BLOCKED — ENVIRONMENT** (screen locked entire audit; only screenshot 000). Backend evidence executed live on isolated DBs / read-only probes. Raw: `phaseG_backend_probe.txt`, `phaseC6_cap404_rerun.txt`, `native20_run.txt`, G.2 package (preserved, cited where reused).

## 9.1 Chat / agent
- Native chat loop: Swift queued-job path COMPLETED real owner session today (screenshot 000; candidate-DB chat jobs COMPLETED 05:17Z with embedded tool calls). QA execution: NOT RUN (LM OFF + locked).
- Agent runtime (`integrations/agent/runtime.py`): NOT directly exercised this audit; gateway path it sits on proven live (04). UI does **not** use this runtime — Swift `ChatRuntime` instead (see 13/16 architecture finding).
- Cancellation/retry/streaming through UI: NOT VERIFIED (locked).

## 9.2 MCP/plugin interface (backend)
- Discovery 78 tools/13 servers live; approval act required+enforced for new servers; error codes honest (04). UI catalogue/install clicks: NOT VERIFIED (locked; backend install guard + approval refusal proven).

## 9.3 Browser / computer automation
- Playwright MCP navigate/snapshot PASS live (08). Native browser session lifecycle PASS; navigate honestly unwired (PD-QA-002). Desktop/screenshot automation via app: NOT VERIFIED (locked).

## 9.4 Files / documents
- Native fs_read/search/write-path tools PASS (native20, isolated roots). Document summarize/export workflow (Workflow C): NOT TESTED as E2E (no model); fs primitives FULLY VERIFIED backend.

## 9.5 Image / vision
- Understanding: 3 VLMs present but server OFF → NOT VERIFIED this audit. Generation: weights absent → BLOCKED — ENVIRONMENT. (Historical jobs: image 8, image_edit 1, vision 2 in ledger.)

## 9.6 Speech / voice
- TTS/STT weights absent; ffmpeg present. No speech op executed → BLOCKED — ENVIRONMENT (Workflow E NOT VERIFIED).

## 9.7 RAG
- `scripts/rag.py`: chunking/ingest/query present; embeddings hard-call `127.0.0.1:1234/v1/embeddings` (nomic model present in LM Studio but server OFF). Candidate DB documents=0, chunks=0. Ingest→query→citation loop NOT executed → BLOCKED — ENVIRONMENT. Disposable-DB path exists (`AI_STUDIO_DB` honored by rag.py) for the owner-gated retry.

## 9.8 Jobs
- Lifecycle primitives live: `list_jobs` PASS; `get_job{id}`/`wait_job{id}` correct-schema executed → honest 404 not-found for nonexistent id (not a defect). Calculator job path: API forwards to calc service (`/api/calc`, scope `calculator:execute`); engine logic FULLY VERIFIED directly (`eval` ops: arithmetic, sqrt, exact big-int 2**100, honest division-by-zero CalcError). Live calc-service round-trip NOT executed (would write candidate-DB-adjacent state? No — calc is stateless; but token scope for QA token lacks calculator:execute → correctly 403-class; recorded NOT TESTED rather than escalating scopes).
- Creating a real job writes the protected candidate DB ledger → QA did not submit jobs (Part 3 protected assets). Workflow G classify: PARTIALLY WORKING (history + reads + cancel primitives proven; create/cancel live loop NOT TESTED — safety/protected-asset).

## 9.9 Developer
- terminal_run_readonly PASS + honest enum reject (native20). Codegen capability: NOT VERIFIED (needs model). Git inspection via native github tools PASS (5/5 live anonymous).

## 9.10 Security (summary; detail in 13)
- Approval lifecycle, rate limits, dual audit, redaction, scope filter: live-proven backend (04, G.3 suite 11/11 fresh). Swift-direct UI path bypasses durable audit — architecture finding (13/16).

## Error handling / recovery (observed honestly everywhere)
No fake `ok:true` found in any executed path this audit. Timeouts honest (colab 30s), 404s honest, missing-key honest, daemon-down honest. The one false-success class (in-app browser_navigate) was fixed in Layer 4 and re-verified honest.

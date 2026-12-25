# Phase K — 01 Baseline & Preservation

**Review:** AI Studio 1.7.0 — Phase K Independent Complete-Product Acceptance (§4 Phase A).
**Date/time (Phase A):** 2026-12-11, ~13:26–13:29 IST (reverified 13:38 and ~13:52 IST).
**Host:** `Abhijeets-MacBook-Pro.local`, macOS 26.3 (25D2125), arm64.
**Evidence root:** `reports/phase_k_independent_complete_product_review/` (new; nothing overwritten).

## Repository state (read-only inspection)

| Item | Value |
|---|---|
| Repo | `/Users/abhijeetmiskin/AppData/Ai studio` |
| Branch | `main` |
| HEAD | `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (matches assignment expectation) |
| Working tree | 109 status entries; 41 tracked files changed vs HEAD (+4,893 / −716) — pre-existing owner/agent work, present before this review |
| QA modifications to tracked files | **none** (verified: this review writes only under its new evidence directory and `/tmp` temp DBs) |

Recent commits (context): `df11261` (3 UI defects), `3afc817` (MCPRegistry rollback + v1.5.35 manifest), `351f236`, `d4eb343` (BUG-0001..0018 remediation), `738b4c2` (Evaluation Run Inspector).

## Running application identity

| Item | Verified value |
|---|---|
| Bundle | `native/AIStudio/build/AI Studio 1.7.0.app` |
| Bundle ID | `com.abhijeet.aistudio.native` |
| Version / build | 1.7.0 / 2 (Info.plist) |
| Architecture | arm64 |
| Signature | `codesign --verify --deep --strict` rc=0 |
| Process | PID **14997**, started Fri Dec 11 11:37:39 2026 (owner launch); `comm` = running bundle exe path |
| Exe SHA-256 (fresh) | `710f2322f3522d7ef7d92b0c8a70a28d5011e4814a083aea504ce3d9a71e68a4` |
| Process↔bundle | MATCH — `ps` comm resolves inside the running bundle |
| Env posture | `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB` both set (names only; values point at `/tmp/aistudio_live_scratch.db`) — scratch-DB posture |
| Latest sample | etime 02:11:34, %CPU 16.1, RSS 178,256 KB |

Note: the exe hash differs from the Layer-6 main-audit capture (PID 85328, `f8b4242a…`) because the owner rebuilt the bundle at 11:37 on 2026-12-11 (same version/build). Phase K treats the current binary as the candidate and does not conflate it with earlier captures.

Frozen bundle check: `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` exe SHA-256 reverified `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109` (bundle dir mtime Dec 10 21:30) — untouched.

## Companion processes & ports (fresh `lsof` / `ps`)

| PID | Identity | Port | Notes |
|---|---|---|---|
| 14997 | AIStudio (candidate app) | — | see above |
| 14998 | Xcode Python 3.9 companion | — | app companion |
| 1166 | `candidate/scripts/studio_api.py` (Dec 8 start) | 127.0.0.1:17802 LISTEN | candidate ledger DB; predates v1 router source (see file 10) |
| 30547 | main-tree `scripts/studio_api.py` (Dec 10) | 127.0.0.1:17801 LISTEN | canonical DB; `/healthz` includes `"api_version": "v1"` |
| 1102 | candidate calc service (Dec 8) | 127.0.0.1:17809 LISTEN | calculator engine |
| 28667 | main-tree `scripts/calc_service.py` | — (no LISTEN on checked ports) | second calc process exists (observation, file 13) |
| 1239 | compute fabric service (Dec 8) | 127.0.0.1:17810 LISTEN | |
| 91964 | jarvis companion | :8766 | unrelated user process; not touched |
| 96660 | LM utils node | — | metadata only |

No listener on :1234 (LM Studio), :17817 (managed gateway), :8001 (ACE-Step), :8484. Matches the app's own API Server screen exactly (file 11, `pk_14_api_server.png`).

## Databases (all opened `mode=ro` for inspection; file hashes computed read-only)

| Database | user_version | Tables | Jobs | SHA-256 / notes |
|---|---|---|---|---|
| Canonical `registry/studio.db` | 16 | 46 (incl. FTS + sqlite_sequence) | 337 | `9734a3411333a6cffc9038c19bc55c8ec8ffc8ec8df7cd1836f9954a086c1330a3b6dca`, size 1,409,024 B; `quick_check=ok`. Byte-identical before/after every Phase K probe and after the full regression runner (`DB_PRESERVED: True`). |
| Candidate `candidate/registry/studio.db` | 0 | 19 | 112 | API job ledger only; **no** `mcp_servers`/`studio_plugins` tables. |
| Scratch `/tmp/aistudio_live_scratch.db` | 16 | 27 | — (no jobs table) | App's live registry posture; audit tables 0 rows; `studio_plugin_credentials` 0 rows (presence only — see file 10). |

Project `CLAUDE.md` independent-QA rule expects `user_version=16, integrity_check=ok` for canonical — confirmed; its "41 tables" figure is superseded by the current 46 (FTS shadow tables included in the count).

## Host / capture environment

- Screen: **UNLOCKED** (`"IOConsoleLocked" = No`; `screencapture` rc=0, 2360×1526 Retina frames). Supersedes the Layer-6 main-audit "locked throughout" state; Phase K GUI evidence is fresh PID-14997 capture (§11).
- Capture driver: `/tmp/g2_gui.py` (PID-targeted, `CAND=14997`), region `-R86,30,1180,763`, unlink-then-fresh-mtime+rc0+size>50K acceptance (stale-file lesson from Layer 6 applied). OCR helper `/tmp/ocr_head` is a compiled Mach-O binary (86,504 B); system `tesseract` absent from PATH.
- LM Studio: server **OFF** (`lms status` → "Server: OFF"; no :1234 listener). `lms ls` → 12 models, 88.71 GB (11 LLM/VLM + 1 embedding); fresh output shows **no loaded marker** on any row. Inference leg is therefore BLOCKED-BY-ENVIRONMENT for this review (file 10/17); no load was attempted (forbidden).
- Git MCP server: `CONNECTION_CLOSED` (connection failure, not a capability finding). GitHub plugin MCP: 400 auth-header error (connection failure). Phase K does not depend on either; neither was retried into a capability claim.

## Preservation statement (Phase A)

Protected assets inventoried and left untouched: canonical + candidate DBs, all bundles (incl. frozen F.2 and `/Applications` install), Keychain/credentials (presence counts only; no values read into reports), models/weights, source, Git history, prior evidence (Layer 6 package + G.1/G.2/G.3), user settings. This review creates files **only** under `reports/phase_k_independent_complete_product_review/` (plus transient `/tmp` temp DBs deleted by their owners — the suites' own `TemporaryDirectory`). No service was started/stopped/restarted; no model loaded/unloaded; no mutating UI action performed (navigation + selection attempts only).

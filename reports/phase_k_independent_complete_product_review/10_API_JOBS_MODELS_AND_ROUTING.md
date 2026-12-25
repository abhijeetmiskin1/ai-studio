# Phase K — 10 API, Jobs, Models & Routing (§10 Phase G)

All HTTP probes read-only, authenticated (token value never printed; length only). Raw: `raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt`.

## API identity & version skew (PK-CAP-404 root cause)

| Process | Tree | Port | Started | DB | `/healthz` |
|---|---|---|---|---|---|
| PID 1166 | `candidate/scripts/studio_api.py` | 127.0.0.1:17802 LISTEN (fresh lsof) | Dec 8 22:08 | candidate ledger (112 jobs) | 200 `{ok,worker,lock}` — **no `api_version`** |
| PID 30547 | main `scripts/studio_api.py` | 127.0.0.1:17801 LISTEN | Dec 10 | canonical (337 jobs) | includes `"api_version":"v1"` |

Current source mtimes: `studio_api.py` Dec 10 12:06, candidate `studio_mcp.py` Dec 10 22:25. **Mechanism proven:** running PID 1166 predates the v1 router in source — live 404 body is `{"ok":false,"error":"unknown path"}` (legacy catch-all) whereas current source would emit `"unknown v1 path"` (`scripts/studio_api.py:571,1035`). Files `scripts/studio_api.py` ≡ `candidate/scripts/studio_api.py` (byte-identical) — one source, two processes, different ages.

**Fresh authenticated results (:17802):** legacy `/api/whoami|status|capabilities|models` → 200. `/api/v1/models`, `/api/v1/providers`, `/api/v1/models/providers`, `/api/v1/devices`, `/api/v1/requests`, `/api/v1/models/nonexistent-id` → **404**. **Permanent bug (independent of restart):** candidate calls `GET /api/v1/providers` (`integrations/mcp/candidate/studio_mcp.py:395,457`; main-tree mirror `:324,386`) but handler is `/api/v1/models/providers` (`integrations/platform/v1_routes.py:100`). Restart alone cannot fix that line. **Restart = OWNER ACTION** (§2 forbids QA restart).

**DB-resolution divergence (PK-OBS-001):** `studio_api.py:42-44` resolves DB/token from `AI_STUDIO_ROOT` — `STUDIO_REGISTRY_DB`/`AI_STUDIO_DB` do **not** redirect it. Hence app scratch posture ≠ API ledger. (Correction of record: an earlier session inference "Jobs reads the canonical ledger" was **wrong** and is withdrawn; proof below.)

## Jobs — ledger proven

- Chain: `JobsView.swift:22` badge `filtered.count` ← `AppState.jobs` ← `APIClient.jobs(limit:80)` (param **dead/unused**, `APIClient.swift:119-122`) ← `GET api/jobs` ← server `LIMIT 50` (`studio_api.py:668,671`).
- Live: `GET /api/jobs` → 200, **50 rows**, top `59e591590c8b` (2026-12-11T07:58:38Z, model_load lfm3-1.7b COMPLETED). Candidate DB total **112**; canonical total 337 with different latest (`28c72023d583`, Dec 10). **Badge "50 jobs" = server LIMIT, not a total** (PK-UI-002).
- Detail: `GET /api/jobs/59e591590c8b` → **200** `{job, events[2]}` (handler `studio_api.py:698`; wait `:676`, cancel `:1129`). **Backend contract works on the Dec-8 process for legacy routes.** UI row-selection produced no detail pane (`pk_10`, coordinate-caveated) → residual defect locus is UI selection handling (PK-UI-001 narrowed; not an endpoint defect).
- States observed in UI rows: COMPLETED/FAILED model_load + chat; honest failure rows present. No job created by QA (forbidden).

## Usage — ledger proven

Chain: `UsageView.load()` (:453) → `UsageModels.swift:219-255` → `studio_api` `usage_read()` (`:1193`) over `usage_events` in the **candidate** DB (AI_STUDIO_ROOT=candidate tree for PID 1166).

- Live `GET /api/usage/summary?from=2026-12-05&to=2026-12-12` → 200: requests **43**, completed 25, failed 10, cancelled 8, tokens in 4934 / out 616 / reasoning 1592 / total 7142, infer 4,333,000 ms, queue 3,529,000 ms, avg_tps 13.71, p50 6000 ms, p95 507000 ms, top_model `lfm3-1.7b`, top_client `local` — **matches screen pk_16 exactly** (43, 58%, 7.1k, P50 6.00 s, P95 8.4 min, 13.7 tok/s, 1h12m/58m49s).
- `/api/usage/coverage` → events 56 (= candidate `usage_events` total), 2026-12-02 → 2026-12-11.
- Candidate Dec5–11 window = 43 (25C/10F/8X); canonical same window = 10 (all COMPLETED). **Screen reads candidate.** Honest microcopy present: "Port 1234 calls made directly to LM Studio are not seen by this ledger" (`UsageView.swift:405`). Minor contract note: Swift requests events `limit=500`, server clamps 200 (PK-OBS-002, P4).

## Models & routing

- `lms status` → **Server OFF** (fresh); no `:1234` listener; `lms ls` = **12 models / 88.71 GB** (11 LLM/VLM + 1 embedding: gemma-4-12b-heretic, holo2-4b, inkling-2-mini, lfm3-1.7b, mist-8b, qwen3.5-9b-heretic, qwen3.8-27b ×2, qwen3.8-9b-distill ×2, ternary-bonsai-2.5-27b, text-embedding-nomic-text-v1.5). **Fresh `lms ls` shows no loaded marker on any row** — any earlier "✓ LOADED" observation is superseded; server-OFF governs. Inference/chat/vision/embeddings: **BLOCKED BY ENVIRONMENT**. Chat backend hard-wired `HTTPConnection(HOST,1234)` (`studio_api.py:160`).
- Counts disagree by surface (PK-UI-004): Live Models card "19/19 total installed" + list header "Available 12"; Model Library "19 models"; Evaluation "REGISTRY MODELS 16" (`MODEL_REGISTRY.json`), "LIVE LOCAL MODELS 0"; Downloads "11 cached" (HF cache: 10 COMPLETE incl. mflux×2/ACE-Step×3/Kokoro/Qwen3-TTS/Whisper + Tongyi-MAI INCOMPLETE). Cache presence ≠ executed capability. DB `models` table = 0 rows in canonical+candidate.
- Routing (`POST /api/v1/models/route`): 404 on running API → **BROKEN** under PK-CAP-404. Settings screen displayed defaults (`qwen3.8-9b-distill` chat/coding, `gemma-4-12b-it-heretic` vision, `z-image-turbo` image — pk_35) are *displayed preferences*, not proof of routability or executability (cf. Tongyi-MAI INCOMPLETE cache row).

## Credential presence (names/counts only)

No `credentials`/`permissions` tables exist in any DB. Real tables: canonical `studio_plugin_credentials` 0 rows, `studio_plugin_permissions` 13, install-history 15, `api_clients` 8, `approvals` 0; scratch credentials 0, permissions 17, history 12; candidate: plugin tables ABSENT, `api_clients` 3, `approvals` 0. (Earlier loose phrasings corrected here and in file 01.)

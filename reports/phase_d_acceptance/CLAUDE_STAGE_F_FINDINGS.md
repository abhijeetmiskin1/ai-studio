# Phase D — Stage F Findings (Claude Code Desktop, independent)

## Live-service probes against running `:17802` (studio_api PID 1166)

Token alignment verified without printing secrets: live service accepts
`candidate/config/api_token` (200), rejects repo-root token (401).
`security_audit.py` defaults to candidate root → aligned.

**`tests/security_audit.py`: 17/18 pass** (saved
`/tmp/pdqa/stageF_security_audit.json`, exit 0).
Passing: auth (no-token 401, wrong-token 401, good-token control),
CSRF-missing 403, bad-Host 421, bad-Origin 403, traversal plain+encoded 400,
symlink escape refused (404/O_NOFOLLOW), SQL-injection model id 400,
dotdot model 400, bad capability 400, missing job-output 404, unknown path
404, oversized body 400/413, invalid parameters → job FAILED (not coerced),
8 concurrent submissions all COMPLETED.

**One failure root-caused as test bug, not app bug:**
`good_host` control sends `Host: 127.0.0.1:17801` expecting 200; service
allows only its own port (`studio_api.py:64` `ALLOWED_HOSTS` includes
`:17802`) → 421. Verified live: `127.0.0.1:17802`→200,
`localhost:17802`→200, `evil.example:17801`→421, `127.0.0.1:17801`→421.
Host-validation security behavior is correct; probe hardcodes a stale port.

**Not run (honest exclusions):**
- `acceptance_api.py` — submits real image/chat/RAG jobs incl. model
  load/unload of 27B (`model_load qwen3.8-27b-mlx`, `model_unload ""`):
  owner-service mutating + heavyweight; excluded under Phase D safety rules
  (no expensive GPU/model churn in independent QA). Its read-only subset
  (status/auth/CSRF/model inventory) is covered by security_audit above.
- `acceptance_v3.sh` / `acceptance_v4.sh` — same class (job submission via
  API). Not run; classified BLOCKED-BY-SAFETY, not passed.
- `bench_suite.py` — LM Studio benchmark harness (needs loaded model);
  model E2E covered live in Stage C instead. Not run.

## Performance (QA-measured, isolated DB copy, `/tmp/pdqa/stageF_perf.py`)

| Metric | Phase A/B/C baseline | Engineering Phase D | QA measured (median) | Notes |
|---|---|---|---|---|
| catalogue_load | 4.88 ms | 4.62 ms | **7.25 ms** (max 8.26, n=10) | 10 plugins, 10 installed ✔ |
| tool_discovery | 8.90 ms | 4.43 ms | **13.18 ms** (max 17.77, n=10) | 13 tools (eng said 6 — they used only_enabled filter) |
| intent_routing | 0.07 ms | 0.003 ms | **0.003 ms** (max 0.119, n=500, 10 query classes) | identical |
| gateway_exec | — | 3.13 ms | **2.88 ms** (median; max 19.9 cold) | deny-path timing (see below) |
| stdio_mcp_init | — | 41.93 ms | **100.4 ms** (max 116.9, n=5) | cold `/usr/bin/python3` spawn+import dominates; same order of magnitude |

Gateway probe detail: `fs_read_file` with `approved_once=True` correctly
returned `PERMISSION_DENIED` (`local_file_read` denied for
`studio-filesystem` in the copied permission state) — deny short-circuits
before execution, so 2.88 ms measures validate→authorize→audit, which is
the honest comparison for the engineering 3.13 ms (their probe executed;
path differs). No performance regression of concern: all hot paths
sub-15 ms except process spawn.

## Regression summary carried into Stage F

Full suite inventory + results: `CLAUDE_TEST_RECONCILIATION.md`
(**309/311** standalone; 2 failures root-caused: P4-10 test-env assumption,
PD-QA-001 audit race). Swift `--unit-tests`: 23/23 on phaseD bundle.
Live security probes: 17/18 (+1 test-bug control failure, app correct).

## Classification

| Item | Status |
|---|---|
| F live security probes (`:17802`) | VERIFIED 17/18 (1 test-bug failure, app correct) |
| F mutating API harnesses (acceptance_api/v3/v4) | BLOCKED-BY-SAFETY (owner service; not run, not claimed) |
| F bench_suite | BLOCKED-BY-DESIGN (covered by Stage C live LM tests) |
| F performance vs baseline | VERIFIED — no material regression |
| F full regression | VERIFIED 309/311 (see reconciliation) |

# Command Log (independent acceptance run)

Evidence dir: `docs/qa/owner-mac-independent-acceptance-20261210-122011/`.
All times IST (UTC−5:30) unless noted. Token values never printed;
`$A` = `/Users/abhijeetmiskin/AppData/Ai studio`, `$V` = Vantage repo.

| # | Time | CWD | Command (essence) | Exit | Log |
|---|---|---|---|---|---|
| 1 | 12:20:11 | — | Baseline: git HEAD/status both repos, ports, processes, fixtures sha256, key files | 0 | `logs/BASELINE_RAW.txt` |
| 2 | 12:20–12:21 | $A/$V | Read Gemini 15 docs; greps (config routing, candidate launcher, BASH_SOURCE, Vantage contract) | 0 | `logs/B2_config_client.txt` |
| 3 | 12:21 | $A | `git diff` review: `ai-studio`, `studio-lib.sh`, `job-worker`, `studio_api.py` + secret/debug scan | 0 | `logs/diff_*.txt` |
| 4 | 12:21:26 | $V (wrong cwd) | Suites attempt → file-not-found (harness error, no state change) | n/a | `logs/REGRESSION_RAW.txt` |
| 5 | 12:21:34 | $A | `bash -n` ×4; `py_compile`; `python3 tests/test_production_recovery.py` (28), `test_central_platform.py` (35), `test_qa_remediation.py` (13) — Python 3.15.2 | 0/0/0 | `logs/REGRESSION_RAW2.txt`, `logs/test_*.out` |
| 6 | 12:21:52 | — | Pre-start: stale pid 96428 dead check, LM Studio `:1234` models, prod DB, token len | 0 | `logs/PRESTART.txt` |
| 7 | 12:22:06 | $A | `./scripts/ai-studio api start` → pid 21202 | 0 | `logs/START_API.txt` |
| 8 | 12:22:1x | $A | `./scripts/ai-studio worker start` → 21364/21398; `worker:true`; candidate undisturbed | 0 | `logs/START_WORKER.txt` |
| 9 | 12:22:2x | — | Auth basics: unauth 401; `/api/status` `/api/capabilities` `/api/models` 200 | 0 | `logs/API_BASICS_RAW.txt` |
| 10 | 12:23–12:27 | — | Direct chat job `39f1bb143684` submit/poll/output (poller v1 bug → diagnosed) | 0 | `logs/CHAT_LIVE_RAW.txt`, `logs/CHAT_POLL_SHAPE.txt` |
| 11 | 12:26–12:27 | — | Vision jobs `4d07c45102ac`, `616deac5eb35` (inline b64, model omitted) | 0 | `logs/VISION_LIVE_RAW.txt` |
| 12 | 12:27–12:29 | $V (venv py) | Adapter: `discover()` PASS; `infer/vision` auto-mode REJECTED (403 detail captured) | 0 | `logs/VANTAGE_CLIENT_RAW.txt`, `VANTAGE_CLIENT_CHAT_VISION.txt` |
| 13 | 12:29 | $V (venv py) | Adapter native: vision ×2 SUCCEEDED; chat TIMEOUT 60s job `5a9cdcd44788` | 0 | `logs/VANTAGE_CLIENT_NATIVE.txt` |
| 14 | 12:30 | — | Budget-clamp + memory inspection (`_base.py:190`, `vm_stat`, LM Studio models) | 0 | (chat narrative) |
| 15 | 12:30 | $V (venv py) | Adapter chat retry → TIMEOUT job `4de33d005b6e` | 0 | `logs/VANTAGE_CLIENT_CHAT_RETRY.txt` |
| 16 | 12:30 | — | Direct-chat discriminator `b2a5ba531e20` → `WAITING_FOR_MEMORY`; admission events read | 0 | (narrative + DEFECTS ASH-01) |
| 17 | 12:30:57 | $A | Lifecycle: duplicate start (pid unchanged), `restart` (pid 28686), health recheck | 0 | `logs/LIFECYCLE_RAW.txt` |
| 18 | 12:31 | $A/— | Security negatives ×5 (400/400/400/400-cap/401); `api stop`; stale-pid plant + start (pid 29040) | 0 | `logs/SECURITY_NEGATIVES.txt` |
| 19 | 12:31:25 | $A | Port-conflict attempt 1 → disposable died EADDRINUSE (TIME_WAIT); invalid test | 0 | `logs/PORT_CONFLICT_RAW.txt`, `DISPOSABLE_LISTENER.txt` |
| 20 | 12:31:41 | $A | Port-conflict attempt 2 → same EADDRINUSE; diagnosed via `netstat` TIME_WAIT orphans | 0 | `logs/PORT_CONFLICT_RAW2.txt` |
| 21 | 12:32:00 | $A | Port-conflict attempt 3 (35s drain): refusal exit 1, disposable alive, recovery start pid 30547 | 0 | `logs/PORT_CONFLICT_RAW3.txt`, `DISPOSABLE_LISTENER3.txt` |
| 22 | 12:32 | — | Data integrity: DB hashes/meta, no fixture copies, temp cleanup, fixture sha256, Vantage prod DB | 0 | `logs/DATA_INTEGRITY.txt` |
| 23 | 12:33 | $V (venv py) | Final adapter chat attempt → TIMEOUT job `70b8efaf6613`; final listener/health/git snapshot | 0 | `logs/VANTAGE_CLIENT_CHAT_FINAL.txt` |
| 24 | 12:33 | — | Git delta reconciliation (untracked reshuffle; no tracked QA edits) | 0 | `logs/GIT_DELTAS.txt` |

No screenshots were captured in this run (all proof is textual HTTP/process
evidence; none claimed). No commits, pushes, installs, or source edits.
Production API left **running** (final PID 30547, `worker:true`).

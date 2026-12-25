# Lifecycle Acceptance

Raw: `logs/LIFECYCLE_RAW.txt`, `logs/PORT_CONFLICT_RAW.txt` (invalid attempt,
diagnosed), `logs/PORT_CONFLICT_RAW2.txt` (TIME_WAIT diagnosis),
`logs/PORT_CONFLICT_RAW3.txt` (valid run).

| Subtest | Procedure | Result |
|---|---|---|
| Startup from stopped | `./scripts/ai-studio api start` on free `:17801` | **PASS** — pid 21202, `/healthz` ok, loopback listener |
| Idempotent duplicate start | start again while running | **PASS** — `"API already running (pid 21202)"`, exit 0, pidfile unchanged, exactly 1 listener row |
| Stop | `./scripts/ai-studio api stop` | **PASS** — identity-verified kill, bounded wait, port freed, `api.pid` removed |
| Restart | `./scripts/ai-studio restart` | **PASS** — clean stop+start (new pid 28686), worker+control worker up, `worker:true`, LM Studio left running |
| Stale PID recovery | planted dead pid `96428` in `api.pid`, then start | **PASS** — stale file discarded, API started (pid 29040), health ok |
| Port conflict | disposable QA listener (own PID 30368) bound `:17801`, then `api start` | **PASS** — exit 1 with explicit refusal naming the holder; disposable listener **not killed** (verified alive); recovery start after releasing port succeeded |
| PID-reuse safety | code inspection (`_pid_matches_cmd` requires `studio_api.py` in cmdline) | **PASS** by inspection + stale/recycled test above (unit suite also covers) |

## Test-harness anomalies (diagnosed, not product defects)

- First two port-conflict attempts were invalid: the disposable listener
  itself died with `Errno 48 Address already in use` because orphaned
  `TIME_WAIT` sockets from just-stopped APIs (owner :29307/:29635, visible in
  `netstat`) block a bind without `SO_REUSEADDR`, while `lsof … :sTCP:LISTEN`
  shows the port free. After a 35s drain + `SO_REUSEADDR` disposable, the
  refusal path executed exactly as designed. Lesson recorded in `DEFECTS.md`
  notes / PLI: "port free in lsof ≠ bindable without reuse".

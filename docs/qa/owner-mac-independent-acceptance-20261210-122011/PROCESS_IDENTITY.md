# Process Identity

Snapshots: `logs/BASELINE_RAW.txt` (before), `logs/START_WORKER.txt`,
`logs/LIFECYCLE_RAW.txt`, `logs/PORT_CONFLICT_RAW3.txt` (during/after).

| Port | Before | After startup | Owner process |
|---|---|---|---|
| 17801 | *(none)* | PID 21202 → 28686 → 29307 → 29635 → **30547** | `studio_api.py` (production, `Python -I …/scripts/studio_api.py`, PPID 1) |
| 17802 | PID 1166 | PID 1166 (unchanged) | candidate `studio_api.py` |
| 17809 | PID 1102 | PID 1102 (unchanged) | candidate calc |
| 17810 | PID 1239 | PID 1239 (unchanged) | candidate compute fabric |
| 1234 | PID 4131 | PID 4131 (unchanged) | LM Studio |
| 17806 | *(none)* | calc after `restart` | production calc (started by launcher restart) |

- Exactly **one** production API listener at every check (listener-row count = 1 after duplicate-start attempt).
- Worker processes: production `job-worker` PIDs 21364/21398 (then 28694/28721 after restart); candidate worker 21429 untouched.
- No process was killed by QA except: the documented launcher's own
  stop/restart of its identified PIDs, and QA's own disposable port-conflict
  listener (PID 30368, self-terminated). No unrelated listener was harmed —
  the port-conflict test proved the launcher refuses rather than kills.

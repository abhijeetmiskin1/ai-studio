# Production Startup — Live Evidence

Raw: `logs/START_API.txt`, `logs/START_WORKER.txt`, `logs/PRESTART.txt`.

## Command sequence (2026-12-10, owner Mac, unsandboxed)

1. Pre-start: `:17801` free; stale `api.pid=96428` dead; LM Studio `:1234` up
   with both default models loaded; prod DB present.
2. `(cd "Ai studio" && ./scripts/ai-studio api start)` → exit 0,
   `"API started -> http://127.0.0.1:17801 (pid 21202)"` (bounded `/healthz` readiness passed inside the launcher).
3. `./scripts/ai-studio worker start` → `"worker started (pid 21364)"`,
   `"control worker started (pid 21398)"`. Note: API-only start leaves
   `worker:false`; the documented full `./scripts/ai-studio start` starts
   both (as `restart` later demonstrated).
4. `GET /healthz` → `200 {"ok": true, "worker": true, "lock": "free", "api_version": "v1"}` (1.5ms).
5. `./scripts/ai-studio status` → API running pid 21202, queue
   `{COMPLETED:272, FAILED:23, CANCELLED:27, INTERRUPTED:5}` (historical prod queue intact).

## Listener & identity

- `lsof :17801` → `Python 21202 … TCP 127.0.0.1:17801 (LISTEN)` — **loopback only**, exactly one listener.
- `ps -o pid,ppid,command -p 21202` → PPID 1 (launchd, via nohup), cmdline
  `…/Python -I …/scripts/studio_api.py` — correct process owns the port.
- Candidate (`:17802` PID 1166, `:17809` PID 1102, `:17810` PID 1239) undisturbed throughout.

Subsequent lifecycle restarts produced PIDs 28686 → 29307 → 29635 → 30547;
final state at package close: **PID 30547 listening on `127.0.0.1:17801`,
`worker:true`**. The production API was left **running** intentionally (it
is the owner's production service; Gate 3 needs it).

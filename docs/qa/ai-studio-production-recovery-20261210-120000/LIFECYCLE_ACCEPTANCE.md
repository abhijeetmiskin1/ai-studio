# Service Lifecycle Acceptance (Duplicate Start, Stop, Restart)

**Status:** `NOT RUN (AWAITING CLAUDE CODE DESKTOP OWNER-MAC EXECUTION)`

## Unit-Tested Guarantees (Part A)

Verified in `tests/test_production_recovery.py`:
- Duplicate start returns exit `0` idempotently without spawning a second `studio_api.py`.
- Port conflict with an unrelated process returns exit `1` and never kills the unrelated PID.
- `cmd_api_stop` verifies PID identity before signaling, waits cleanly for exit, and clears stale/recycled PID files without harming unrelated processes.

## Part C4 Live Lifecycle Procedure (For Claude Code Desktop)

From `/Users/abhijeetmiskin/AppData/Ai studio`:
1. Record `logs/run/api.pid`, run `./scripts/ai-studio api start` a second time, and confirm it reports `"API already running"` and leaves the PID unchanged.
2. Run `./scripts/ai-studio restart` and confirm clean stop + restart without port-bind errors.
3. Run `./scripts/ai-studio status` and `lsof -nP -iTCP:17801 -sTCP:LISTEN` and verify a single `studio_api.py` listens on `127.0.0.1:17801` and `GET /healthz` returns `{"ok": true, "worker": true, ...}` while LM Studio (`:1234`) remains running.

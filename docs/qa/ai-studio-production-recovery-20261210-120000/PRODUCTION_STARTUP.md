# Production Startup Verification

**Status:** NOT RUN (AWAITING CLAUDE CODE DESKTOP OWNER-MAC EXECUTION)

Gemini's sandbox restricts loopback TCP binding and process inspection, so live startup on port 17801 could not be executed in Part A. Unit and syntax checks in `tests/test_production_recovery.py` passed.

## Part B Checklist (Claude Code Desktop)
1. Start the production stack from `/Users/abhijeetmiskin/AppData/Ai studio` via `./scripts/ai-studio start`.
2. Confirm `./scripts/ai-studio status` reports API running on port 17801 and worker running.
3. Confirm the port 17801 listener is bound strictly to loopback `127.0.0.1` and owned by `studio_api.py`.
4. Confirm `/healthz` returns HTTP 200 with `ok: true` and `worker: true`.
5. Confirm candidate services (`17802`, `17809`, `17810`) remain undisturbed.

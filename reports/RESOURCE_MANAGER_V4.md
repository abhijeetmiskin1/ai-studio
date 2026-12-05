# Resource Manager V4

V3 introduced leases, backoff and telemetry. V4 closes the remaining ownership
edge cases and adds a scheduler-aware gateway.

## 1. Edge cases and what changed

| Case | Behaviour |
|---|---|
| External client uses a model the studio also loaded | Protected: unload requires no active lease, no use within 30 s, **and** a `model_usage` row. Unknown loaded models are never unloaded. |
| External inference starts between admission and unload | `unload_recheck()` re-validates, sleeps 200 ms, re-validates again; a failure aborts the unload and logs `unload_recheck_failed`. |
| Lease renewal fails mid-inference | The worker checks `renewed` count; on 0 it re-acquires the lease and logs `lease_reacquired`. |
| Worker crashes with a model loaded | Lease expires by TTL; lock is reclaimed by pid/age; jobs become `INTERRUPTED`. The model stays loaded — the studio does not auto-unload on start. |
| Two manager processes | `worker.singleton` (mkdir + pid) makes the second worker exit immediately. Verified. |
| Cancel during model loading | The child (`lms load`) is SIGTERM'd then SIGKILL'd; state `CANCELLED`; lock released; no stale lease. |
| User unloads a leased model manually | The lease remains until TTL; the next job re-loads via JIT. Nothing crashes; the lease is informational, not a lock on LM Studio. |
| Model already resident | **New**: admission is skipped when no new model memory is needed (the lock and lease still apply). This removed a class of spurious `WAITING_FOR_MEMORY`. |
| Music server already resident | **New**: a music job uses a 1.5 GB incremental estimate instead of 9 GB. |

## 2. Unload policy

`config/studio.json: unload_policy` — `grace` (default) or `never`.
`never` disables all studio-initiated unloads. Models loaded by other apps are
never in `model_usage`, so they are never candidates.

Honest limit: `model_usage` cannot prove exclusive ownership. If another app
shares the same model id, the studio may unload it after the grace window. Set
`unload_policy: never` if you share model ids with other apps.

## 3. Managed gateway (opt-in)

`scripts/gateway.py`, `127.0.0.1:17807`, `POST /v1/chat/completions`.

Flow: bearer auth → model-id validation → admission (skipped if loaded) → atomic
DB lock (`gw_lock`) → job row + lease → stream from 1234 → release lease and lock
in `finally` → response body stored in `gw_output`.

Verified: 401 unauthenticated; 429 with `Retry-After` after a 5 s bounded wait
when the lock is held; 200 + streamed chunks otherwise; job recorded as
`chat_gateway`; lease released.

It does **not** replace :1234. Clients that keep using :1234 remain outside
scheduling — documented, not hidden.

## 4. Telemetry

Unchanged from V3 and still surfaced: `free_pct`, `compressor_pct`,
`swap_growth_mb`, `pressure`, `top`, `admission_mb`, 60-sample history at
`/api/memory`. New in V4: `/api/status.services` reports calc, gateway and music
health so the UI disables what is not running.

## 5. Admission numbers used

| Capability | Estimate |
|---|---:|
| chat / benchmark | 6 000 MB |
| vision (Gemma 12B) | 8 500 MB |
| codegen | 6 500 MB |
| image / image_edit | 5 000 MB |
| music (server started) | 1 500 MB |
| music (server not started) | 9 000 MB |
| tts / stt | 3 000 / 2 500 MB |
| rag | 6 500 MB |
| 27B load | 21 500 MB |

Calibration still raises any estimate to 115 % of a measured peak for that model.

# Resource Manager V3

## 1. Model leases (ownership)

`model_leases(id, model, job_id, owner, acquired_at, renewed_at, expires_at, state, note)`

Rules:

- A `chat` or `benchmark` job acquires a lease on its model **before** dispatch
  (TTL 600 s) and renews it every 15 s while running.
- On completion or cancellation the lease is released; `model_usage.last_used_at`
  is stamped.
- **Unload is refused** while any of these hold:
  - an active (unexpired) lease exists for the model;
  - the model was used within `LEASE_GRACE_S` (default 30 s).
- Leases are swept: `state='expired'` once `expires_at<=now`. A crashed worker
  therefore releases ownership by time, not by luck.
- Models are never identified by name alone as "ours": ownership requires a
  `model_load`/`chat`/`benchmark` job or an entry in `model_usage`.

Verified: chat job → active lease visible in `/api/leases` → `model_unload`
deferred with reason → completes after grace. Stale TTL-1 s lease disappeared
from `/api/leases` and was swept.

## 2. Admission

```
headroom_mb  = free + inactive + speculative
admission_mb = total_mb * free_pct/100 - 3072
need         = est_mb + 512 (margin)
```

Admission requires `free_pct >= 10`, `est <= mode_target` (except POWER), and
`need <= admission_mb`. Failing any check defers the job instead of starting it.

Estimate sources, in order of priority:

1. measured peak for that model (`model_usage.peak_memory_mb`) × 1.15;
2. static per-model estimate (9B 7000, 12B 8500, 27B 21500, media 5000, audio
   3000, music 7000, rag 6500).

`free_pct` is macOS's own estimate. It is **not** treated as exact unified
memory; the 3 GB reserve and 512 MB margin are conservative offsets.

## 3. Deferral, backoff, give-up

```
attempts += 1
delay = min(attempts * 10, 120) seconds
next_attempt_at = now + delay
wait_reason = "<explainable text>"
```

At `attempts >= 40` the job becomes `FAILED` with
`gave up after N attempts: <reason>` and a receipt. No job waits forever.

Reasons are user-facing, e.g.:
- `system memory pressure (free 8%)`
- `estimate 21500MB exceeds balanced target 10240MB`
- `needs 5000MB + 512MB margin; admission 4300MB`
- `model qwen3.8-9b-distill is leased or used within 30s`

## 4. Telemetry

`logs/memory.json` (current) and `logs/memory_history.jsonl` (240 samples):

| Field | Meaning |
|---|---|
| `free_pct` | macOS free percentage |
| `compressor_pct` | share of RAM held compressed (~44–46 % observed) |
| `swap_used_mb`, `swap_growth_mb` | swap and delta since last sample |
| `headroom_mb`, `admission_mb`, `available_mb` | derived budgets |
| `pressure` | green / yellow / red |
| `recommendation` | actionable text shown in the UI |
| `top` | three largest processes |

`/api/memory` exposes current + 60 history points. The dashboard Home shows
pressure, recommendation, waiting jobs and active leases.

## 5. Lock

Unchanged and still correct: atomic `mkdir`, owner pid+age, 2 h staleness,
reclaim + `lock_reclaimed` event, release on every terminal path, released on
worker SIGINT/SIGTERM.

## 6. Unload policy

`model_unload` no longer runs `lms unload --all`:

1. list loaded models;
2. keep only those in `model_usage` (studio-owned);
3. skip any with an active lease or recent use → defer;
4. unload the rest individually.

External models (e.g. one loaded by another app on :1234) are never in
`model_usage`, so they are never unloaded.

## 7. Receipts

Every terminal job writes `outputs/receipts/<id>.json` with job id, capability,
model, runtime, output path, timestamps, peak memory, validation, status, error
and mode. `peak_memory_mb` is child RSS sampled each second; for chat it measures
the HTTP client, not the engine — engine memory is reported by LM Studio.

## 8. Known limits

- Port 1234 remains a scheduling bypass for external clients (documented).
- One worker ⇒ serialised execution by design.
- Static estimates plus peak calibration only; no learned model.
- `peak_memory_mb` under-reports engine allocation for chat.

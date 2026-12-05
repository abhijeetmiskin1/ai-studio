# Resource Manager

## 1. Job states

```
QUEUED ──► WAITING_FOR_MEMORY ──► LOADING ──► RUNNING ──► VALIDATING ──► COMPLETED
   │                │                 │           │            │
   │                │                 │           ├─► CANCELLING ─► CANCELLED
   │                │                 │           └─► (pressure) ─► CANCELLED
   │                │                 └─► FAILED
   └─► WAITING_FOR_APPROVAL (schema present; see §7)
Any non-terminal state ──► INTERRUPTED  (worker restart)
```

Transitions are single `UPDATE` statements on one row, committed immediately, so
a transition is atomic with respect to other readers. Every transition also
appends an `events` row (created / admitted / started / completed / failed /
cancelled / interrupted / unloaded / lock_reclaimed).

## 2. Memory signals

`mem_probe` (`scripts/studio-lib.sh`) reads real macOS sources each cycle:

| Signal | Source |
|---|---|
| page size, free, inactive, active, wired, compressor, speculative | `vm_stat` |
| free percentage | `memory_pressure` |
| swap used/total | `sysctl vm.mswapusage` |
| total RAM | `sysctl hw.memsize` |
| loaded model count | `lms ps` |

Derived:

```
headroom_mb    = free + inactive + speculative
admission_mb   = total_mb * free_pct/100 - 3072      (reserve for macOS/apps)
available_mb   = total - wired - active - compressor
```

`free_pct` is macOS's own estimate and accounts for purgeable/compressed pages;
using it avoids the earlier mistake of treating raw swap usage as pressure.
Measured example at inspection: `free_pct=40, total=24576, admission=6758`.

**This is an admission policy, not a hard cap.** LM Studio's guardrails advise;
they do not enforce. The studio therefore refuses to *start* a job it cannot fit
instead of pretending to cap memory.

## 3. Admission rules (enforced)

For every job, before dispatch:

1. `free_pct < 10` → `WAITING_FOR_MEMORY` (system pressure).
2. `estimate > mode_target` and mode ≠ power → `WAITING_FOR_MEMORY`.
3. `estimate > admission_mb` → `WAITING_FOR_MEMORY`.
4. Otherwise acquire the heavy lock and run.

Estimates (MB): chat/benchmark 6000, image 5000, tts 3000, stt 2500,
rag 1500, 9B 7000, 12B 8500, 27B 21500, mode_set 10.

Verified behaviour: a `model_load` of `qwen3.8-27b-mlx` (21.5 GB estimate) is held
in `WAITING_FOR_MEMORY` with the reason recorded — it is never loaded.

Mode targets: ECO 5120, BALANCED 10240, POWER 16384, CREATIVE 10240 MB.

## 4. Single heavy lock

`logs/run/heavy.lock/` is created with `mkdir` (atomic on APFS). `owner` holds
job id, pid and epoch. Rules:

- Held if the owner pid is alive **and** the lock is younger than 2 hours.
- Stale otherwise: reclaimed on the next attempt, with a `lock_reclaimed` event.
- Released on completion, failure, cancellation and worker SIGINT/SIGTERM.
- The worker will not pick another job while a live owner holds it.

Crash safety: if the worker dies mid-job, the lock becomes stale by pid check and
the job is marked `INTERRUPTED` on the next worker start (verified by
`tests/acceptance_artifacts.sh` check 24).

## 5. Cancellation

`POST /api/jobs/<id>/cancel` sets `cancel_requested=1`. The worker polls each
second; on request it moves the job to `CANCELLING`, sends `SIGTERM`, waits 2 s,
then `SIGKILL`s the **child it spawned**, marks `CANCELLED`, releases the lock and
writes a receipt. Partial outputs are not deleted.

Sustained pressure (free < 8 % for 4 consecutive samples ≈ 4 s) cancels a running
studio job for the same reason. Verified: 1024×1024 image cancelled mid-run,
`state=CANCELLED`, `error="user cancel"`, lock `free`, no output file.

## 6. Recovery

On start the worker scans for `LOADING | RUNNING | VALIDATING | CANCELLING` and
marks them `INTERRUPTED` with an event. No job is silently lost and no lock is
left held.

## 7. Approvals

The `approvals` table and `/api/approvals` endpoints exist, and the schema
supports `WAITING_FOR_APPROVAL`. Current policy, however, is stricter: the worker
never unloads a model it did not load, so it simply waits for memory instead of
asking to evict someone else's model. This means an external model cannot be
evicted by the queue at all — the safe default. If approval-driven eviction is
wanted later, the hook point is the admission branch in `run_job`.

## 8. Receipts

Every terminal job writes `outputs/receipts/<id>.json` conforming to
`integrations/actionmesh/receipt.schema.json`:

`job_id, capability, selected_model, runtime, output_path, started_at,
completed_at, peak_memory_mb, validation, status, error, operating_mode`

`peak_memory_mb` samples the child process RSS every second. For chat it measures
the HTTP client, not the LM Studio engine — engine memory is reported separately
by `lms ps`/`/api/v0/models`.

## 9. Known limits

- One worker, so throughput is serialised by design.
- `peak_memory_mb` is child-RSS; it under-reports engine-side allocation for
  chat jobs.
- The estimate table is static, not learned from history.
- No automatic eviction of studio models before a *chat* job (only before media
  jobs), because a chat request may itself be the thing that needs the model.

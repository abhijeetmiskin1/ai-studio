# AI Studio Remote Notebook (Directive 02 / Worker B)

Genuinely usable remote-compute setup for an authorized notebook host.
Standard library only. No model downloads, no privileged install, no shell or
network access from typed jobs.

## Files

| File | Purpose |
|------|---------|
| `AI_STUDIO_REMOTE_SETUP.ipynb` | End-to-end setup notebook: environment, CPU/RAM, persistent mount, packages, CUDA, typed workload, artifact manifest, cleanup. |
| `worker.py` | Typed job runner. Reads one JSON job on stdin, writes one JSON result on stdout. |
| `doctor.py` | Read-only environment probe (JSON report). |
| `requirements.lock` | Dependency note: stdlib only; optional runtimes approved per workload. |
| `cleanup.sh` | Prints cleanup guidance; deletes nothing. |
| `../../scripts/compute_transfer.py` | Export a job package / import a result manifest with full validation. |

## Quick start

```bash
python3 doctor.py                       # environment report
echo '{"capability":"resource_discovery","payload":{}}' | python3 worker.py
echo '{"capability":"gpu_smoke","payload":{"n":1000000}}' | python3 worker.py
```

Or open `AI_STUDIO_REMOTE_SETUP.ipynb` and run the cells top to bottom.

## Capabilities (closed set)

- `resource_discovery` — OS/Python/CPU/RAM, persistent mount, package probe.
- `dataset` — deterministic text transforms (`wordcount`, `upper`, `lower`, `reverse`, `length`).
- `evaluation` — equality / value comparison.
- `gpu_smoke` — CUDA availability, device identity, VRAM, deterministic tensor op, CPU/GPU comparison, peak memory, manifest. **No model download.**

`worker.py` never runs shell, never opens the network, never executes arbitrary
code. Unknown capabilities are rejected.

## Persistent mount

The mount `/mnt/workspace/ai-studio` is used **only if** `/mnt/workspace`
exists. Otherwise the setup reports `persistent_mount: null` and falls back to
the current directory for the artifact manifest.

## Transfer / registry

`scripts/compute_transfer.py` moves work between AI Studio and the local
registry (`registry/compute.db`):

```bash
# Export a job package (native save path, or stdout if --out omitted)
python3 scripts/compute_transfer.py export --job-id <JOB_ID> --out /tmp/job.json

# Import a result manifest (schema + hashes + duplicate protection)
python3 scripts/compute_transfer.py import --file /tmp/result.json --db registry/compute.db
```

Import validates schema version, nonce, input hash, typed capability, resource
limits, worker execution block, result manifest and output checksums. Duplicate
imports (same nonce, or same `job_id`+`input_hash`) are rejected. Imported rows
are labelled `owner='owner-imported'`. The job id is a hint, never a trust
anchor. All SQL is parameterized; no manifest field is ever executed.

## Cleanup

Run `cleanup.sh` (or the final notebook cell) for guidance. Provider billing
ends when you stop the notebook in the provider dashboard.
# AI Studio Remote Worker (1.3 candidate)

Read-only discovery and typed jobs. No shell, no arbitrary code, no model downloads.

## Run

```bash
python3 doctor.py
python3 worker.py < job.json
```

`worker.py` reads one JSON job from stdin and writes one JSON result to stdout.

Supported capabilities: `resource_discovery`, `dataset`, `evaluation`.

Remote inference is performed by the AI Studio provider adapter, not by this worker package.

## Manual workflow

1. Start the authorized notebook.
2. Run `bootstrap.sh` and save the JSON report.
3. Export a job package from AI Studio.
4. Run `worker.py` with that package.
5. Import the result JSON back into AI Studio.

No public tunnel or inbound port is required.
# Vantage Integration

Adapter: `~/AI-Studio/integrations/vantage/vantage_adapter.py`
Dependency: none (stdlib only).
Transport: `127.0.0.1:17801`, bearer token from `config/api_token`.

## Contract

```python
from vantage_adapter import StudioClient, StudioError

s = StudioClient()

s.status()                 # dict: memory, mode, lock, loaded models
s.capabilities()           # allowlisted capabilities + notes
s.models()                 # [{'id','state','quantization',...}]

job = s.chat([{"role":"user","content":"hello"}])       # {'ok':True,'id':'…'}
job = s.generate_image("a robot", width=512, height=512)
job = s.edit_image("/Users/…/outputs/images/x.png", "make the background white")
job = s.speak("hello", voice="serena")
job = s.transcribe("/Users/…/outputs/audio/y.wav")
job = s.ingest("/Users/…/notes.md", collection="work")
job = s.search("how much memory for 27B", collection="work")
job = s.load_model("qwen3.8-9b-distill", context=8192)
job = s.unload_models()

s.job(job["id"])           # state, output_path, error, peak_memory_mb
s.wait(job["id"])          # blocks until terminal; returns job
s.cancel(job["id"])
s.receipt(job["id"])       # parsed execution receipt, or None
```

## Guarantees Vantage can rely on

1. Every generative call returns immediately with a job id — Vantage keeps
   control of its own approval and verification steps.
2. `wait()` returns only on a terminal state; `CANCELLED` and `FAILED` carry an
   `error` string.
3. `output_path` is absolute and inside `~/AI-Studio/outputs/`; `receipt()` gives
   timings, peak memory, validation and final status.
4. Calls never block on model download or shell execution.
5. Nothing in the adapter writes to Vantage's source or configuration.

## What is not claimed

- Not executed inside the real Vantage runtime; this is a library plus contract,
  marked PARTIAL in the capability matrix.
- No streaming token callback; chat returns a completed response.
- No cross-process progress events beyond polling `job()`.

## Suggested Vantage usage

- Call `status()` before offering a heavy action; show `memory.free_pct` and
  `mode` so a user understands why a job is waiting.
- Treat `WAITING_FOR_MEMORY` as a queue state, not an error.
- Surface `receipt()` alongside any generated artifact for auditability.

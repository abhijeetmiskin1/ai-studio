# Vantage Acceptance

Adapter: `integrations/vantage/vantage_adapter.py` (stdlib only).
Status: **PARTIAL** — exercised against the live API from an isolated harness,
not inside the Vantage application.

## 1. Executed

```python
s = StudioClient()
s.status(); s.models()
job = s.submit("mode_set", "", {"mode": "balanced"}); s.wait(job["id"]); s.receipt(job["id"])
s.calculate("17*23+9")                      # new in V4
```

Acceptance check 1012 (V3 suite) passes: status, 8+ models, job COMPLETED,
receipt present. The calculator call returns `result: "400"`, `exact: "400"`.

## 2. Method coverage

| V4 workflow | Adapter method | Verified where |
|---|---|---|
| Local chat | `chat()` | chat job + calc injection |
| Image creation | `generate_image()` | image pipeline jobs |
| Image editing | `edit_image()` | edit job `ee8664e9048c` |
| Text-to-speech | `speak()` | TTS job |
| Speech recognition | `transcribe()` | STT job |
| Music | `submit("music", …)` | music job `8423df56f998` |
| Deterministic calculation | `calculate()` | 41/41 cases, API call |
| Document retrieval | `ingest()`, `search()` | RAG job + citations |
| Job monitoring | `job()`, `wait()` | used in the harness |
| Cancellation | `cancel()` | cancel job |
| Output references | `output_path`, `receipt()` | used in the harness |

Only `status/models/submit/wait/receipt/calculate` were executed **through the
adapter**. The creative methods map to endpoints verified independently; they
were not each called through the adapter in this pass.

## 3. ActionMesh compatibility

Receipts written by the worker are validated against
`integrations/actionmesh/receipt.schema.json` (required fields present) — check
2014 passes on a real receipt.

## 4. What would make this VERIFIED

1. Import the adapter into a Vantage integration module (no production edits).
2. Run one creative workflow through Vantage's own approval boundary.
3. Surface `receipt()` and `output_path` in Vantage.

Until then, calling it full integration would overstate it.

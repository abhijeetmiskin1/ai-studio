# Chat Acceptance — Real Inference on `:17801`

Raw: `logs/CHAT_LIVE_RAW.txt`, `logs/CHAT_POLL_SHAPE.txt`.

## Direct API round trip — PASS

1. `POST /api/jobs` (Bearer + `X-Studio-Request: 1`, capability `chat`,
   **model omitted**, prompt `Reply with exactly: AI_STUDIO_PRODUCTION_CHAT_OK`)
   → **201**, job `39f1bb143684`, `status:"QUEUED"`, est 7,237MB.
2. Poll `GET /api/jobs/39f1bb143684` → `{"ok":true,"job":{state:"COMPLETED",
   status:"COMPLETED", model:"qwen3.8-9b-distill", …}, events:[created,
   lock_acquired, admitted "est=7237MB admission=15114MB mode=balanced", …]}`
   — both `state` and `status` present and equal (PROD-004 live-verified);
   job created 06:52:34Z, updated 06:52:39Z (~5s end-to-end).
3. `GET /api/job-output/39f1bb143684` → 200, `ok:true`,
   `model:"qwen3.8-9b-distill"`,
   `choices[0].message.content == "AI_STUDIO_PRODUCTION_CHAT_OK"` (exact),
   output SHA-256 `fce6e47a…`.

Default-model resolution (PROD-006), status alias (PROD-004) and `ok:true`
envelope (PROD-005) all proven against the real service — no mocks.

Harness note: QA's first poller read `state` at top level instead of
`job.state` and reported a false timeout while the job completed; diagnosed
from the raw response, corrected, and re-verified (`logs/CHAT_POLL_SHAPE.txt`).
This was a QA-script bug, not a product defect.

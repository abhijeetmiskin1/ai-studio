# Live Production Chat Acceptance

**Status:** NOT RUN (AWAITING CLAUDE CODE DESKTOP OWNER-MAC EXECUTION)

## Part A Pre-Flight Verification
- Default chat model resolves to `qwen3.8-9b-distill` from `config/studio.json`.
- Job polling endpoints return both `job.state` and `job.status`.
- Chat job output includes `ok: true` alongside `choices[0].message.content`.

## Part C2 Checklist (Claude Code Desktop)
1. Submit an authenticated chat job to port 17801 with `X-Studio-Request: 1` and omitted `model`.
2. Wait for completion and verify `job.state == "COMPLETED"`, `job.status == "COMPLETED"`, and `job.model == "qwen3.8-9b-distill"`.
3. Fetch `/api/job-output/{id}` and confirm `ok == true` and non-empty assistant text.

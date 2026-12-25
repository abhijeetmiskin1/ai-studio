# Live Production Vision Acceptance

**Status:** NOT RUN (AWAITING CLAUDE CODE DESKTOP OWNER-MAC EXECUTION)

## Part A Pre-Flight Verification
- Default vision model resolves to `gemma-4-12b-it-heretic` from `config/studio.json`.
- Inline `image_b64` and `mime_type` are validated at ingress (base64, 1..196608 decoded bytes, PNG/JPEG/WEBP/GIF allowlist) and accepted by `job-worker` even when `image` references an external fixture path.
- File-path confinement remains enforced when `image_b64` is omitted.
- Temporary request JSON files in `logs/jobs/` are removed after execution and zero fixture files are persisted in `outputs/`.

## Part C3 Checklist (Claude Code Desktop)
1. Run authenticated vision jobs on port 17801 against both Vantage vision fixtures (`vision_01_ui_card.png` and `vision_02_chart.png`) using `image_b64` and `mime_type: "image/png"`.
2. Verify both jobs complete with `job.state == "COMPLETED"`, `job.status == "COMPLETED"`, and `job.model == "gemma-4-12b-it-heretic"`.
3. Verify `/api/job-output/{id}` returns `ok == true` with accurate descriptions for both fixtures.
4. Confirm zero temporary fixture files remain in `outputs/` or `logs/jobs/`.

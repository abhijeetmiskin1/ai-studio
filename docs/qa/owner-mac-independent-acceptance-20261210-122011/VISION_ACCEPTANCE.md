# Vision Acceptance — Both Original Fixtures

Raw: `logs/VISION_LIVE_RAW.txt`. Fixtures are the original Vantage Gate 3
files (not substitutes); submitted inline (`image_b64` + `mime_type:
image/png`, `image` path also supplied as Vantage does), model omitted.

## Fixture 1 — `vision_01_ui_card.png` (5,091 B, `d4ddb7da…c6e6`) — PASS

- Submit → 201, job `4d07c45102ac`; poll `QUEUED → COMPLETED`
  (`state == status == "COMPLETED"`, model `gemma-4-12b-it-heretic`).
- Output 200, `ok:true`, SHA-256 `e0a00db9…`. Generated text:

  > A pop-up window titled "Vantage Approval" displays the message "Confirm
  > local modelaction?" above two buttons labeled "Approve" and "Cancel."
  > The "Approve" button is highlighted in green, while the "Cancel" button
  > is light gray.

  Semantically grounded in the fixture (approval popup, both buttons, colors).
- Fixture SHA-256 after: identical (`d4ddb7da…c6e6`).

## Fixture 2 — `vision_02_chart.png` (5,953 B, `71eb1f03…056ab`) — PASS

- Submit → 201, job `616deac5eb35`; poll `QUEUED → COMPLETED`, model
  `gemma-4-12b-it-heretic`.
- Output 200, `ok:true`, SHA-256 `7afaa72a…`. Generated text:

  > This horizontal bar chart displays "Model Latency (ms)" for three models:
  > fast-4b (85 ms) in green, mid-9b (240 ms) in blue, and deep-27b (1420 ms)
  > in red.

  Grounded: chart type, title, all three series and exact values.
- Fixture SHA-256 after: identical (`71eb1f03…056ab`).

## Cleanup

- No fixture copies under `outputs/` (`find` empty).
- Per-job temp files cleaned: `logs/jobs/{id}.request.json` absent for all
  three jobs; only `{id}.log` remains (expected).

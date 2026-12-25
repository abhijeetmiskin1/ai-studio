# Baseline — Start of Independent Acceptance

Captured 2026-12-10T06:50:11Z (12:20:11 IST). Raw: `logs/BASELINE_RAW.txt`,
`logs/ai_git_status_initial.txt`, `logs/vantage_git_status_initial.txt`.

## Repositories

| Repo | Branch | HEAD | Dirty at start |
|---|---|---|---|
| AI Studio (`/Users/abhijeetmiskin/AppData/Ai studio`) | `main` | `df11261` "Fix 3 UI defects…" | 67 entries (incl. Gemini's recovery edits to `scripts/ai-studio`, `scripts/studio_api.py`, `scripts/job-worker`, `scripts/studio-lib.sh` + untracked `tests/test_production_recovery.py`, PLI doc) |
| Vantage (`/Users/abhijeetmiskin/AppData/Vantage`) | `main` | `1e9ac06` | 89 entries (pre-existing; read-only this run) |

Matches Gemini's claimed baselines. No reset/clean/stash performed by QA.

## Runtime baseline

- `:17801` — **no listener** (production API down since 2026-12-05 per `logs/transaction.log`)
- `:17802` PID 1166 (`studio_api.py`, candidate), `:17809` PID 1102 (calc), `:17810` PID 1239 (compute fabric) — candidate stack running
- LM Studio PID 4131 on `:1234` with models incl. `qwen3.8-9b-distill`, `gemma-4-12b-it-heretic`
- `logs/run/api.pid` = `96428` — **stale** (PID dead, verified `ps` empty)
- Candidate `api.pid` = PID 1166 (live, consistent)
- Prod DB `registry/studio.db` 1.0M (Dec 10 10:11); candidate DB separate
- `config/api_token` present, 44 chars (value never read into evidence; length only)

## Fixtures (before)

- `vision_01_ui_card.png` — 5,091 B, SHA-256 `d4ddb7da684a0412358cbbdea0e6097829a6a0a75518cd0ad052fd7c14ee5c6e`
- `vision_02_chart.png` — 5,953 B, SHA-256 `71eb1f039d1642cc48a5fe2cb668afaef015494e3915f26b202687129d9056ab`

## Evidence preservation

Gemini package (`ai-studio-production-recovery-20261210-120000/`, 15 files)
and Vantage package (`owner-mac-acceptance-20261210-100836/`) present and
untouched; this run writes only to the new timestamped directory.

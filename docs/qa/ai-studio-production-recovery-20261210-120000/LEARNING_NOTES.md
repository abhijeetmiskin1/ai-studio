# Learning Notes & PLI Cross-Reference

**Primary PLI Document:** `/Users/abhijeetmiskin/AppData/Ai studio/docs/learning/PRODUCTION_API_RECOVERY_PLI.md`

## Key Lessons Captured

1. **Dynamic Script Root Resolution**: Every Bash entrypoint (`ai-studio`, `studio-lib.sh`, `job-worker`) must derive its default root from `BASH_SOURCE[0]` rather than hardcoding `${HOME}/AI-Studio`, matching the Python services' `__file__` pattern.
2. **Production vs. Candidate Isolation**: Native app startup launches `scripts/ai-studio-candidate` (`:17802`). Production `:17801` is managed independently by `scripts/ai-studio` and must never be conflated with `:17802`.
3. **Cross-Repo Wire-Contract Verification**: Fixing `:17801` startup alone would not have unblocked Vantage Gate 3 without also aligning `GET /api/jobs/{id}` (`status` alias), `/api/job-output/{id}` (`ok: true` envelope), default model routing, and validated inline `image_b64` vision input.
4. **Safe Process Ownership**: Lifecycle scripts must verify PID command identity before signaling and refuse to kill unrelated processes on port conflict or PID recycling.

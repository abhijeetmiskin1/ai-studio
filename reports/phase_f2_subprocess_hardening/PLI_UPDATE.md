# Phase F.2 PLI Update Summary

Updated `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` (Section 4: *Phase F.2 — Subprocess Pipe-Deadlock Hardening (`QA-F1-001`)*) without creating duplicate documentation.

Documented:
- macOS 64 KB kernel pipe-buffer deadlock mechanics when reading `stdout` to EOF before `stderr`.
- Concurrent `Darwin.read` pipe draining, bounded memory caps (`16 MB` stdout / `2 MB` stderr) without stalling children, tiered command timeout policy (`30s` / `120s` / `600s` / `60s`), `setpgid` process-group termination + reaping, and Swift 6 `Sendable` lock-box design.
- Rejected alternatives and exact verification commands.

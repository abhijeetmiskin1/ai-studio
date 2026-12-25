# CLAUDE.md — Claude Code Desktop & Independent QA Instructions

See `AGENTS.md` for full repository architecture, build commands, and safety invariants.

## Independent QA Rules for Claude Code Desktop
- During independent QA acceptance, remain strictly **read-only**: do not modify source code, rebuild binaries, or patch configurations while auditing a frozen candidate bundle.
- Verify candidate bundle SHA-256, `codesign --verify --deep --strict`, `file` (arm64), `--unit-tests`, and `reports/abc_plugin_agent_ecosystem/SHA256SUMS.txt`.
- Verify canonical DB `registry/studio.db` SHA-256 remains byte-for-byte unchanged (`user_version=16`, `integrity_check=ok`, 41 tables).
- For live external checks (Brave Search API, Playwright Chromium navigation, live macOS GUI clicks/screenshots, live LM Studio local model tool-calling), record exact environment prerequisites (`BRAVE_API_KEY`, Node.js 20+ / `@playwright/mcp`, WindowServer) and report `BLOCKED` if unavailable rather than inflating status.
- Full handoff checklist: `docs/integrations/AI_STUDIO_ABC_CLAUDE_HANDOFF.md`.

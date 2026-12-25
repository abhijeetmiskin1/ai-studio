# Phase M — 06 Plugin Acceptance

**Source:** `integrations/plugins/catalogue.json` (12 catalogued plugins), `raw/06_catalogue_inventory.txt`, `raw/09_mcp_and_plugin_isolated_e2e.txt`

| Plugin ID | Trust Tier | Transport | `engine_wired` | Required Credentials / Env | Isolated Install & Execution Status |
|---|---|---|---|---|---|
| `studio-filesystem` | `verified_native` | `stdio` | `true` | `STUDIO_FS_ALLOWED_ROOTS` | **PASS** (`fs_list_dir`, `fs_read_file` inside approved root; escapes blocked) |
| `studio-sqlite` | `verified_native` | `stdio` | `true` | `STUDIO_SQLITE_ALLOWED_ROOTS` | **PASS** (3-layer read-only SQLite authorizer + `PATH_OUTSIDE_JAIL` enforced) |
| `studio-web-fetch` | `verified_native` | `stdio` | `true` | None | **PASS** (SSRF per-hop redirect guard + untrusted-content wrapping) |
| `studio-web-search` | `verified_native` | `stdio` | `true` | `BRAVE_API_KEY` (Keychain) | **PASS (Honest Block)** — returns `MISSING_API_KEY` when key absent |
| `studio-github` | `verified_native` | `stdio` | `true` | `GITHUB_TOKEN` (Keychain) | **PASS (Install)** — live GitHub API calls require owner `GITHUB_TOKEN` |
| `studio-terminal` | `verified_native` | `stdio` | `true` | `STUDIO_TERMINAL_ROOTS` | **PASS (Install + Jail)** — command allowlist & approved roots enforced |
| `local-ai-studio` | `verified_native` | `stdio` | `true` | `AI_STUDIO_MCP_TOKEN` / `COMPUTE_TOKEN` | **PASS** (36 defined / 17 default-scoped tools, `2026-07-28`) |
| `studio-browser` | `verified_native` | `stdio` | **`false`** | None | **HONESTLY UNWIRED** — schema validated; explicitly marked `engine_wired: false` |
| `parallel-search` | `official_external` | `streamable_http` | `true` | Optional `PARALLEL_API_KEY` | **PASS LIVE** (`2025-11-25`, 3 tools, works keyless) |
| `duckduckgo-mcp` | `community` | `stdio` | `true` | Optional `DDG_*` | **AUTOMATED PASS / LIVE TIMEOUT (45s)** — use `parallel-search` |
| `playwright-browser-official` | `official_external` | `stdio` | `true` | None (requires Node/`npx` + Playwright) | **CATALOGUED** — external `@playwright/mcp` runtime not invoked in Phase M |
| `mcp-fetch-reference` | `reference_unhardened` | `stdio` | `true` (`deprecated: true`) | None | **BLOCKED BY DESIGN** (`UNHARDENED_OR_DEPRECATED_PLUGIN`) |

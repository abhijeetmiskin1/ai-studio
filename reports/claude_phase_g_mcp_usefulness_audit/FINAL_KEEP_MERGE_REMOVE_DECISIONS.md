# Final Keep / Improve / Merge / Optional / Remove Decisions

| # | Server ID | Verdict | Decision | Rationale |
|---:|---|---|---|---|
| 1 | `studio-filesystem` | `VERIFIED` | **KEEP AND IMPROVE** | Fast (26 ms), rock-solid jail & untrusted wrapping; add `fs_grep` and line-range reads. |
| 2 | `studio-sqlite` | `VERIFIED WITH LIMITATIONS` | **KEEP AND IMPROVE** | Strong `mode=ro` + `query_only` safety; fix `REPLACE()` regex false-positive, missing-table error, and add `sqlite_describe_table` to `ToolGateway`. |
| 3 | `studio-terminal` | `VERIFIED WITH LIMITATIONS` | **KEEP AND IMPROVE** | Very safe `shell=False` allowlist; expand beyond 5 zero-arg commands (`git diff`, `rg`). |
| 4 | `studio-web-fetch` | `BLOCKED` (offline) | **KEEP AND IMPROVE** | Best-in-class per-hop SSRF + HTML-to-Markdown + untrusted wrapping; add `extract_links` to `ToolGateway` and verify live. |
| 5 | `studio-web-search` | `BLOCKED` (key/offline) | **KEEP AND IMPROVE** | Clean zero-dep Brave API adapter with provenance; wire Keychain secret lookup and verify live. |
| 6 | `studio-github` | `BLOCKED` (offline) | **KEEP AND IMPROVE** | Clean read-only GitHub API inspector; add `github_list_issues` & `github_list_commits` to `ToolGateway` and verify live. |
| 7 | `mcp-local-studio` | `VERIFIED WITH LIMITATIONS` | **KEEP AND IMPROVE** | Core 36-tool AI Studio control plane + 4 resources + 3 prompts; fix `ToolGateway` `mcp__*` dispatch, bump `v1.5.35` -> `1.7.0`, verify live daemon. |
| 8 | `mcp-shuttrr` | `BLOCKED` (daemon) | **KEEP AS OPTIONAL** | Well-designed 20-tool local media engine with memory estimation and idempotency; keep optional once `ToolGateway` dispatch is wired. |
| 9 | `mcp-colab` | `BLOCKED` (OAuth/net) | **KEEP AS OPTIONAL** | Niche remote Colab GPU bridge; keep strictly optional. |
| 10 | `playwright-browser-official` | `BLOCKED` (no Node) | **KEEP AS OPTIONAL** | Real browser engine once Node 20+ is installed; wrap with SSRF policy to replace `studio-browser`. |
| 11 | `studio-browser` | `FAILED` (unwired) | **REPLACE / MERGE** | No attached Chromium engine (`_engine_not_wired`); `open/close` omitted from `ToolGateway`; merge SSRF validator into Playwright wrapper or retire. |
| 12 | `local-ai-studio` | `VERIFIED WITH LIMITATIONS` | **REMOVE** | Drifted 31-tool duplicate of `mcp-local-studio` (`integrations/mcp/studio_mcp.py`) missing 5 `compute_*` tools and carrying misleading `catalogue.json` metadata. |
| 13 | `brave-search-official` | `BLOCKED` (no Node) | **REMOVE** | Redundant with native zero-dep `studio-web-search` and adds Node/`npx` dependency. |
| 14 | `mcp-fetch-reference` | `BLOCKED` (no uvx) | **REMOVE** | Explicitly `reference_unhardened`, requires `uvx`, strictly inferior to SSRF-hardened `studio-web-fetch`. |

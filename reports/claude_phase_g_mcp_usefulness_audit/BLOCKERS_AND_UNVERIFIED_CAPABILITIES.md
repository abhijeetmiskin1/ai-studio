# Blockers & Unverified Capabilities (Phase G)

Every item below is explicitly labeled `BLOCKED` or `UNVERIFIED` — none has been converted into `VERIFIED`.

## 1. Environment Blockers (Sandboxed Execution Shell)
1. **Interactive macOS GUI & WindowServer (`screencapture_rc=1`):**
   - Native UI rendering of Plugins & Integrations, MCP server health badges, owner approval cards, Activity log, and Keychain prompts is **BLOCKED / UNVERIFIED**.
2. **Loopback Local Daemons (`PermissionError: [Errno 1]`):**
   - `127.0.0.1:17802` (AI Studio Candidate API) & `127.0.0.1:17810` (Compute Fabric): All 36 `mcp-local-studio` tools and 3 dynamic resources (`studio://status`, `studio://models`, `studio://providers`) are **BLOCKED** for live execution (only `studio://openapi` and 3 prompts verified offline).
   - `127.0.0.1:8484` (Shuttrr): All 20 `mcp-shuttrr` tools are **BLOCKED** for live execution.
   - `127.0.0.1:1234` (LM Studio): Live local LLM tool-calling loop is **BLOCKED**.
3. **Outbound Internet & DNS (`Errno 1` / `Errno 8`):**
   - `studio-web-fetch` (`fetch_url`, `extract_links`): Live HTTP fetch, redirect-hop SSRF against live endpoints, and real-world HTML parsing are **BLOCKED** (SSRF scheme rejection verified offline).
   - `studio-github` (`github_repo_info`, `github_read_file`, `github_list_issues`, `github_list_commits`, `github_list_releases`): Live `api.github.com` calls are **BLOCKED** (owner/repo/path validation verified offline).
4. **Missing Credentials (`BRAVE_API_KEY`, `GITHUB_TOKEN`):**
   - `studio-web-search` (`web_search`, `news_search`): Returns honest `MISSING_API_KEY`; live Brave Search results and rate-limit handling are **BLOCKED**.
5. **Missing External Runtimes (`node`, `npx`, `uvx`) & Headless OAuth:**
   - `brave-search-official`, `playwright-browser-official`, `mcp-fetch-reference`, and `mcp-colab` live execution are **BLOCKED**.

## 2. Unverified Assumptions (Do Not Treat as Proven)
- Whether Keychain-stored credentials in the native Swift UI automatically inject `BRAVE_API_KEY` / `GITHUB_TOKEN` into Python stdio MCP server subprocesses at runtime.
- Whether `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` launches cleanly with zero SwiftUI layout regressions or permission-prompt hangs in an interactive desktop session.
- Real-world latency, token-efficiency, and multi-turn tool-selection accuracy of local LM Studio models calling AI Studio's MCP tools end-to-end.

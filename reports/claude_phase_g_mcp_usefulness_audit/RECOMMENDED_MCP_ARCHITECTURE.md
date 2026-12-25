# Recommended Ideal MCP Architecture for AI Studio 1.7+

## 1. Core Architectural Principle: One Unified Control Plane
Today AI Studio maintains **two disconnected MCP stacks**:
1. `PluginRegistry` + `ToolGateway` (`BUILTIN_TOOL_DEFS` calling 14 in-process Python functions, 19-category permissions, `agent_tool_executions`).
2. `MCPHub` (stdio/HTTP JSON-RPC runner, `mcp_servers`, `mcp_capabilities`, `mcp_policies`, `mcp_audit_log`).

**Target Architecture:** Unify discovery, authorization, execution, and auditing behind a **single `ToolGateway`** that treats all tools uniformly:
- **Fast In-Process Core Plugins** (`studio-filesystem`, `studio-sqlite`, `studio-terminal`, `studio-web-fetch`, `studio-web-search`, `studio-github`) share one canonical tool manifest so **100%** of their tools (not 14/20) are exposed identically over both stdio MCP (for external clients like Claude Desktop) and `ToolGateway` (for internal AI Studio models).
- **Dynamic MCP Dispatch via `MCPHub`** for all external/daemon MCP servers (`mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`, `playwright-browser-official`, user-added servers). `ToolGateway.execute_tool("mcp__<server_id>__<tool_name>", ...)` must validate policy through ONE unified permission table, bind `approval_token` to `args_sha256` for `allow_once`, dispatch to `MCPHub.call_tool()`, enforce `max_calls_per_min` rate limiting, and write one unified audit event.
- **Persistent Stdio Connection Pool (Optional Per-Server Flag):** Support long-lived pooled stdio sessions (with idle timeout + crash restart) for stateful servers like Playwright so sessions survive across tool calls, while keeping one-shot spawning for stateless tools.

## 2. Clean 3-Tier Server Taxonomy
1. **Tier 1 — Core Built-In (Always Available, Zero External Runtime):**
   - `mcp-local-studio` (single canonical `1.7.0` server — retire root `studio_mcp.py` duplicate)
   - `studio-filesystem` (upgrade with line-range read + content grep + gated write)
   - `studio-sqlite` (fix `REPLACE()` regex + missing-table error + add `sqlite_describe_table` to Gateway)
   - `studio-terminal` (expand read-only dev allowlist: `git diff`, `rg`, `pytest --collect-only`)
   - `studio-web-fetch` (add `extract_links` to Gateway)
   - `studio-web-search` (Brave API with Keychain lookup)
   - `studio-github` (add `github_list_issues` & `github_list_commits` to Gateway)
2. **Tier 2 — Optional Specialized Integrations (Disabled by Default, Explicit Setup):**
   - `playwright-browser-official` (replaces `studio-browser` shim, wrapped behind AI Studio's SSRF validator)
   - `mcp-shuttrr` (for users running local Shuttrr media engine)
   - `mcp-colab` (for users pairing remote Colab GPUs)
3. **Tier 3 — Retire / Remove:**
   - `local-ai-studio` (drifted 31-tool duplicate)
   - `studio-browser` (unwired shim)
   - `brave-search-official` (redundant with `studio-web-search`)
   - `mcp-fetch-reference` (unhardened, redundant with `studio-web-fetch`)

## 3. High-Value Missing Capabilities to Add Next
1. **Workspace Content Search (`fs_grep`) & Line-Range Reading (`fs_read_lines`)** in `studio-filesystem` — essential for real coding workflows without loading 256 KB files.
2. **Gated Local File Edit / Patch (`fs_patch_file`)** behind `local_file_write` (`allow_once` + diff preview).
3. **Structured Git Diff & Test Runner** in `studio-terminal` (`git_diff`, `git_show`, bounded `pytest` / `swift test` in jailed root).
4. **Native macOS Keychain Bridge in `studio-web-search` & `studio-github`** so keys stored via UI Connected Accounts actually populate `BRAVE_API_KEY` / `GITHUB_TOKEN` without manual env exports.
5. **Local Knowledge / Vector Search Bridge** directly accessible offline without requiring the full HTTP daemon for read-only local doc lookup.

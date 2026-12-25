# Redundancy, Overlap & Drift Analysis

## 1. Duplicated & Drifted Server Registrations

### A. `mcp-local-studio` (`integrations/mcp/candidate/studio_mcp.py`) vs. `local-ai-studio` (`integrations/mcp/studio_mcp.py`)
- **Finding:** Two separate copies of the AI Studio MCP server exist and are registered through different registries:
  - `mcp-config.json` (`ai-studio`) and `MCPHub.seed_local_servers()` (`mcp-local-studio`) point to `integrations/mcp/candidate/studio_mcp.py` (`name: "ai-studio-candidate"`, `version: "1.5.35"`, **36 tools**, 4 resources, 3 prompts).
  - `integrations/plugins/catalogue.json` (`local-ai-studio`) points to `integrations/mcp/studio_mcp.py` (`name: "ai-studio"`, `version: "1.5.35"`, **31 tools**, 4 resources, 3 prompts) and declares only 2 capabilities (`studio_status`, `studio_models`) with `default_policy: "allow"`.
- **Exact Drift:** `integrations/mcp/studio_mcp.py` is missing all 5 Compute Fabric tools (`compute_providers`, `compute_submit`, `compute_jobs`, `compute_quota`, `compute_cancel`). Both files still report stale `SERVER_VERSION = "1.5.35"` instead of `1.7.0`.
- **Decision:** **REMOVE** `local-ai-studio` duplicate and unify on a single canonical `mcp-local-studio` server (`1.7.0`) across `mcp-config.json`, `MCPHub`, and `catalogue.json`.

### B. `studio-browser` vs. `playwright-browser-official`
- **Finding:** `studio-browser` (`integrations/mcp/servers/browser_mcp.py`) is an in-memory session-state + SSRF validator shim. Even if Node.js/Playwright is installed, `browser_navigate` and `interact` explicitly return `BROWSER_ENGINE_NOT_WIRED` (`_engine_not_wired()`), instructing the caller to run `npx -y @playwright/mcp@latest --headless` (`playwright-browser-official`).
- **Compounding Defect:** `ToolGateway` registers `browser_status` and `browser_navigate`, but **omits** `browser_open_session` and `browser_close_session` — making `browser_navigate` unreachable for any model even for session creation.
- **Decision:** **REPLACE / MERGE** `studio-browser` into a thin SSRF/policy proxy in front of `playwright-browser-official` (optional), or retire the `studio-browser` shim until a real engine is wired.

### C. `studio-web-search` vs. `brave-search-official`
- **Finding:** Both wrap the Brave Search API (`BRAVE_API_KEY`). `studio-web-search` is zero-dependency Python (`36.9 ms` startup) with structured provenance records (`source_domain`, `retrieved_at`, `retrieval_method`) and SSRF URL filtering on results. `brave-search-official` adds a Node.js/`npx` runtime requirement with no security advantage.
- **Decision:** **KEEP** `studio-web-search`; **REMOVE** `brave-search-official` from the default catalogue.

### D. `studio-web-fetch` vs. `mcp-fetch-reference`
- **Finding:** `studio-web-fetch` is zero-dependency Python with per-hop SSRF validation, 2 MB byte cap, HTML-to-Markdown parsing, and `<untrusted_external_content>` prompt-injection delimiters. `mcp-fetch-reference` (`uvx mcp-server-fetch`) is explicitly tagged `reference_unhardened` in `catalogue.json` and requires `uvx`.
- **Decision:** **KEEP** `studio-web-fetch`; **REMOVE** `mcp-fetch-reference`.

## 2. Dual Registry & Execution Bypass (`ToolGateway` vs. `MCPHub`)
- `ToolGateway` (`integrations/agent/gateway.py`) imports the 7 `studio-*` Python modules directly and calls their functions **in-process** via `BUILTIN_TOOL_DEFS` (14 tools), bypassing the stdio MCP transport and `MCPHub` completely.
- Meanwhile, `ToolGateway.discover_tools()` appends all synced `MCPHub` tools as `mcp__<server_id>__<tool_name>`, creating the appearance of a unified catalog, while `ToolGateway.execute_tool()` rejects every `mcp__*` tool with `UNKNOWN_TOOL`.
- Additionally, **6 of 20** implemented native `studio-*` tools (`extract_links`, `browser_open_session`, `browser_close_session`, `github_list_issues`, `github_list_commits`, `sqlite_describe_table`) exist in the stdio servers but are missing from `BUILTIN_TOOL_DEFS`.

## 3. Overlap Between `mcp-local-studio` and `mcp-shuttrr`
- Both expose local media generation (`generate_image`, `generate_speech`, `load_model`, `unload_model`, `list_requests`).
- **Distinction:** `mcp-local-studio` is AI Studio's core control plane (unified models, chat, RAG, calculator, code verification, artifacts, Compute Fabric). `mcp-shuttrr` is an external specialized high-memory video/image/audio queue engine (`127.0.0.1:8484`) with superior memory-fit estimation (`estimate_request`, `get_memory`, `get_model_options`). Keep `mcp-shuttrr` strictly as an **optional** specialized media backend.

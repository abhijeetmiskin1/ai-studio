# Phase E Five-Finding Independent Re-Verification

| Prior Finding | Independent QA Status | Summary |
|---|---|---|
| `QA-MCP-001` (Intent Router) | **`PARTIAL` (NEW DEFECT `QA-E-001`)** | False positives fixed (`8/8` conceptual CS queries select `0` tools), **but `3/5` natural positive queries in Section 4 suffered false negatives (`selected=[]`)**. |
| `QA-MCP-002` (Audit Integrity) | **`VERIFIED`** | All 10 rejection/error outcomes + simulated DB write failure independently reproduced; `audit_recorded` & `audit_error` accurate; deny-by-default preserved on DB failure. |
| `QA-MCP-003` (Browser Architecture) | **`VERIFIED` (arch) / `BLOCKED` (live)** | `studio-browser` in `catalogue.json`, `browser_status` & `browser_navigate` mapped to `studio-browser`, truthful `lifecycle_state`, SSRF blocked before engine dispatch. Live Chromium blocked (`node`/`npx` absent). |
| `QA-MCP-004` (MCP Lifecycle) | **`VERIFIED` (isolated)** | All 7 native stdio MCP servers initialize, respond to `ping`, list tools, and sync exactly **20** capabilities into `mcp_capabilities` (`3+3+1+4+2+2+5=20`) with clean `rc=0` shutdown. |
| `QA-MCP-005` (Provenance) | **`VERIFIED` (with `QA-E-003` note)** | All 8 `.app` bundles, `KaggleClient.swift`, `.playwright-mcp/`, and both DBs accounted for; `phaseE-mcp-verified.app` confirmed byte-identical to `phaseD-fix1.app`. |

## Detailed Finding `QA-E-001` (Medium — Intent Router False Negatives)
- **Affected Component:** `integrations/agent/runtime.py::classify_intent_and_route`
- **Negative Cases (`8/8` PASS, 0 False Positives):**
  - `"Explain what a binary search tree is."` -> `[]`
  - `"Explain browser rendering pipelines."` -> `[]`
  - `"Explain database indexing with B-trees."` -> `[]`
  - `"Explain how search algorithms work."` -> `[]`
  - `"What is a hash table?"` -> `[]`
  - `"Explain the difference between BFS and DFS."` -> `[]`
  - `"How does a browser render HTML?"` -> `[]`
  - `"What is a database query planner?"` -> `[]`
- **Positive Cases (`2/5` PASS, `3/5` FAIL — False Negatives):**
  - `"Search the web for the latest MCP specification."` -> `['web_search', 'news_search']` (`PASS`)
  - `"Fetch this public documentation page."` -> `['fetch_url']` (`PASS`)
  - **`"Research current local AI agent frameworks."`** -> **`[]` (`FAIL — False Negative`)**
  - **`"Find recent news about Apple Silicon AI."`** -> **`[]` (`FAIL — False Negative`)**
  - **`"Read the README in my project workspace."`** -> **`[]` (`FAIL — False Negative`)**
- **Root Cause:** Tightened regexes in Phase E (`_EXPLICIT_WEB_SEARCH_RE` only matched `research recent` / `latest news`, not `research current` / `recent news`; `_EXPLICIT_FS_RE` matched `in workspace` / `project folder`, not `project workspace` / `read the README`).
- **Impact:** Users phrasing natural research or workspace-file requests without exact trigger idioms receive zero tools and cannot ground answers in live or local data.
- **Recommendation:** Broaden explicit intent patterns (e.g., `research current`, `recent news`, `project workspace`, `read the README`) while preserving the conceptual CS negative guard, and add all Section 4 prompts to regression tests. (Not fixed here per read-only QA rules.)

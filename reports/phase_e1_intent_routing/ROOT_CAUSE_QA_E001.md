# Root-Cause Analysis & Remediation: `QA-E-001`

## Defect Summary
Independent Phase E acceptance reported `3/5` natural-language routing failures in `integrations/agent/runtime.py::classify_intent_and_route` (line 146):
1. `"Research current local AI agent frameworks."` -> `needs_tools=False`, `selected=[]`
2. `"Find recent news about Apple Silicon AI."` -> `needs_tools=False`, `selected=[]`
3. `"Read the README in my project workspace."` -> `needs_tools=False`, `selected=[]`

Meanwhile, `2/5` positive queries and `8/8` negative conceptual CS queries passed.

## Root Cause
- **Overly narrow regex pairings**: The Phase E patterns coupled verbs and nouns too tightly (e.g., `research` required `latest|recent|developments`, failing on `current`; `news` required specific phrasing missed by `Find recent news about ...`; workspace inspection missed `README in my project workspace`).
- **Missing whitespace normalization**: Multi-line or extra-spaced queries risked regex boundary misses.

## Remediation (`integrations/agent/runtime.py`)
1. Added whitespace normalization (`re.sub(r"\s+", " ", query.strip().lower())`).
2. Broadened bounded action-target patterns for:
   - **Research / Current Info** -> `['news_search', 'web_search']`
   - **News** -> `['news_search', 'web_search']`
   - **URL Fetch** -> `['fetch_url']`
   - **Workspace Inspection** -> `['fs_list_dir', 'fs_read_file', 'fs_search_files']`
3. Strengthened conceptual CS guards (`_CONCEPTUAL_CS_TERMS_RE` and `_CONCEPTUAL_PREFIX_RE`) covering `workspace scheduling`, `file system`, `research paper`, `browser engine`, `computer networks`, `bfs`, `dfs`, `search tree`, `binary search`, etc., evaluated before tool matching.

## Verification (`INTENT_ROUTING_MATRIX.csv` & `NEGATIVE_ROUTING_RESULTS.csv`)
- **Positive Matrix**: `19/19` PASS (all 5 original + 11 expanded + 3 adversarial positive queries).
- **Negative Matrix**: `18/18` PASS (all 8 original + 10 expanded adversarial negative conceptual queries select `[]`).
- **Performance**: `intent_routing_100x` `p50=0.011 ms`, `p95=0.012 ms` (threshold `< 5.0 ms`; Phase E reference `0.011 ms`).

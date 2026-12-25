# Complete Product Acceptance — 02 Complete Feature Inventory

Reconciled from 15 sources (UI, registries ×3, discovery, catalogue, API routes, Swift, Python, tests, logs, docs, live probes) — 2026-12-11. Summary view; per-feature live statuses in file 17, tool detail in 04, plugins in 05/06.

## Surfaces & implementations
| Surface | Implementation | Live tools/features |
|---|---|---|
| Native app (SwiftUI, 32 sidebar destinations — SWIFT-7) | 1.7.0 build 2 bundle | Chat agent (Swift ChatRuntime), MCP manager, plugin manager, model/library views, settings |
| ToolGateway (Python) | `integrations/agent/gateway.py` | 20 native built-ins + MCP dispatch with approvals/rate-limit/audit |
| MCPHub | `integrations/mcp/hub.py` | stdio+HTTP servers, policies, token approvals |
| Candidate MCP server | `integrations/mcp/candidate/studio_mcp.py` | 36 defined / **17 exposed** (scope filter) → :17802 API + :17810 compute |
| Central API | `scripts/studio_api.py` (:17802) | legacy `/api/*` live; `/api/v1/*` in source, ABSENT in running Dec-8 process |
| Compute server | :17810 | providers/jobs/quota PASS |
| Shuttrr MCP | daemon :8484 | 20 tools discovered; daemon down |
| Colab MCP | bridge | 1 tool; execution timeout (no pairing) |
| Parallel Search MCP | catalogue, HTTP | search/fetch PASS keyless (not in product registry) |
| Playwright official MCP | catalogue, npx | navigate/snapshot PASS (not approved in product) |
| DuckDuckGo MCP | catalogue, uvx | handshake broken (protocol) |
| In-app browser sessions | native | status/open/close PASS; navigate unwired |
| Calculator | calc_engine + service | engine PASS; 41 calc_cases PASS |
| RAG | scripts/rag.py → LM embeddings | coded; empty index; server OFF |
| Voice/image/music/video/train jobs | API capabilities | coded + envs; weights absent today; ledger history exists |
| GitHub native | gateway plugin | 5 tools PASS live (anonymous) |

## Registry truth (reconciled)
- Catalogue: 12 plugins. Product scratch registry: 10 MCP servers (8 approved+enabled; playwright off; brave-official orphan), 10 plugins installed+enabled, 13 permission rows (all allow_plugin), **0 credential rows**, 0 capability/policy rows materialized.
- Candidate config file lists 4 servers (incl. duckduckgo); hub seed installs 3 — duckduckgo reachable only via catalogue install.
- Live discovery (isolated DB, all enabled): **78 tools, 0 duplicates** — native 20, local-studio 17, shuttrr 20, colab 1, browser 4, filesystem 3, github 5, sqlite 3, terminal 1, web-fetch 2, web-search 2 (+parallel 3 / playwright 25 after isolated approval).

## Implemented-but-unexposed / exposure gaps
1. Parallel Search works backend, absent from product registry + in-app toolset (L6-EXP-001).
2. Playwright official works backend, approved=0 in product.
3. Python agent runtime exists; UI uses Swift runtime instead (two-path architecture, file 13).
4. 19 local-studio defined tools hidden by token scope filter (by design; undocumented to user — "36" claim stale).
5. Voice/image/music capabilities coded; weights missing in this environment.

## Deleted vs preserved (Part 3)
Deleted by QA: **nothing** (permission denial respected; manifest in `manifests/`, owner commands in 01). Preserved: all historical security evidence (G.1/G.2/G.3 etc.), bundles, DBs, configs, models, settings.

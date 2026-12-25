# Phase G.2 — 07 MCP Discovery and Lifecycle

Live verification 2026-12-11 on an isolated temp DB (never the protected DBs).
Probe: independent QA script mirroring the G.1 harness seeding (PluginRegistry
installs + MCPHub seed/sync), run fresh this audit — G.1's reported output was not
reused as evidence.

## Live discovery results (this audit)

| Server | Command (seeded) | initialize | tools/list (live) | Static table | Notes |
|---|---|---|---|---|---|
| `mcp-local-studio` (candidate `studio_mcp.py` v1.7.0) | `/usr/bin/python3 -I integrations/mcp/candidate/studio_mcp.py` | `ai-studio-candidate 1.7.0`, protocol `2026-07-28` | **17** tools, 4 resources, 3 prompts | 36 entries (`len(TOOLS)==36` by import) | Scope-filtered live list — see root cause below |
| `mcp-shuttrr` | `/usr/bin/python3 -I integrations/mcp/shuttrr_mcp.py` | ok, protocol `2025-06-18` | **20** tools | 20 expected | Matches expected inventory exactly |
| `mcp-colab` | env binary `colab-mcp -l logs/` | not synced this probe | — | protocol-only | Not counted as active (correct) |

Gateway `discover_tools(only_enabled=True)` on the isolated DB: **57 total =
20 native + 37 MCP, 0 duplicate names**. The 37 MCP = 17 scope-visible local-studio
tools + 20 shuttrr tools. Seven native servers expose exactly 20 tools (FS 3,
SQLite 3, terminal 1, browser 4, web-fetch 2, web-search 2, GitHub 5) —
**UI cards (28/31/32) agree with code: FS=3, GitHub=5.** Assignment §5's FS=4/GitHub=4
split is superseded by live evidence; total 20 both ways.

## Root cause of 17 vs 36 (proven, not a sync defect)

`candidate/studio_mcp.py::allowed_tools()` (line 364) filters `tools/list` by the
client token's scopes from `GET /api/whoami`:

- Server token = `candidate/config/mcp_client_token` (client `candidate-compute`).
- Its scopes (read live, value never printed): `compute:execute, compute:read,
  jobs:read, status:read`.
- Static scope counts: status:read 9 + jobs:read 3 + compute:read 3 +
  compute:execute 2 = **17** — exact match with the live list.
- The master `candidate/config/api_token` (client `local`) holds `*` but the MCP
  server deliberately never reads it (header line 5-6: "It never reads the
  production master token").

**Classification: by-design least-privilege, but a documentation/expectation defect
(G2-MCP-001, Medium).** G.1's claim "sync tools_count == 36" holds only in the
offline sandbox where `/api/whoami` is unreachable and `allowed_tools()` falls back
to the full catalog (line 368-369). On the live host the same sync returns 17.
The behaviour is secure (execute-side scope enforcement remains), but every
"36 tools" claim — G.1 report, catalogue card description (32), assignment §5 —
is false for the live seeded configuration. The 19 filtered-out tools (models:manage,
artifacts, chat/calculator/knowledge/media execution, jobs:cancel, export) are
unreachable through this server until its token scopes are widened by the owner
(never by QA).

## Lifecycle checks

| Check | Result |
|---|---|
| Server IDs / canonical IDs | `mcp__<server>__<tool>` parses; 57 discovered, 0 dup names |
| Schemas | All 17 live local-studio tools declare `additionalProperties: false`; required lists sane (e.g. `model_detail:[model_id]`, `route_model:[task]`) |
| Disabled exclusion | `discover_tools(only_enabled=True)` excludes disabled (G.1 check re-verified statically; live probe's disabled-srv pattern same code path) |
| Startup/shutdown | Fresh stdio sessions initialize + list + shutdown cleanly; hub sync spawns per sync (133–154 ms) |
| Deprecated entries | Legacy `integrations/mcp/studio_mcp.py` not seeded by `seed_local_servers` (candidate path used); catalogue inspection in §15 |
| `browser_navigate` truthfulness | `execution_capable: false` in discovery (probe PASS); UI card honest (32) |

## Verdict

Discovery/lifecycle mechanics: **PASS**. Local Studio effective inventory on the
live host: **17 of 36 tools exposed** (scope-filtered by design) — G2-MCP-001.
Shuttrr: **20/20 exact**. The "36 tools" expectation must be restated as
"36 defined, 17 exposed to the seeded candidate-compute token" everywhere it appears.

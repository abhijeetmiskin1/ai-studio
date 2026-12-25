# Phase G.2 — 15 Plugin Catalogue and Registry

Live verification 2026-12-11: catalogue read directly; install guard exercised on a
**disposable** registry DB (no real registry touched, nothing installed/enabled/
removed in the product).

## Catalogue (11 plugins, direct read)

| Plugin | Version | Tier | Notes |
|---|---|---|---|
| studio-web-fetch | 1.6.0 | verified_native | Preserved for Phase B B3 rollback compat |
| studio-web-search | 1.7.0 | verified_native | Brave adapter (key absent → honest offline) |
| studio-github | 1.7.0 | verified_native | 5 tools |
| studio-filesystem | 1.7.0 | verified_native | 3 tools |
| studio-terminal | 1.7.0 | verified_native | 1 tool |
| studio-sqlite | 1.7.0 | verified_native | 3 tools |
| local-ai-studio | 1.7.0 | verified_native | cmd → `candidate/studio_mcp.py`; `default_policy: deny`; `canonical_server_id: mcp-local-studio` |
| studio-browser | 1.7.0 | verified_native | `engine_wired: false` |
| brave-search-official | 2.0.0 | official_external | npx `@brave/brave-search-mcp-server` (optional alternative) |
| playwright-browser-official | 0.0.60 | official_external | npx `@playwright/mcp@latest --headless` (not installed by QA) |
| mcp-fetch-reference | 0.6.2 | reference_unhardened | `deprecated: true`, `disabled_by_default: true`, recommended replacement `studio-web-fetch` |

## Guard verification (live, disposable DB)

| Action | Result |
|---|---|
| `install_plugin("mcp-fetch-reference")` | **Blocked**: `ok:false, UNHARDENED_OR_DEPRECATED_PLUGIN` |
| `install_plugin("studio-browser")` (disposable) | ok — verified_native installs normally |
| Legacy `integrations/mcp/studio_mcp.py` | Header present: DEPRECATED, superseded by candidate (preserved file, zero deletions) |

Deprecated/unhardened plugins cannot become active through the registry install path.
No alternate activation path was found in the reviewed code (§21).

## UI reconciliation defects (from step 3 captures)

| ID | Finding |
|---|---|
| G2-MCP-001 (see §07) | Core Platform card description claims "36 tools" while its meta line says "7 tools"; live exposed count under seeded token scopes is **17**. Both UI numbers are wrong; neither matches defined (36) nor exposed (17). |
| FS/GitHub counts | UI cards correctly show Filesystem **3** / GitHub **5** — assignment §5's 4/4 split is the stale document, product is consistent |

## Verdict

Catalogue/registry guards: **PASS** (guard live-proven). Catalogue truthfulness:
**PARTIAL** — one card carries two mutually contradictory tool counts, both wrong
against live evidence (G2-MCP-001). Fix is documentation/metadata, owner-gated
(no QA edits under §2).

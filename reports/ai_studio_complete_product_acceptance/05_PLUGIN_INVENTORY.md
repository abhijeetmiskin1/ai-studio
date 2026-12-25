# Complete Product Acceptance — 05 Plugin Inventory (product scratch registry, read-only)

Catalogue plugins: 12. Scratch-installed: 10. Credential vault rows: 0 (presence count only). Env presence checked separately (no values read).

| Plugin | Trust | Transport | Capabilities | Scratch enabled/installed | Permissions | MCP server approved/enabled/health |
|---|---|---|---|---|---|---|
| studio-web-fetch | verified_native | stdio | fetch_url, extract_links | 1/1 | [('web_fetch', 'allow_plugin')] | 1/1/unknown |
| studio-web-search | verified_native | stdio | web_search, news_search | 1/1 | [('network_search', 'allow_plugin')] | 1/1/unknown |
| parallel-search | official_external | streamable_http | web_search, web_fetch | —/— | none | —/—/— |
| duckduckgo-mcp | community | stdio | search, fetch_content | —/— | none | —/—/— |
| studio-github | verified_native | stdio | github_repo_info, github_read_file, github_list_issues, github_list_commits, github_list_releases | 1/1 | [('github_read', 'allow_plugin')] | 1/1/unknown |
| studio-filesystem | verified_native | stdio | fs_list_dir, fs_read_file, fs_search_files | 1/1 | [('local_file_read', 'allow_plugin')] | 1/1/unknown |
| studio-terminal | verified_native | stdio | terminal_run_readonly | 1/1 | [('terminal_read_only', 'allow_plugin')] | 1/1/unknown |
| studio-sqlite | verified_native | stdio | sqlite_list_tables, sqlite_describe_table, sqlite_query_readonly | 1/1 | [('database_read', 'allow_plugin')] | 1/1/unknown |
| local-ai-studio | verified_native | stdio | list_capabilities, get_model_status, get_resource_status, list_unified_models, list_providers, calculate, compute_providers | 1/1 | [('local_file_read', 'allow_plugin')] | 1/1/unknown |
| studio-browser | verified_native | stdio | browser_status, browser_open_session, browser_navigate, browser_close_session | 1/1 | [('browser_reading', 'allow_plugin'), ('browser_navigation', 'allow_plugin')] | 1/1/unknown |
| playwright-browser-official | official_external | stdio | browser_navigate, browser_snapshot, browser_click, browser_type | 1/1 | [('browser_navigation', 'allow_plugin'), ('browser_interaction', 'allow_plugin')] | 0/0/unknown |
| mcp-fetch-reference | reference_unhardened | stdio | fetch | —/— | [('web_fetch', 'allow_plugin')] | —/—/— |

Scratch-only orphans (in registry, NOT in catalogue): brave-search-official (approved=0,enabled=0).
Catalogue-only (not in scratch registry): parallel-search, duckduckgo-mcp, mcp-fetch-reference.

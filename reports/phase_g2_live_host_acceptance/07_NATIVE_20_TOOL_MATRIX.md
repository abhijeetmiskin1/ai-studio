# 07 — Native 20-Tool Coverage Matrix

| # | Server | Tool | Classification | Reason / Evidence |
|---:|---|---|---|---|
| 1 | `studio-filesystem` | `fs_list_dir` | `LIVE PASS (Isolated)` | Executed locally against disposable temp dir via `ToolGateway` |
| 2 | `studio-filesystem` | `fs_read_file` | `LIVE PASS (Isolated)` | Verified in `test_phase_g1_mcp_gateway.py` |
| 3 | `studio-filesystem` | `fs_search_files` | `LIVE PASS (Isolated)` | Verified in `test_phase_g1_mcp_gateway.py` |
| 4 | `studio-sqlite` | `sqlite_list_tables` | `LIVE PASS (Isolated)` | Executed against disposable temp SQLite DB |
| 5 | `studio-sqlite` | `sqlite_describe_table` | `LIVE PASS (Isolated)` | Verified on standard, quoted (`"my table"`), and missing (`TABLE_NOT_FOUND`) tables |
| 6 | `studio-sqlite` | `sqlite_query_readonly` | `LIVE PASS (Isolated)` | Verified scalar `REPLACE()` + 3-layer authorizer blocks writes/DDL/PRAGMA/ATTACH/comments |
| 7 | `studio-terminal` | `terminal_run_readonly` | `LIVE PASS (Isolated)` | Verified `python_version` allowlisted execution |
| 8 | `studio-browser` | `browser_status` | `LIVE PASS (Isolated)` | Honestly reports `backend_ready: false`, `browser_runtime_unavailable` |
| 9 | `studio-browser` | `browser_open_session` | `LIVE PASS (Isolated)` | Opens isolated ephemeral session |
| 10 | `studio-browser` | `browser_navigate` | `BLOCKED BY ENVIRONMENT` | Honestly fails (`BROWSER_RUNTIME_BLOCKED` / `execution_capable: false`); no Chromium/Playwright engine wired |
| 11 | `studio-browser` | `browser_close_session` | `LIVE PASS (Isolated)` | Closes ephemeral session cleanly |
| 12 | `studio-web-fetch` | `fetch_url` | `BLOCKED BY ENVIRONMENT` | Outbound network blocked; SSRF loopback rejection (`SSRF_BLOCKED_IP`) verified offline |
| 13 | `studio-web-fetch` | `extract_links` | `BLOCKED BY ENVIRONMENT` | Outbound network blocked; SSRF loopback rejection (`SSRF_BLOCKED_IP`) verified offline |
| 14 | `studio-web-search` | `web_search` | `BLOCKED BY ENVIRONMENT` | `BRAVE_API_KEY` unset & outbound network blocked |
| 15 | `studio-web-search` | `news_search` | `BLOCKED BY ENVIRONMENT` | `BRAVE_API_KEY` unset & outbound network blocked |
| 16 | `studio-github` | `github_repo_info` | `BLOCKED BY ENVIRONMENT` | `GITHUB_TOKEN` unset & outbound network blocked; input validation verified |
| 17 | `studio-github` | `github_read_file` | `BLOCKED BY ENVIRONMENT` | `GITHUB_TOKEN` unset & outbound network blocked; input validation verified |
| 18 | `studio-github` | `github_list_issues` | `BLOCKED BY ENVIRONMENT` | `GITHUB_TOKEN` unset & outbound network blocked; input validation verified |
| 19 | `studio-github` | `github_list_commits` | `BLOCKED BY ENVIRONMENT` | `GITHUB_TOKEN` unset & outbound network blocked; input validation verified |
| 20 | `studio-github` | `github_list_releases` | `BLOCKED BY ENVIRONMENT` | `GITHUB_TOKEN` unset & outbound network blocked; input validation verified |

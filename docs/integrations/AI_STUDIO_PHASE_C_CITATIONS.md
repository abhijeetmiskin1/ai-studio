# Phase C — Source Citations & Evidence Provenance

## Source Record Schema
Every tool result returning external information produces normalized provenance entries attached to `agent_tool_executions.provenance_json` and the `LocalAgentRuntime` response:
- `source_id`: deterministic SHA-256 prefix of `canonical_url`
- `title`, `canonical_url`, `retrieved_url`, `domain`
- `published_at`, `retrieved_at` (UTC ISO-8601)
- `retrieval_method`: `brave_web_search`, `brave_news_search`, `web_fetch_full`, `github_api`
- `snippet_only`: `true` for search results, `false` once full page is fetched
- `content_sha256` & `truncated` (for fetched documents)
- `execution_id` & `request_id` (full traceability)

## Verification
- Verified in `tests/test_abc_plugin_agent_ecosystem.py` (`C3`): Search emits `snippet_only: true`, subsequent `fetch_url` upgrades the same canonical URL to `snippet_only: false` (`web_fetch_full`) without duplicating citations or fabricating URLs.

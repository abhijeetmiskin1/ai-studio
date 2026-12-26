#!/usr/bin/env python3
"""Phase A — Web Search MCP Server (`studio-web-search`, Brave Search API Adapter).

Provides structured web search and news search with:
- Provenance metadata (title, URL, snippet, provider, freshness, retrieval timestamp).
- Domain restriction, bounded count (1..10), freshness filter, and language filter.
- Honest error handling for missing/invalid credentials, rate limits (429),
  timeouts, and network unavailability. NEVER fabricates search results.
"""
from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import validate_external_url

BRAVE_WEB_ENDPOINT = "https://api.search.brave.com/res/v1/web/search"
BRAVE_NEWS_ENDPOINT = "https://api.search.brave.com/res/v1/news/search"
VALID_FRESHNESS = frozenset({"pd", "pw", "pm", "py"})


def _is_placeholder_key(val: str) -> bool:
    upper = val.strip().upper()
    if not upper:
        return True
    return (
        upper.startswith(("YOUR_", "REPLACE_", "ENTER_", "<", "TODO"))
        or "PLACEHOLDER" in upper
        or "EXAMPLE" in upper
        or "CHANGEME" in upper
        or upper in ("NONE", "NULL", "API_KEY", "BRAVE_API_KEY")
    )


def _load_brave_api_key() -> str | None:
    key = (os.environ.get("BRAVE_API_KEY") or "").strip()
    if key and not _is_placeholder_key(key):
        return key
    key_file = (os.environ.get("BRAVE_API_KEY_FILE") or "").strip()
    if key_file and Path(key_file).is_file():
        val = Path(key_file).read_text(encoding="utf-8").strip()
        return None if _is_placeholder_key(val) else val
    studio_root = os.environ.get("AI_STUDIO_ROOT")
    candidates = []
    if studio_root:
        candidates.append(Path(studio_root) / "config" / "brave_api_key")
    candidates.append(STUDIO_ROOT / "candidate" / "config" / "brave_api_key")
    candidates.append(STUDIO_ROOT / "config" / "brave_api_key")
    for cand in candidates:
        if cand.is_file():
            val = cand.read_text(encoding="utf-8").strip()
            if val and not _is_placeholder_key(val):
                return val
    return None


def normalize_brave_results(
    payload: dict[str, Any],
    query: str,
    kind: str = "web",
    retrieved_at: str | None = None,
) -> dict[str, Any]:
    """Normalize raw Brave Search API JSON into AI Studio provenance records."""
    ts = retrieved_at or datetime.now(timezone.utc).isoformat()
    raw_items = (
        (payload.get("web") or {}).get("results", [])
        if kind == "web"
        else payload.get("results", [])
    )
    seen_urls: set[str] = set()
    results: list[dict[str, Any]] = []
    for idx, item in enumerate(raw_items, start=1):
        url = str(item.get("url") or "").strip()
        if not url or url in seen_urls:
            continue
        url_check = validate_external_url(url, resolve_dns=False)
        if not url_check["ok"]:
            continue
        seen_urls.add(url)
        results.append({
            "rank": len(results) + 1,
            "title": str(item.get("title") or url).strip(),
            "url": url,
            "snippet": str(item.get("description") or item.get("snippet") or "").strip(),
            "provider": "brave_search",
            "published_at": item.get("age") or item.get("page_age"),
            "retrieved_at": ts,
            "retrieval_method": f"brave_{kind}_search",
            "source_domain": url_check["hostname"],
        })
    return {
        "ok": True,
        "query": query,
        "provider": "brave_search",
        "retrieval_mode": "live",
        "retrieved_at": ts,
        "count": len(results),
        "results": results,
    }


def execute_web_search(
    query: str,
    count: int = 5,
    freshness: str | None = None,
    domain: str | None = None,
    language: str | None = None,
    kind: str = "web",
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    q = (query or "").strip()
    if not q:
        return {"ok": False, "code": "EMPTY_QUERY", "error": "Search query must be non-empty"}
    if domain:
        clean_dom = domain.strip().lstrip(".")
        if clean_dom and f"site:{clean_dom}" not in q:
            q = f"site:{clean_dom} {q}"

    api_key = _load_brave_api_key()
    if not api_key:
        return {
            "ok": False,
            "code": "MISSING_API_KEY",
            "provider": "brave_search",
            "retrieval_mode": "unavailable",
            "error": "BRAVE_API_KEY is not configured. Add it via Plugins & Integrations -> Connected Accounts (Keychain) or BRAVE_API_KEY env var.",
            "results": [],
        }

    bounded_count = max(1, min(int(count or 5), 10))
    params: dict[str, Any] = {"q": q, "count": bounded_count}
    if freshness and freshness in VALID_FRESHNESS:
        params["freshness"] = freshness
    if language and len(language.strip()) in (2, 5):
        params["search_lang"] = language.strip().lower()

    endpoint = BRAVE_NEWS_ENDPOINT if kind == "news" else BRAVE_WEB_ENDPOINT
    full_url = f"{endpoint}?{urllib.parse.urlencode(params)}"
    req = urllib.request.Request(
        full_url,
        headers={
            "Accept": "application/json",
            "X-Subscription-Token": api_key,
            "User-Agent": "AIStudio-WebSearch/1.7",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=max(1.0, min(float(timeout_s), 20.0))) as resp:
            raw = resp.read(512 * 1024).decode("utf-8", errors="replace")
            data = json.loads(raw)
            return normalize_brave_results(data, query=q, kind=kind)
    except urllib.error.HTTPError as exc:
        if exc.code in (401, 403):
            return {"ok": False, "code": "INVALID_API_KEY", "provider": "brave_search", "error": "Brave Search rejected API credentials (401/403)", "results": []}
        if exc.code == 429:
            return {"ok": False, "code": "RATE_LIMITED", "provider": "brave_search", "error": "Brave Search rate limit exceeded (HTTP 429)", "results": []}
        return {"ok": False, "code": f"HTTP_{exc.code}", "provider": "brave_search", "error": f"Brave Search HTTP error {exc.code}", "results": []}
    except TimeoutError:
        return {"ok": False, "code": "SEARCH_TIMEOUT", "provider": "brave_search", "error": f"Search timed out after {timeout_s}s", "results": []}
    except urllib.error.URLError as exc:
        return {"ok": False, "code": "NETWORK_UNAVAILABLE", "provider": "brave_search", "error": f"Search network error: {exc.reason}", "results": []}
    except json.JSONDecodeError:
        return {"ok": False, "code": "MALFORMED_RESPONSE", "provider": "brave_search", "error": "Search provider returned malformed JSON", "results": []}


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-web-search", version="1.7.0")
    srv.register_tool(
        name="web_search",
        description="Search the public web via Brave Search API with bounded results, optional freshness/domain filters, and full source provenance.",
        input_schema={
            "type": "object",
            "properties": {
                "query": {"type": "string"},
                "count": {"type": "integer", "minimum": 1, "maximum": 10, "default": 5},
                "freshness": {"type": "string", "enum": ["pd", "pw", "pm", "py"]},
                "domain": {"type": "string"},
                "language": {"type": "string"},
            },
            "required": ["query"],
        },
        handler=lambda a: execute_web_search(
            query=str(a.get("query") or ""),
            count=int(a.get("count") or 5),
            freshness=a.get("freshness"),
            domain=a.get("domain"),
            language=a.get("language"),
            kind="web",
        ),
        annotations={"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        name="news_search",
        description="Search recent news articles via Brave Search API with provenance metadata.",
        input_schema={
            "type": "object",
            "properties": {
                "query": {"type": "string"},
                "count": {"type": "integer", "minimum": 1, "maximum": 10, "default": 5},
                "freshness": {"type": "string", "enum": ["pd", "pw", "pm", "py"]},
            },
            "required": ["query"],
        },
        handler=lambda a: execute_web_search(
            query=str(a.get("query") or ""),
            count=int(a.get("count") or 5),
            freshness=a.get("freshness"),
            kind="news",
        ),
        annotations={"readOnlyHint": True, "openWorldHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()

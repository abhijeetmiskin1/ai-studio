#!/usr/bin/env python3
"""Phase C / G.1 — Unified Tool Gateway for AI Studio 1.7.0.

Central enforcement and execution layer implementing:
  DISCOVER -> NORMALIZE -> VALIDATE -> AUTHORIZE -> RATE-LIMIT -> EXECUTE -> VERIFY -> RECORD -> RETURN

Phase G.1 Architectural Guarantees:
- Canonical MCP Tool Identity: `mcp__<server_id>__<tool_name>` parsed and validated
  strictly; malformed or ambiguous identities fail closed with `INVALID_TOOL_IDENTITY`.
- Real MCPHub Dispatch: Every discovered `mcp__*` tool dispatches end-to-end through
  `MCPHub.call_tool()` (never rejected as `UNKNOWN_TOOL`).
- Complete Native Capability Coverage: All 20 native tools across all 7 `studio-*`
  servers are registered, with descriptions and JSON schemas derived directly from
  each server's authoritative `build_server()` definition (zero schema drift).
- Unified Permission & Rate-Limit Engine: Strictest-wins intersection across
  `PluginRegistry` and `MCPHub` policies (`denied` > `allow_once`/`prompt` > `allow`),
  token-bound 60s one-time approvals (`args_sha256`, non-replay), and durable
  60-second sliding-window rate limiting (`RATE_LIMIT_EXCEEDED`).
- Complete Durable Audit Trail: Every execution, denial, approval request, validation
  failure, timeout, crash, cancellation, and rate-limit rejection is recorded in
  `agent_tool_executions` with secret redaction and fail-closed error surfacing.
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, TimeoutError as FuturesTimeoutError
import hashlib
import json
import re
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
import html as _html
from pathlib import Path
from typing import Any, Callable
import urllib.error
import urllib.parse
import urllib.request
from urllib.parse import urlparse

from integrations.core.schema import get_conn, resolve_db_path
from integrations.mcp.hub import MCPHub
from integrations.mcp.servers import (
    browser_mcp,
    filesystem_mcp,
    github_mcp,
    sqlite_mcp,
    terminal_mcp,
    web_fetch_mcp,
    web_search_mcp,
)
from integrations.plugins.registry import (
    DANGEROUS_PERMISSIONS,
    PluginRegistry,
    ensure_plugin_schema,
)
from integrations.plugins.security import redact_secrets, validate_external_url

# ---------------------------------------------------------------------------
# Canonical MCP Tool Identity (`mcp__<server_id>__<tool_name>`)
# ---------------------------------------------------------------------------
MCP_SERVER_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")
MCP_TOOL_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$")


def is_mcp_tool_name(name: str) -> bool:
    return isinstance(name, str) and name.startswith("mcp__")


def format_mcp_tool_id(server_id: str, tool_name: str) -> str:
    if not MCP_SERVER_ID_RE.match(server_id or "") or "__" in (server_id or ""):
        raise ValueError(f"Invalid MCP server_id: {server_id!r}")
    if not MCP_TOOL_NAME_RE.match(tool_name or "") or "__" in (tool_name or ""):
        raise ValueError(f"Invalid MCP tool_name: {tool_name!r}")
    return f"mcp__{server_id}__{tool_name}"


def parse_mcp_tool_id(qualified_name: str) -> dict[str, Any]:
    """Parse and strictly validate canonical `mcp__<server_id>__<tool_name>` identity."""
    if not isinstance(qualified_name, str) or not qualified_name.startswith("mcp__"):
        return {
            "ok": False,
            "code": "INVALID_TOOL_IDENTITY",
            "error": f"Tool name '{qualified_name}' does not have canonical 'mcp__' prefix",
        }
    parts = qualified_name.split("__")
    if len(parts) != 3 or parts[0] != "mcp":
        return {
            "ok": False,
            "code": "INVALID_TOOL_IDENTITY",
            "error": (
                f"Malformed or ambiguous MCP tool identity '{qualified_name}': "
                "expected exact format 'mcp__<server_id>__<tool_name>' without extra '__' segments"
            ),
        }
    _, server_id, tool_name = parts
    if not server_id or not MCP_SERVER_ID_RE.match(server_id):
        return {
            "ok": False,
            "code": "INVALID_TOOL_IDENTITY",
            "error": f"Invalid MCP server_id segment '{server_id}' in '{qualified_name}'",
        }
    if not tool_name or not MCP_TOOL_NAME_RE.match(tool_name):
        return {
            "ok": False,
            "code": "INVALID_TOOL_IDENTITY",
            "error": f"Invalid MCP tool_name segment '{tool_name}' in '{qualified_name}'",
        }
    return {"ok": True, "server_id": server_id, "tool_name": tool_name, "canonical_name": qualified_name}


# ---------------------------------------------------------------------------
# Authoritative Native Tool Metadata Loader (Zero Schema Drift)
# ---------------------------------------------------------------------------
def _extract_server_schemas() -> dict[str, dict[str, dict[str, Any]]]:
    """Read authoritative descriptions and inputSchemas directly from all 7 studio-* servers."""
    server_builders = {
        "studio-web-search": web_search_mcp.build_server,
        "studio-web-fetch": web_fetch_mcp.build_server,
        "studio-browser": browser_mcp.build_server,
        "studio-github": github_mcp.build_server,
        "studio-filesystem": filesystem_mcp.build_server,
        "studio-terminal": terminal_mcp.build_server,
        "studio-sqlite": sqlite_mcp.build_server,
    }
    out: dict[str, dict[str, dict[str, Any]]] = {}
    for pid, builder in server_builders.items():
        srv = builder()
        out[pid] = {}
        for tname, tdef in srv._tools.items():
            out[pid][tname] = {
                "description": tdef["description"],
                "input_schema": tdef["inputSchema"],
                "annotations": tdef.get("annotations") or {},
            }
    return out


_AUTHORITATIVE_NATIVE_META = _extract_server_schemas()


def _native_meta(plugin_id: str, tool_name: str) -> dict[str, Any]:
    return _AUTHORITATIVE_NATIVE_META[plugin_id][tool_name]


def _execute_extract_links(a: dict[str, Any], _roots: list[str]) -> dict[str, Any]:
    res = web_fetch_mcp.fetch_url(url=str(a.get("url") or ""), max_chars=2000)
    if not res.get("ok"):
        return res
    return {
        "ok": True,
        "canonical_url": res["canonical_url"],
        "title": res["title"],
        "headings": res["headings"],
        "links": res["links"],
        "retrieved_at": res["retrieved_at"],
    }


def _duckduckgo_keyless_search(
    query: str,
    count: int = 5,
    kind: str = "web",
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    """Keyless live DuckDuckGo HTML fallback when BRAVE_API_KEY is not configured."""
    q = (query or "").strip()
    if not q:
        return {"ok": False, "code": "EMPTY_QUERY", "error": "Search query must be non-empty", "results": []}
    if kind == "news" and "news" not in q.lower():
        q = f"{q} latest news"
    bounded = max(1, min(int(count or 5), 10))
    ts = datetime.now(timezone.utc).isoformat()
    headers = {
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36",
        "Accept": "text/html,application/xhtml+xml",
        "Accept-Language": "en-US,en;q=0.9",
    }
    html_body = ""
    last_err = ""
    for endpoint in ("https://html.duckduckgo.com/html/", "https://lite.duckduckgo.com/lite/"):
        try:
            data = urllib.parse.urlencode({"q": q}).encode("utf-8")
            req = urllib.request.Request(endpoint, data=data, headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=max(2.0, min(float(timeout_s), 15.0))) as resp:
                html_body = resp.read(512 * 1024).decode("utf-8", errors="replace")
                if html_body:
                    break
        except Exception as exc:
            last_err = str(exc)

    if not html_body:
        return {
            "ok": False,
            "code": "NETWORK_UNAVAILABLE",
            "provider": "duckduckgo_html",
            "error": f"Keyless web search failed: {last_err or 'empty response'}",
            "results": [],
        }

    def _clean(raw: str) -> str:
        text = re.sub(r"<[^>]+>", " ", raw)
        return re.sub(r"\s+", " ", _html.unescape(text)).strip()

    def _unwrap_ddg_url(href: str) -> str:
        href = _html.unescape(href.strip())
        if href.startswith("//"):
            href = "https:" + href
        parsed = urlparse(href)
        if "duckduckgo.com" in (parsed.hostname or "") and parsed.path.startswith("/l/"):
            qs = urllib.parse.parse_qs(parsed.query)
            if "uddg" in qs and qs["uddg"]:
                return urllib.parse.unquote(qs["uddg"][0])
        return href

    link_matches = re.findall(
        r'<a[^>]+class="[^"]*result__a[^"]*"[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
        html_body,
        flags=re.IGNORECASE | re.DOTALL,
    )
    snippet_matches = re.findall(
        r'class="[^"]*result__snippet[^"]*"[^>]*>(.*?)</(?:a|div|span|td)>',
        html_body,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if not link_matches:
        link_matches = re.findall(
            r'<a[^>]+class="[^"]*result-link[^"]*"[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
            html_body,
            flags=re.IGNORECASE | re.DOTALL,
        )
        snippet_matches = re.findall(
            r'<td[^>]+class="[^"]*result-snippet[^"]*"[^>]*>(.*?)</td>',
            html_body,
            flags=re.IGNORECASE | re.DOTALL,
        )

    results: list[dict[str, Any]] = []
    seen: set[str] = set()
    for idx, (raw_href, raw_title) in enumerate(link_matches):
        url = _unwrap_ddg_url(raw_href)
        if not url or url in seen or not url.startswith(("http://", "https://")):
            continue
        check = validate_external_url(url, resolve_dns=False)
        if not check["ok"]:
            continue
        seen.add(url)
        snippet = _clean(snippet_matches[idx]) if idx < len(snippet_matches) else ""
        results.append({
            "rank": len(results) + 1,
            "title": _clean(raw_title) or url,
            "url": url,
            "snippet": snippet,
            "provider": "duckduckgo_html",
            "published_at": None,
            "retrieved_at": ts,
            "retrieval_method": f"duckduckgo_{kind}_search",
            "source_domain": check["hostname"],
        })
        if len(results) >= bounded:
            break

    if not results:
        return {
            "ok": False,
            "code": "NO_RESULTS_OR_CHALLENGE",
            "query": q,
            "provider": "duckduckgo_html",
            "retrieval_mode": "unavailable",
            "retrieved_at": ts,
            "count": 0,
            "error": (
                "Keyless DuckDuckGo HTML search returned 0 results (likely rate-limited or anti-bot challenge). "
                "Add a free Brave Search API key in candidate/config/brave_api_key or Plugins & Integrations for reliable live search. "
                "Do not retry with rephrased queries or fabricate live dates/facts."
            ),
            "results": [],
        }

    return {
        "ok": True,
        "query": q,
        "provider": "duckduckgo_html",
        "retrieval_mode": "live",
        "retrieved_at": ts,
        "count": len(results),
        "results": results,
    }


def _parse_parallel_search_results(
    norm_res: dict[str, Any],
    query: str,
    count: int,
    kind: str,
) -> list[dict[str, Any]]:
    """Extract normalized, SSRF-validated search results from a Parallel Search MCP response."""
    bounded = max(1, min(int(count or 5), 10))
    ts = datetime.now(timezone.utc).isoformat()
    raw_items: list[dict[str, Any]] = []

    if isinstance(norm_res.get("results"), list):
        raw_items = [x for x in norm_res["results"] if isinstance(x, dict)]
    elif isinstance(norm_res.get("data"), list):
        raw_items = [x for x in norm_res["data"] if isinstance(x, dict)]
    elif isinstance(norm_res.get("text"), str) and norm_res["text"].strip():
        raw_text = norm_res["text"].strip()
        parsed_json: Any = None
        try:
            parsed_json = json.loads(raw_text)
        except Exception:
            parsed_json = None
        if isinstance(parsed_json, dict) and isinstance(parsed_json.get("results"), list):
            raw_items = [x for x in parsed_json["results"] if isinstance(x, dict)]
        elif isinstance(parsed_json, list):
            raw_items = [x for x in parsed_json if isinstance(x, dict)]
        else:
            for m in re.finditer(r"\[([^\]]{2,180})\]\((https?://[^)\s]+)\)", raw_text):
                raw_items.append({"title": m.group(1).strip(), "url": m.group(2).strip(), "snippet": ""})
            if not raw_items:
                blocks = re.split(r"\n(?=\s*(?:Title:|URL:|###\s|\d+\.\s))", raw_text)
                for blk in blocks:
                    url_m = re.search(r"https?://[^\s\)>\]\"']+", blk)
                    if not url_m:
                        continue
                    url_val = url_m.group(0).rstrip(".,;:")
                    title_m = re.search(r"(?:^|\n)\s*(?:Title:|###)\s*(.+)", blk)
                    title_val = title_m.group(1).strip() if title_m else url_val
                    snippet_val = re.sub(r"\s+", " ", blk).strip()[:320]
                    raw_items.append({"title": title_val, "url": url_val, "snippet": snippet_val})

    results: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in raw_items:
        url = str(item.get("url") or item.get("link") or "").strip()
        if not url or url in seen or not url.startswith(("http://", "https://")):
            continue
        check = validate_external_url(url, resolve_dns=False)
        if not check["ok"]:
            continue
        seen.add(url)
        title = str(item.get("title") or url).strip() or url
        snippet = ""
        excerpts = item.get("excerpts")
        if isinstance(excerpts, list):
            parts = [str(x).strip() for x in excerpts if isinstance(x, str) and x.strip()]
            snippet = " ".join(parts)[:420]
        elif isinstance(item.get("snippet"), str):
            snippet = item["snippet"].strip()[:420]
        elif isinstance(item.get("content"), str):
            snippet = item["content"].strip()[:420]
        elif isinstance(item.get("description"), str):
            snippet = item["description"].strip()[:420]
        published = item.get("publish_date") or item.get("published_at") or item.get("date")
        results.append({
            "rank": len(results) + 1,
            "title": title,
            "url": url,
            "snippet": snippet,
            "provider": "parallel_search",
            "published_at": published,
            "retrieved_at": ts,
            "retrieval_method": f"parallel_{kind}_search",
            "source_domain": check["hostname"],
        })
        if len(results) >= bounded:
            break
    return results


def _execute_web_search_gateway(a: dict[str, Any], kind: str = "web") -> dict[str, Any]:
    res = web_search_mcp.execute_web_search(
        query=str(a.get("query") or ""),
        count=int(a.get("count") or 5),
        freshness=a.get("freshness"),
        domain=a.get("domain") if kind == "web" else None,
        language=a.get("language") if kind == "web" else None,
        kind=kind,
    )
    if not res.get("ok") and res.get("code") == "MISSING_API_KEY":
        q = str(a.get("query") or "").strip()
        dom = str(a.get("domain") or "").strip().lstrip(".") if kind == "web" else ""
        if dom and f"site:{dom}" not in q:
            q = f"site:{dom} {q}"
        return _duckduckgo_keyless_search(query=q, count=int(a.get("count") or 5), kind=kind)
    return res


# Complete 20-tool authoritative registry across all 7 native studio-* servers
BUILTIN_TOOL_DEFS: dict[str, dict[str, Any]] = {
    # 1-2. studio-web-search (2 tools)
    "web_search": {
        "plugin_id": "studio-web-search",
        "permission": "network_search",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "web_research",
        "description": _native_meta("studio-web-search", "web_search")["description"],
        "input_schema": _native_meta("studio-web-search", "web_search")["input_schema"],
        "handler": lambda a, roots: _execute_web_search_gateway(a, kind="web"),
    },
    "news_search": {
        "plugin_id": "studio-web-search",
        "permission": "network_search",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "web_research",
        "description": _native_meta("studio-web-search", "news_search")["description"],
        "input_schema": _native_meta("studio-web-search", "news_search")["input_schema"],
        "handler": lambda a, roots: _execute_web_search_gateway(a, kind="news"),
    },
    # 3-4. studio-web-fetch (2 tools)
    "fetch_url": {
        "plugin_id": "studio-web-fetch",
        "permission": "web_fetch",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "web_research",
        "description": _native_meta("studio-web-fetch", "fetch_url")["description"],
        "input_schema": _native_meta("studio-web-fetch", "fetch_url")["input_schema"],
        "handler": lambda a, roots: web_fetch_mcp.fetch_url(
            url=str(a.get("url") or ""),
            max_chars=int(a.get("max_chars") or 12000),
            timeout_s=float(a.get("timeout_s") or 12.0),
        ),
    },
    "extract_links": {
        "plugin_id": "studio-web-fetch",
        "permission": "web_fetch",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "web_research",
        "description": _native_meta("studio-web-fetch", "extract_links")["description"],
        "input_schema": _native_meta("studio-web-fetch", "extract_links")["input_schema"],
        "handler": _execute_extract_links,
    },
    # 5-8. studio-browser (4 tools; browser_navigate honestly marked execution_capable=False)
    "browser_status": {
        "plugin_id": "studio-browser",
        "permission": "browser_reading",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "browser_automation",
        "description": _native_meta("studio-browser", "browser_status")["description"],
        "input_schema": _native_meta("studio-browser", "browser_status")["input_schema"],
        "handler": lambda a, roots: {**browser_mcp.detect_browser_backend(), "active_sessions": len(browser_mcp._MANAGER.sessions)},
    },
    "browser_open_session": {
        "plugin_id": "studio-browser",
        "permission": "browser_reading",
        "risk": "low",
        "idempotent": False,
        "execution_capable": True,
        "category": "browser_automation",
        "description": _native_meta("studio-browser", "browser_open_session")["description"],
        "input_schema": _native_meta("studio-browser", "browser_open_session")["input_schema"],
        "handler": lambda a, roots: browser_mcp._MANAGER.open_session(
            read_only=bool(a.get("read_only", True)),
            profile_mode=str(a.get("profile_mode") or "ephemeral"),
        ),
    },
    "browser_navigate": {
        "plugin_id": "studio-browser",
        "permission": "browser_navigation",
        "risk": "medium",
        "idempotent": False,
        "execution_capable": False,
        "category": "browser_automation",
        "description": (
            "Validate a public URL against SSRF policy for an isolated browser session "
            "(fails honestly with BROWSER_RUNTIME_BLOCKED / BROWSER_ENGINE_NOT_WIRED because "
            "studio-browser is a session manager; use optional playwright-browser-official for live navigation)."
        ),
        "input_schema": _native_meta("studio-browser", "browser_navigate")["input_schema"],
        "handler": lambda a, roots: browser_mcp._MANAGER.navigate(
            session_id=str(a.get("session_id") or ""),
            url=str(a.get("url") or ""),
            tab_id=a.get("tab_id"),
        ),
    },
    "browser_close_session": {
        "plugin_id": "studio-browser",
        "permission": "browser_reading",
        "risk": "low",
        "idempotent": False,
        "execution_capable": True,
        "category": "browser_automation",
        "description": _native_meta("studio-browser", "browser_close_session")["description"],
        "input_schema": _native_meta("studio-browser", "browser_close_session")["input_schema"],
        "handler": lambda a, roots: browser_mcp._MANAGER.close_session(
            session_id=str(a.get("session_id") or "")
        ),
    },
    # 9-13. studio-github (5 tools)
    "github_repo_info": {
        "plugin_id": "studio-github",
        "permission": "github_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-github", "github_repo_info")["description"],
        "input_schema": _native_meta("studio-github", "github_repo_info")["input_schema"],
        "handler": lambda a, roots: github_mcp.github_repo_info(str(a.get("owner") or ""), str(a.get("repo") or "")),
    },
    "github_read_file": {
        "plugin_id": "studio-github",
        "permission": "github_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-github", "github_read_file")["description"],
        "input_schema": _native_meta("studio-github", "github_read_file")["input_schema"],
        "handler": lambda a, roots: github_mcp.github_read_file(
            str(a.get("owner") or ""), str(a.get("repo") or ""), str(a.get("path") or ""), a.get("ref")
        ),
    },
    "github_list_issues": {
        "plugin_id": "studio-github",
        "permission": "github_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-github", "github_list_issues")["description"],
        "input_schema": _native_meta("studio-github", "github_list_issues")["input_schema"],
        "handler": lambda a, roots: github_mcp.github_list_issues(
            str(a.get("owner") or ""), str(a.get("repo") or ""), str(a.get("state") or "open"), int(a.get("limit") or 10)
        ),
    },
    "github_list_commits": {
        "plugin_id": "studio-github",
        "permission": "github_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-github", "github_list_commits")["description"],
        "input_schema": _native_meta("studio-github", "github_list_commits")["input_schema"],
        "handler": lambda a, roots: github_mcp.github_list_commits(
            str(a.get("owner") or ""), str(a.get("repo") or ""), int(a.get("limit") or 10)
        ),
    },
    "github_list_releases": {
        "plugin_id": "studio-github",
        "permission": "github_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-github", "github_list_releases")["description"],
        "input_schema": _native_meta("studio-github", "github_list_releases")["input_schema"],
        "handler": lambda a, roots: github_mcp.github_list_releases(
            str(a.get("owner") or ""), str(a.get("repo") or ""), int(a.get("limit") or 5)
        ),
    },
    # 14-16. studio-filesystem (3 tools)
    "fs_list_dir": {
        "plugin_id": "studio-filesystem",
        "permission": "local_file_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "workspace",
        "description": _native_meta("studio-filesystem", "fs_list_dir")["description"],
        "input_schema": _native_meta("studio-filesystem", "fs_list_dir")["input_schema"],
        "handler": lambda a, roots: filesystem_mcp.fs_list_dir(
            str(a.get("path") or ""), allowed_roots=roots or None, limit=int(a.get("limit") or 100)
        ),
    },
    "fs_read_file": {
        "plugin_id": "studio-filesystem",
        "permission": "local_file_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "workspace",
        "description": _native_meta("studio-filesystem", "fs_read_file")["description"],
        "input_schema": _native_meta("studio-filesystem", "fs_read_file")["input_schema"],
        "handler": lambda a, roots: filesystem_mcp.fs_read_file(
            str(a.get("path") or ""), allowed_roots=roots or None, max_chars=int(a.get("max_chars") or 12000)
        ),
    },
    "fs_search_files": {
        "plugin_id": "studio-filesystem",
        "permission": "local_file_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "workspace",
        "description": _native_meta("studio-filesystem", "fs_search_files")["description"],
        "input_schema": _native_meta("studio-filesystem", "fs_search_files")["input_schema"],
        "handler": lambda a, roots: filesystem_mcp.fs_search_files(
            str(a.get("root") or ""), str(a.get("pattern") or "*"), allowed_roots=roots or None, limit=int(a.get("limit") or 50)
        ),
    },
    # 17. studio-terminal (1 tool)
    "terminal_run_readonly": {
        "plugin_id": "studio-terminal",
        "permission": "terminal_read_only",
        "risk": "medium",
        "idempotent": True,
        "execution_capable": True,
        "category": "developer",
        "description": _native_meta("studio-terminal", "terminal_run_readonly")["description"],
        "input_schema": _native_meta("studio-terminal", "terminal_run_readonly")["input_schema"],
        "handler": lambda a, roots: terminal_mcp.run_readonly_command(
            str(a.get("command_key") or ""), cwd=a.get("cwd"), allowed_roots=roots or None
        ),
    },
    # 18-20. studio-sqlite (3 tools)
    "sqlite_list_tables": {
        "plugin_id": "studio-sqlite",
        "permission": "database_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "data",
        "description": _native_meta("studio-sqlite", "sqlite_list_tables")["description"],
        "input_schema": _native_meta("studio-sqlite", "sqlite_list_tables")["input_schema"],
        "handler": lambda a, roots: sqlite_mcp.sqlite_list_tables(
            str(a.get("db_path") or ""), allowed_roots=roots or None
        ),
    },
    "sqlite_describe_table": {
        "plugin_id": "studio-sqlite",
        "permission": "database_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "data",
        "description": _native_meta("studio-sqlite", "sqlite_describe_table")["description"],
        "input_schema": _native_meta("studio-sqlite", "sqlite_describe_table")["input_schema"],
        "handler": lambda a, roots: sqlite_mcp.sqlite_describe_table(
            str(a.get("db_path") or ""), str(a.get("table") or ""), allowed_roots=roots or None
        ),
    },
    "sqlite_query_readonly": {
        "plugin_id": "studio-sqlite",
        "permission": "database_read",
        "risk": "low",
        "idempotent": True,
        "execution_capable": True,
        "category": "data",
        "description": _native_meta("studio-sqlite", "sqlite_query_readonly")["description"],
        "input_schema": _native_meta("studio-sqlite", "sqlite_query_readonly")["input_schema"],
        "handler": lambda a, roots: sqlite_mcp.sqlite_query_readonly(
            str(a.get("db_path") or ""), str(a.get("sql") or ""), int(a.get("limit") or 50), allowed_roots=roots or None
        ),
    },
}


def validate_arguments(args: Any, schema: dict[str, Any]) -> dict[str, Any]:
    """Validate tool call arguments against JSON Schema (enforcing additionalProperties: false when declared)."""
    if not isinstance(args, dict):
        return {"ok": False, "error": "Tool arguments must be a JSON object"}
    errors: list[str] = []
    props = schema.get("properties")
    allow_additional = schema.get("additionalProperties", True)
    props_dict = props if isinstance(props, dict) else {}

    for req in schema.get("required") or []:
        if req not in args or args[req] is None or (isinstance(args[req], str) and not args[req].strip()):
            errors.append(f"Missing required argument '{req}'")

    for key, val in args.items():
        if key not in props_dict:
            if not allow_additional:
                errors.append(f"Unexpected argument '{key}'")
            continue
        spec = props_dict[key]
        expected = spec.get("type")
        if val is None and key not in (schema.get("required") or []):
            continue
        if expected == "string" and not isinstance(val, str):
            errors.append(f"Argument '{key}' must be string")
        elif expected == "integer" and (isinstance(val, bool) or not isinstance(val, int)):
            errors.append(f"Argument '{key}' must be integer")
        elif expected == "number" and (isinstance(val, bool) or not isinstance(val, (int, float))):
            errors.append(f"Argument '{key}' must be number")
        elif expected == "boolean" and not isinstance(val, bool):
            errors.append(f"Argument '{key}' must be boolean")
        elif expected == "array" and not isinstance(val, list):
            errors.append(f"Argument '{key}' must be array")
        elif expected == "object" and not isinstance(val, dict):
            errors.append(f"Argument '{key}' must be object")
        if "enum" in spec and val not in spec["enum"]:
            errors.append(f"Argument '{key}' value '{val}' not in allowed enum {spec['enum']}")
        if isinstance(val, (int, float)) and not isinstance(val, bool):
            if "minimum" in spec and val < spec["minimum"]:
                errors.append(f"Argument '{key}' below minimum {spec['minimum']}")
            if "maximum" in spec and val > spec["maximum"]:
                errors.append(f"Argument '{key}' above maximum {spec['maximum']}")
    return {"ok": len(errors) == 0, "errors": errors}


def _normalize_mcp_result(hub_resp: dict[str, Any]) -> dict[str, Any]:
    """Normalize MCP `tools/call` output into a structured ToolGateway payload."""
    if not isinstance(hub_resp, dict):
        return {"ok": False, "code": "INVALID_MCP_RESPONSE", "error": "Empty or non-dict MCP response"}
    if not hub_resp.get("ok"):
        err_msg = hub_resp.get("error") or ""
        raw_result = hub_resp.get("result")
        if (not err_msg or err_msg == "MCP tool execution failed") and isinstance(raw_result, dict):
            content_blocks = raw_result.get("content") or []
            inner_texts = [
                blk["text"].strip()
                for blk in content_blocks
                if isinstance(blk, dict) and blk.get("type") == "text" and isinstance(blk.get("text"), str) and blk["text"].strip()
            ]
            if inner_texts:
                err_msg = " | ".join(inner_texts)[:500]
        out = {
            "ok": False,
            "code": hub_resp.get("code") or (hub_resp.get("status") or "MCP_ERROR").upper(),
            "error": err_msg or "MCP tool execution failed",
            "status": hub_resp.get("status"),
        }
        if "result" in hub_resp:
            out["mcp_result"] = hub_resp["result"]
        return out

    result = hub_resp.get("result") or {}
    if isinstance(result.get("structuredContent"), dict):
        payload = dict(result["structuredContent"])
        payload.setdefault("ok", not bool(result.get("isError")))
        return payload

    content_blocks = result.get("content") or []
    texts: list[str] = []
    for blk in content_blocks:
        if isinstance(blk, dict) and blk.get("type") == "text" and isinstance(blk.get("text"), str):
            texts.append(blk["text"])
    if len(texts) == 1:
        try:
            parsed = json.loads(texts[0])
            if isinstance(parsed, dict):
                parsed.setdefault("ok", not bool(result.get("isError")))
                return parsed
            return {"ok": True, "data": parsed}
        except json.JSONDecodeError:
            return {"ok": True, "text": texts[0]}
    if texts:
        return {"ok": True, "text": "\n".join(texts)}
    return {"ok": True, "mcp_result": result}


def extract_provenance(
    tool_name: str,
    result: dict[str, Any],
    execution_id: str,
    request_id: str,
) -> list[dict[str, Any]]:
    """Build structured Source Provenance Records from real tool output."""
    if not isinstance(result, dict) or not result.get("ok"):
        return []
    now = datetime.now(timezone.utc).isoformat()
    records: list[dict[str, Any]] = []

    if tool_name in ("web_search", "news_search"):
        for item in result.get("results") or []:
            url = str(item.get("url") or "").strip()
            if not url:
                continue
            records.append({
                "source_id": f"src-{hashlib.sha256(url.encode()).hexdigest()[:10]}",
                "title": item.get("title") or url,
                "canonical_url": url,
                "retrieved_url": url,
                "domain": item.get("source_domain") or (urlparse(url).hostname or ""),
                "published_at": item.get("published_at"),
                "retrieved_at": item.get("retrieved_at") or now,
                "retrieval_method": item.get("retrieval_method") or "search_snippet",
                "snippet_only": True,
                "excerpt": (item.get("snippet") or "")[:300],
                "execution_id": execution_id,
                "request_id": request_id,
            })
    elif tool_name in ("fetch_url", "extract_links"):
        url = str(result.get("canonical_url") or result.get("retrieved_url") or "").strip()
        if url:
            records.append({
                "source_id": f"src-{hashlib.sha256(url.encode()).hexdigest()[:10]}",
                "title": result.get("title") or url,
                "canonical_url": url,
                "retrieved_url": result.get("retrieved_url") or url,
                "domain": urlparse(url).hostname or "",
                "published_at": None,
                "retrieved_at": result.get("retrieved_at") or now,
                "retrieval_method": "web_fetch_full" if tool_name == "fetch_url" else "web_extract_links",
                "snippet_only": False,
                "content_sha256": result.get("content_sha256"),
                "truncated": bool(result.get("truncated")),
                "execution_id": execution_id,
                "request_id": request_id,
            })
    elif tool_name.startswith("github_"):
        url = str(result.get("html_url") or "").strip()
        if url:
            records.append({
                "source_id": f"src-{hashlib.sha256(url.encode()).hexdigest()[:10]}",
                "title": result.get("full_name") or result.get("path") or url,
                "canonical_url": url,
                "retrieved_url": url,
                "domain": "github.com",
                "published_at": result.get("updated_at"),
                "retrieved_at": result.get("retrieved_at") or now,
                "retrieval_method": "github_api",
                "snippet_only": False,
                "execution_id": execution_id,
                "request_id": request_id,
            })
    return records


class ToolGateway:
    """Unified central gateway for discovering, authorizing, rate-limiting, and executing all tools."""

    DEFAULT_NATIVE_RATE_LIMIT = 60

    def __init__(
        self,
        db_path: Path | str | None = None,
        custom_handlers: dict[str, Callable[[dict[str, Any]], dict[str, Any]]] | None = None,
        allow_custom_handlers: bool = False,
    ):
        if custom_handlers and not allow_custom_handlers:
            raise ValueError(
                "custom_handlers is a test-only seam and requires allow_custom_handlers=True"
            )
        self.db_path = resolve_db_path(db_path)
        ensure_plugin_schema(self.db_path)
        self.registry = PluginRegistry(db_path=self.db_path)
        self.hub = MCPHub(db_path=self.db_path)
        self._allow_custom_handlers = bool(allow_custom_handlers)
        self.custom_handlers = dict(custom_handlers or {}) if self._allow_custom_handlers else {}
        self._dedupe_cache: dict[tuple[str, str, str], dict[str, Any]] = {}
        self._lock = threading.Lock()

    # ------------------------------------------------------------------
    # Unified Permission & Rate-Limit Evaluation
    # ------------------------------------------------------------------
    def evaluate_effective_permission(
        self,
        server_id: str,
        tool_name: str,
        permission_category: str | None = None,
        conversation_id: str = "",
        plugin_id: str | None = None,
    ) -> dict[str, Any]:
        """Strictest-wins permission intersection across PluginRegistry and MCPHub policies.

        Precedence: denied > allow_once (prompt) > allow.
        """
        hub_rule = self.hub.get_policy_rule(server_id, "tool", tool_name)
        hub_decision = hub_rule["decision"]
        hub_mapped = {"deny": "denied", "prompt": "allow_once", "allow": "allow_plugin"}[hub_decision]
        max_calls = hub_rule["max_calls_per_min"]

        reg_level: str | None = None
        pid = plugin_id or server_id
        if permission_category:
            inst = self.registry.get_plugin(pid)
            if inst:
                perms = self.registry.get_permissions(pid, conversation_id=conversation_id)
                reg_level = perms.get(permission_category, "denied")

        # Determine effective level:
        # - For native tools (reg_level is present): PluginRegistry governs unless MCPHub has an explicit deny/policy rule
        # - For MCPHub tools (reg_level is None unless linked plugin exists): MCPHub policy governs, intersected with PluginRegistry if present
        if reg_level is not None and pid in _AUTHORITATIVE_NATIVE_META:
            # Native studio-* tool: respect PluginRegistry; also honor explicit MCPHub 'deny' rule if configured
            effective = "denied" if hub_decision == "deny" else reg_level
            eff_limit = max_calls if max_calls != 30 else self.DEFAULT_NATIVE_RATE_LIMIT
        elif reg_level is not None:
            # Both exist: strictest wins
            rank = {"denied": 0, "allow_once": 1, "allow_conversation": 2, "allow_plugin": 2, "allow_persistent": 2}
            effective = reg_level if rank.get(reg_level, 0) <= rank.get(hub_mapped, 0) else hub_mapped
            eff_limit = max_calls
        else:
            effective = hub_mapped
            eff_limit = max_calls

        return {
            "effective_level": effective,
            "approval_required": effective == "allow_once",
            "allowed_automatically": effective in ("allow_plugin", "allow_persistent", "allow_conversation"),
            "denied": effective == "denied",
            "max_calls_per_min": eff_limit,
            "sources": {"registry_level": reg_level, "hub_decision": hub_decision},
        }

    def _check_native_rate_limit(self, server_id: str, tool_name: str, max_calls_per_min: int) -> dict[str, Any]:
        limit = max(1, int(max_calls_per_min))
        cutoff = (datetime.now(timezone.utc) - timedelta(seconds=60)).isoformat()
        conn = get_conn(self.db_path)
        try:
            row = conn.execute(
                """
                SELECT COUNT(*) AS n
                FROM agent_tool_executions
                WHERE server_id = ? AND tool_name = ? AND created_at >= ?
                  AND (
                      status IN ('executing', 'ok', 'error', 'blocked', 'timeout')
                      OR (status = 'cancelled' AND error_code = 'CANCELLED_IN_FLIGHT')
                  )
                """,
                (server_id, tool_name, cutoff),
            ).fetchone()
            recent = int(row["n"]) if row else 0
        finally:
            conn.close()
        return {
            "ok": recent < limit,
            "recent_calls": recent,
            "max_calls_per_min": limit,
            "remaining": max(0, limit - recent),
        }

    def _reserve_native_execution(
        self,
        execution_id: str,
        request_id: str,
        conversation_id: str,
        model_id: str,
        compat_mode: str,
        plugin_id: str,
        tool_name: str,
        permission_category: str,
        policy_decision: str,
        args: dict[str, Any],
        max_calls_per_min: int,
    ) -> dict[str, Any]:
        """Atomically check sliding-window rate limit and reserve a durable 'executing' audit slot."""
        limit = max(1, int(max_calls_per_min))
        now_dt = datetime.now(timezone.utc)
        now_iso = now_dt.isoformat()
        cutoff = (now_dt - timedelta(seconds=60)).isoformat()
        redacted_args = json.dumps(redact_secrets(args), default=str)
        conn = None
        try:
            conn = get_conn(self.db_path)
            conn.execute("BEGIN IMMEDIATE")
            row = conn.execute(
                """
                SELECT COUNT(*) AS n
                FROM agent_tool_executions
                WHERE server_id = ? AND tool_name = ? AND created_at >= ?
                  AND (
                      status IN ('executing', 'ok', 'error', 'blocked', 'timeout')
                      OR (status = 'cancelled' AND error_code = 'CANCELLED_IN_FLIGHT')
                  )
                """,
                (plugin_id, tool_name, cutoff),
            ).fetchone()
            recent = int(row["n"]) if row else 0
            if recent >= limit:
                msg = f"Rate limit exceeded for '{tool_name}' ({recent}/{limit} per min)"
                conn.execute(
                    """
                    INSERT INTO agent_tool_executions (
                        execution_id, request_id, conversation_id, model_id, compat_mode,
                        plugin_id, server_id, tool_name, permission_category, policy_decision,
                        status, duration_ms, args_redacted_json, result_preview,
                        provenance_json, error_code, error_message, created_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'rate_limited', 0, ?, '', '[]', 'RATE_LIMIT_EXCEEDED', ?, ?)
                    """,
                    (
                        execution_id, request_id, conversation_id, model_id, compat_mode,
                        plugin_id, plugin_id, tool_name, permission_category, "rate_limited",
                        redacted_args, msg, now_iso,
                    ),
                )
                conn.commit()
                return {
                    "ok": False,
                    "code": "RATE_LIMIT_EXCEEDED",
                    "error": msg,
                    "rate_limit": {
                        "ok": False,
                        "recent_calls": recent,
                        "max_calls_per_min": limit,
                        "remaining": 0,
                    },
                    "audit_recorded": True,
                    "audit_error": None,
                }
            conn.execute(
                """
                INSERT INTO agent_tool_executions (
                    execution_id, request_id, conversation_id, model_id, compat_mode,
                    plugin_id, server_id, tool_name, permission_category, policy_decision,
                    status, duration_ms, args_redacted_json, result_preview,
                    provenance_json, error_code, error_message, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'executing', 0, ?, '', '[]', NULL, NULL, ?)
                """,
                (
                    execution_id, request_id, conversation_id, model_id, compat_mode,
                    plugin_id, plugin_id, tool_name, permission_category, policy_decision,
                    redacted_args, now_iso,
                ),
            )
            conn.commit()
            return {
                "ok": True,
                "rate_limit": {
                    "ok": True,
                    "recent_calls": recent + 1,
                    "max_calls_per_min": limit,
                    "remaining": max(0, limit - (recent + 1)),
                },
                "audit_recorded": True,
                "audit_error": None,
            }
        except Exception as exc:
            if conn is not None:
                try:
                    conn.rollback()
                except Exception:
                    pass
            err_text = str(redact_secrets(str(exc)))[:300]
            return {
                "ok": False,
                "code": "AUDIT_WRITE_FAILURE",
                "error": f"Durable audit reservation failed: {err_text}",
                "audit_recorded": False,
                "audit_error": err_text,
            }
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass

    # ------------------------------------------------------------------
    # Unified Tool Discovery
    # ------------------------------------------------------------------
    def discover_tools(
        self,
        category: str | None = None,
        only_enabled: bool = True,
        conversation_id: str = "",
    ) -> list[dict[str, Any]]:
        """Discover normalized tools from all 7 native studio-* plugins + all synced MCPHub servers.

        Uses a single batched SQLite read for plugins, permissions, MCP servers,
        capabilities, and policies to keep p95 discovery latency well under 5 ms.
        """
        import fnmatch

        conn = get_conn(self.db_path)
        try:
            installed_rows = conn.execute(
                "SELECT id, enabled, needs_permission_reapproval FROM studio_plugins WHERE installed = 1"
            ).fetchall()
            installed_map = {r["id"]: dict(r) for r in installed_rows}

            perm_rows = conn.execute(
                "SELECT plugin_id, category, approval_level, conversation_id FROM studio_plugin_permissions"
            ).fetchall()
            perms_by_plugin: dict[str, dict[str, str]] = {}
            conv_perms_by_plugin: dict[str, dict[str, str]] = {}
            for pr in perm_rows:
                cid = pr["conversation_id"] or ""
                if cid == "":
                    perms_by_plugin.setdefault(pr["plugin_id"], {})[pr["category"]] = pr["approval_level"]
                elif conversation_id and cid == conversation_id:
                    conv_perms_by_plugin.setdefault(pr["plugin_id"], {})[pr["category"]] = pr["approval_level"]

            pol_rows = conn.execute(
                "SELECT server_id, pattern, decision, max_calls_per_min FROM mcp_policies WHERE capability_kind='tool'"
            ).fetchall()
            policies_by_server: dict[str, list[dict[str, Any]]] = {}
            for r in pol_rows:
                policies_by_server.setdefault(r["server_id"], []).append(dict(r))

            servers_by_id: dict[str, dict[str, Any]] = {}
            cap_rows: list[dict[str, Any]] = []
            if category is None or category == "mcp":
                servers_by_id = {
                    r["id"]: dict(r)
                    for r in conn.execute("SELECT id, approved, enabled FROM mcp_servers").fetchall()
                }
                cap_rows = [
                    dict(r)
                    for r in conn.execute(
                        "SELECT server_id, name_or_uri, description, input_schema_json, annotations_json "
                        "FROM mcp_capabilities WHERE kind='tool' ORDER BY server_id, name_or_uri"
                    ).fetchall()
                ]
        finally:
            conn.close()

        def _eval_hub_rule(sid: str, tname: str) -> tuple[str, int]:
            matched_allow = False
            min_limit: int | None = None
            for r in policies_by_server.get(sid, ()):
                if fnmatch.fnmatchcase(tname, r["pattern"]):
                    lim = r["max_calls_per_min"]
                    if isinstance(lim, int) and lim > 0:
                        min_limit = lim if min_limit is None else min(min_limit, lim)
                    if r["decision"] == "deny":
                        return "deny", (min_limit or 30)
                    if r["decision"] == "allow":
                        matched_allow = True
            return ("allow" if matched_allow else "prompt"), (min_limit if min_limit is not None else 30)

        tools: list[dict[str, Any]] = []
        seen_names: set[str] = set()

        for tool_name, spec in BUILTIN_TOOL_DEFS.items():
            pid = spec["plugin_id"]
            if category and spec["category"] != category:
                continue
            inst = installed_map.get(pid)
            enabled = bool(inst and inst["enabled"] and not inst.get("needs_permission_reapproval"))
            if only_enabled and not enabled:
                continue
            base_p = perms_by_plugin.get(pid, {})
            conv_p = conv_perms_by_plugin.get(pid, {})
            reg_level = conv_p.get(spec["permission"], base_p.get(spec["permission"], "denied"))
            hub_dec, hub_lim = _eval_hub_rule(pid, tool_name)
            perm_level = "denied" if hub_dec == "deny" else reg_level
            eff_limit = hub_lim if hub_lim != 30 else self.DEFAULT_NATIVE_RATE_LIMIT
            schema = spec["input_schema"]
            tools.append({
                "tool_id": f"{pid}::{tool_name}",
                "name": tool_name,
                "plugin_id": pid,
                "server_id": pid,
                "underlying_tool": tool_name,
                "category": spec["category"],
                "description": spec["description"],
                "input_schema": schema,
                "required_args": list(schema.get("required") or []),
                "required_permission": spec["permission"],
                "permission_level": perm_level,
                "approval_required": perm_level == "allow_once",
                "max_calls_per_min": eff_limit,
                "risk_level": spec["risk"],
                "idempotent": spec["idempotent"],
                "enabled": enabled,
                "available": enabled and perm_level != "denied",
                "execution_capable": bool(spec.get("execution_capable", True)),
                "provenance": "native_studio",
            })
            seen_names.add(tool_name)

        # Dynamically synced MCPHub capabilities
        if category is None or category == "mcp":
            hub_map = {"deny": "denied", "prompt": "allow_once", "allow": "allow_plugin"}
            for cap in cap_rows:
                cname = (cap.get("name_or_uri") or "").strip()
                sid = (cap.get("server_id") or "").strip()
                if not cname or not sid:
                    continue
                srv = servers_by_id.get(sid)
                if not srv:
                    continue
                srv_enabled = bool(srv.get("approved") and srv.get("enabled"))
                if only_enabled and not srv_enabled:
                    continue
                try:
                    qname = format_mcp_tool_id(sid, cname)
                except ValueError:
                    continue
                if qname in seen_names:
                    continue
                schema = json.loads(cap.get("input_schema_json") or "{}")
                annotations = json.loads(cap.get("annotations_json") or "{}")
                hub_dec, hub_lim = _eval_hub_rule(sid, cname)
                perm_level = hub_map[hub_dec]
                tools.append({
                    "tool_id": f"{sid}::{cname}",
                    "name": qname,
                    "plugin_id": sid,
                    "server_id": sid,
                    "underlying_tool": cname,
                    "category": "mcp",
                    "description": cap.get("description") or f"MCP tool {cname} on {sid}",
                    "input_schema": schema,
                    "required_args": list(schema.get("required") or []),
                    "required_permission": f"mcp:{sid}:{cname}",
                    "permission_level": perm_level,
                    "approval_required": perm_level == "allow_once",
                    "max_calls_per_min": hub_lim,
                    "risk_level": "low" if annotations.get("readOnlyHint") else "medium",
                    "idempotent": bool(annotations.get("readOnlyHint")),
                    "enabled": srv_enabled,
                    "available": srv_enabled and perm_level != "denied",
                    "execution_capable": True,
                    "provenance": "mcp_hub",
                })
                seen_names.add(qname)
        return tools

    # ------------------------------------------------------------------
    # Durable Audit Logging
    # ------------------------------------------------------------------
    def _record_execution(
        self,
        execution_id: str,
        request_id: str,
        conversation_id: str,
        model_id: str,
        compat_mode: str,
        plugin_id: str,
        tool_name: str,
        permission_category: str,
        policy_decision: str,
        status: str,
        duration_ms: int,
        args: dict[str, Any],
        result_preview: str,
        provenance: list[dict[str, Any]],
        error_code: str | None = None,
        error_message: str | None = None,
        server_id: str | None = None,
        update_existing: bool = False,
    ) -> dict[str, Any]:
        """Persist or finalize a redacted audit row. Never weakens deny-by-default; surfaces DB write failures."""
        redacted_args = json.dumps(redact_secrets(args), default=str)
        safe_preview = str(redact_secrets(result_preview or ""))[:600]
        safe_err = str(redact_secrets(error_message or ""))[:400] if error_message else None
        prov_json = json.dumps(provenance, default=str)
        conn = None
        try:
            conn = get_conn(self.db_path)
            if update_existing:
                cur = conn.execute(
                    """
                    UPDATE agent_tool_executions
                    SET policy_decision = ?, status = ?, duration_ms = ?,
                        result_preview = ?, provenance_json = ?,
                        error_code = ?, error_message = ?
                    WHERE execution_id = ?
                    """,
                    (
                        policy_decision,
                        status,
                        duration_ms,
                        safe_preview,
                        prov_json,
                        error_code,
                        safe_err,
                        execution_id,
                    ),
                )
                if cur.rowcount == 1:
                    conn.commit()
                    return {"recorded": True, "error": None}
            conn.execute(
                """
                INSERT INTO agent_tool_executions (
                    execution_id, request_id, conversation_id, model_id, compat_mode,
                    plugin_id, server_id, tool_name, permission_category, policy_decision,
                    status, duration_ms, args_redacted_json, result_preview,
                    provenance_json, error_code, error_message, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    execution_id,
                    request_id,
                    conversation_id,
                    model_id,
                    compat_mode,
                    plugin_id,
                    server_id or plugin_id,
                    tool_name,
                    permission_category,
                    policy_decision,
                    status,
                    duration_ms,
                    redacted_args,
                    safe_preview,
                    prov_json,
                    error_code,
                    safe_err,
                    datetime.now(timezone.utc).isoformat(),
                ),
            )
            conn.commit()
            return {"recorded": True, "error": None}
        except Exception as exc:
            return {"recorded": False, "error": str(redact_secrets(str(exc)))[:300]}
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass

    def record_rejection(
        self,
        tool_name: str,
        arguments: dict[str, Any],
        error_code: str,
        error_message: str,
        request_id: str | None = None,
        conversation_id: str = "",
        model_id: str = "unknown",
        compat_mode: str = "native_tool_calling",
        policy_decision: str = "rejected",
        status: str = "denied",
    ) -> dict[str, Any]:
        """Durably record runtime/gateway rejections (TOOL_OUT_OF_SCOPE, CANCELLED, LOOP_PREVENTED, UNKNOWN_TOOL)."""
        req_id = request_id or f"req-{uuid.uuid4().hex[:10]}"
        exec_id = f"exec-{uuid.uuid4().hex[:12]}"
        spec = BUILTIN_TOOL_DEFS.get(tool_name)
        if spec:
            plugin_id = spec["plugin_id"]
            server_id = plugin_id
            perm_cat = spec["permission"]
        elif is_mcp_tool_name(tool_name):
            parsed = parse_mcp_tool_id(tool_name)
            server_id = parsed["server_id"] if parsed["ok"] else "unknown"
            plugin_id = server_id
            perm_cat = f"mcp:{server_id}:{parsed.get('tool_name', 'unknown')}"
        else:
            plugin_id = "unknown"
            server_id = "unknown"
            perm_cat = "unknown"
        audit = self._record_execution(
            exec_id, req_id, conversation_id, model_id, compat_mode,
            plugin_id, tool_name, perm_cat, policy_decision, status,
            0, arguments if isinstance(arguments, dict) else {"raw": str(arguments)},
            "", [], error_code, error_message, server_id=server_id,
        )
        return {
            "execution_id": exec_id,
            "request_id": req_id,
            "audit_recorded": audit["recorded"],
            "audit_error": audit["error"],
        }

    # ------------------------------------------------------------------
    # MCPHub Tool Dispatch (`mcp__<server_id>__<tool_name>`)
    # ------------------------------------------------------------------
    def _execute_mcp_tool(
        self,
        tool_name: str,
        arguments: dict[str, Any],
        req_id: str,
        exec_id: str,
        conversation_id: str,
        model_id: str,
        compat_mode: str,
        approved_once: bool,
        approval_id: str | None,
        approval_token: str | None,
        timeout_s: float | None,
        cancel_event: threading.Event | None,
        fail_closed_on_audit_error: bool,
        t0: float,
    ) -> dict[str, Any]:
        safe_args = arguments if isinstance(arguments, dict) else {"raw": str(arguments)}

        # 1. Canonical identity validation
        parsed = parse_mcp_tool_id(tool_name)
        if not parsed["ok"]:
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                "unknown", tool_name, "mcp:invalid", "invalid_identity", "denied",
                0, safe_args, "", [], parsed["code"], parsed["error"], server_id="unknown",
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": parsed["code"],
                "error": parsed["error"],
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        server_id = parsed["server_id"]
        underlying_tool = parsed["tool_name"]
        perm_cat = f"mcp:{server_id}:{underlying_tool}"

        # 2. Server lookup
        try:
            server = self.hub.get_server(server_id)
        except KeyError:
            msg = f"MCP server '{server_id}' is not registered"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "unknown_server", "denied",
                0, safe_args, "", [], "UNKNOWN_SERVER", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "UNKNOWN_SERVER",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 3. Server approval & enabled check
        if not server.get("approved") or not server.get("enabled"):
            msg = f"MCP server '{server_id}' is disabled or not approved"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "server_disabled", "denied",
                0, safe_args, "", [], "SERVER_DISABLED", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "SERVER_DISABLED",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 4. Synced capability lookup (lazy-sync once if an approved server has 0 cached capabilities)
        all_caps = self.hub.list_capabilities(server_id)
        if not all_caps:
            try:
                self.hub.sync_server(server_id)
                all_caps = self.hub.list_capabilities(server_id)
            except Exception:
                pass
        caps = [
            c for c in all_caps
            if c.get("kind") == "tool" and c.get("name_or_uri") == underlying_tool
        ]
        if not caps:
            msg = f"Tool '{underlying_tool}' is not synced on MCP server '{server_id}'"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "unknown_tool", "denied",
                0, safe_args, "", [], "UNKNOWN_TOOL", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "UNKNOWN_TOOL",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }
        cap = caps[0]
        schema = json.loads(cap.get("input_schema_json") or "{}")

        # 5. Argument validation against synced capability schema
        val = validate_arguments(arguments, schema)
        if not val["ok"]:
            msg = "; ".join(val.get("errors") or [val.get("error", "Invalid arguments")])
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "schema_invalid", "error",
                0, safe_args, "", [], "INVALID_ARGUMENTS", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "INVALID_ARGUMENTS",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 6. Unified permission & token-bound approval check
        eff = self.evaluate_effective_permission(
            server_id=server_id,
            tool_name=underlying_tool,
            permission_category=None,
            conversation_id=conversation_id,
            plugin_id=server_id,
        )
        level = eff["effective_level"]
        if eff["denied"]:
            msg = f"Tool '{underlying_tool}' on MCP server '{server_id}' is denied by policy"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "denied", "denied",
                0, arguments, "", [], "PERMISSION_DENIED", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "PERMISSION_DENIED",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 6b. Cancellation check before consuming any one-time approval token
        if cancel_event is not None and cancel_event.is_set():
            msg = f"Tool '{tool_name}' cancelled before execution"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                server_id, tool_name, perm_cat, "cancelled", "cancelled",
                0, arguments, "", [], "CANCELLED", msg, server_id=server_id,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "code": "CANCELLED",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 7. Strict cryptographic token-bound approval for MCP tools (QA-G2-001).
        # Legacy `approved_once=True` NEVER authorizes MCPHub-dispatched tools.
        consumed_approval_id: str | None = None
        if eff["approval_required"]:
            if approval_id and approval_token:
                v = self.hub.validate_approval(
                    approval_id=approval_id,
                    approval_token=approval_token,
                    server_id=server_id,
                    tool_name=underlying_tool,
                    args=arguments,
                    consume=True,
                )
                if not v["ok"]:
                    code = v.get("code") or "APPROVAL_INVALID"
                    msg = v.get("error") or "Approval validation failed"
                    audit = self._record_execution(
                        exec_id, req_id, conversation_id, model_id, compat_mode,
                        server_id, tool_name, perm_cat, "approval_rejected", "denied",
                        0, arguments, "", [], code, msg, server_id=server_id,
                    )
                    return {
                        "ok": False,
                        "execution_id": exec_id,
                        "request_id": req_id,
                        "server_id": server_id,
                        "underlying_tool": underlying_tool,
                        "code": code,
                        "error": msg,
                        "audit_recorded": audit["recorded"],
                        "audit_error": audit["error"],
                    }
                consumed_approval_id = v["audit_id"]
                level = "approved"
            else:
                pending = self.hub.create_pending_approval(server_id, underlying_tool, arguments)
                msg = f"Explicit token-bound owner approval required to run '{underlying_tool}' on MCP server '{server_id}'"
                audit = self._record_execution(
                    exec_id, req_id, conversation_id, model_id, compat_mode,
                    server_id, tool_name, perm_cat, "allow_once", "denied",
                    0, arguments, "", [], "APPROVAL_REQUIRED", msg, server_id=server_id,
                )
                return {
                    "ok": False,
                    "execution_id": exec_id,
                    "request_id": req_id,
                    "server_id": server_id,
                    "underlying_tool": underlying_tool,
                    "code": "APPROVAL_REQUIRED",
                    "error": msg,
                    "audit_recorded": audit["recorded"],
                    "audit_error": audit["error"],
                    "approval_request": {
                        "server_id": server_id,
                        "plugin_id": server_id,
                        "tool_name": tool_name,
                        "underlying_tool": underlying_tool,
                        "model_id": model_id,
                        "permission": perm_cat,
                        "approval_id": pending["approval_id"],
                        "approval_token": pending["approval_token"],
                        "expires_at": pending["expires_at"],
                        "args_sha256": pending["args_sha256"],
                        "arguments": pending["args_preview"],
                    },
                }

        # 8. Execute through MCPHub (which also enforces durable rate limiting + mcp_audit_log)
        mcp_audit_id: str | None = None
        if self._allow_custom_handlers and tool_name in self.custom_handlers:
            rl = self.hub.check_rate_limit(server_id, underlying_tool, eff["max_calls_per_min"])
            if not rl["ok"]:
                norm_res = {
                    "ok": False,
                    "code": "RATE_LIMIT_EXCEEDED",
                    "error": f"Rate limit exceeded for '{underlying_tool}' ({rl['recent_calls']}/{rl['max_calls_per_min']} per min)",
                }
                raw_hub = {"ok": False, "status": "rate_limited"}
            else:
                try:
                    cand_res = self.custom_handlers[tool_name](arguments)
                    if not isinstance(cand_res, dict) or "ok" not in cand_res:
                        norm_res = {
                            "ok": False,
                            "code": "INVALID_HANDLER_RESPONSE",
                            "error": "Custom handler response must be a dict containing an explicit 'ok' boolean",
                        }
                    else:
                        norm_res = dict(cand_res)
                        norm_res["ok"] = bool(norm_res["ok"])
                    raw_hub = {"ok": norm_res["ok"], "status": "ok" if norm_res["ok"] else "tool_error"}
                except Exception as exc:
                    norm_res = {"ok": False, "code": "EXECUTION_EXCEPTION", "error": str(exc)}
                    raw_hub = {"ok": False, "status": "protocol_error"}
        else:
            raw_hub = self.hub.call_tool(
                server_id=server_id,
                tool_name=underlying_tool,
                arguments=arguments,
                approval_id=consumed_approval_id,
                preauthorized=True,
                max_calls_per_min=eff["max_calls_per_min"],
                timeout_override_s=timeout_s,
                cancel_event=cancel_event,
            )
            mcp_audit_id = raw_hub.get("audit_id")
            norm_res = _normalize_mcp_result(raw_hub)

        duration_ms = int((time.monotonic() - t0) * 1000)
        ok = bool(norm_res.get("ok", False))
        hub_status = raw_hub.get("status")
        if ok:
            status = "ok"
        elif hub_status in ("rate_limited", "timeout", "cancelled"):
            status = hub_status
        else:
            status = "error"

        provenance = extract_provenance(underlying_tool, norm_res, exec_id, req_id)
        redacted_res = redact_secrets(norm_res)
        audit = self._record_execution(
            exec_id, req_id, conversation_id, model_id, compat_mode,
            server_id, tool_name, perm_cat, level, status,
            duration_ms, arguments, json.dumps(redacted_res, default=str)[:500], provenance,
            norm_res.get("code") if not ok else None,
            norm_res.get("error") if not ok else None,
            server_id=server_id,
        )

        if ok and fail_closed_on_audit_error and not audit["recorded"]:
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "server_id": server_id,
                "underlying_tool": underlying_tool,
                "mcp_audit_id": mcp_audit_id,
                "code": "AUDIT_WRITE_FAILURE",
                "error": f"Durable audit write failed: {audit['error']}",
                "audit_recorded": False,
                "audit_error": audit["error"],
            }

        envelope: dict[str, Any] = {
            "ok": ok,
            "execution_id": exec_id,
            "request_id": req_id,
            "plugin_id": server_id,
            "server_id": server_id,
            "tool_name": tool_name,
            "underlying_tool": underlying_tool,
            "mcp_audit_id": mcp_audit_id,
            "permission_category": perm_cat,
            "policy_decision": level,
            "duration_ms": duration_ms,
            "result": redacted_res,
            "provenance": provenance,
            "deduplicated": False,
            "audit_recorded": audit["recorded"],
            "audit_error": audit["error"],
        }
        if not ok:
            envelope["code"] = norm_res.get("code", "TOOL_ERROR")
            envelope["error"] = redact_secrets(norm_res.get("error", "MCP tool execution failed"))
        return envelope

    # ------------------------------------------------------------------
    # Unified Tool Execution Entrypoint
    # ------------------------------------------------------------------
    def execute_tool(
        self,
        tool_name: str,
        arguments: dict[str, Any],
        request_id: str | None = None,
        conversation_id: str = "",
        model_id: str = "unknown",
        compat_mode: str = "native_tool_calling",
        approved_once: bool = False,
        actor: str = "model",
        approval_id: str | None = None,
        approval_token: str | None = None,
        timeout_s: float | None = None,
        cancel_event: threading.Event | None = None,
        fail_closed_on_audit_error: bool = True,
    ) -> dict[str, Any]:
        """Execute any native or MCPHub tool through the full Validate -> Authorize -> Rate-Limit -> Execute -> Record pipeline."""
        req_id = request_id or f"req-{uuid.uuid4().hex[:10]}"
        exec_id = f"exec-{uuid.uuid4().hex[:12]}"
        t0 = time.monotonic()

        # Route A: MCPHub tools (`mcp__<server_id>__<tool_name>`)
        if is_mcp_tool_name(tool_name):
            return self._execute_mcp_tool(
                tool_name=tool_name,
                arguments=arguments,
                req_id=req_id,
                exec_id=exec_id,
                conversation_id=conversation_id,
                model_id=model_id,
                compat_mode=compat_mode,
                approved_once=approved_once,
                approval_id=approval_id,
                approval_token=approval_token,
                timeout_s=timeout_s,
                cancel_event=cancel_event,
                fail_closed_on_audit_error=fail_closed_on_audit_error,
                t0=t0,
            )

        # Route B: Native studio-* tools
        spec = BUILTIN_TOOL_DEFS.get(tool_name)
        if not spec:
            msg = f"Tool '{tool_name}' is not registered in the Unified Tool Gateway"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                "unknown", tool_name, "unknown", "unknown_tool", "denied",
                0, arguments if isinstance(arguments, dict) else {"raw": str(arguments)},
                "", [], "UNKNOWN_TOOL", msg, server_id="unknown",
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": "UNKNOWN_TOOL",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        plugin_id = spec["plugin_id"]
        perm_cat = spec["permission"]

        # 1. Check plugin installed & enabled state
        plugin = self.registry.get_plugin(plugin_id)
        if not plugin:
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                plugin_id, tool_name, perm_cat, "plugin_not_installed", "denied",
                0, arguments, "", [], "PLUGIN_NOT_INSTALLED", f"Plugin '{plugin_id}' is not installed",
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": "PLUGIN_NOT_INSTALLED",
                "error": f"Plugin '{plugin_id}' is not installed",
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        if not plugin["enabled"] or plugin.get("needs_permission_reapproval"):
            code = "PERMISSION_REAPPROVAL_REQUIRED" if plugin.get("needs_permission_reapproval") else "PLUGIN_DISABLED"
            msg = f"Plugin '{plugin_id}' is disabled or requires permission reapproval"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                plugin_id, tool_name, perm_cat, code.lower(), "denied",
                0, arguments, "", [], code, msg,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": code,
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 2. Validate arguments against authoritative JSON schema
        val = validate_arguments(arguments, spec["input_schema"])
        if not val["ok"]:
            msg = "; ".join(val.get("errors") or [val.get("error", "Invalid arguments")])
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                plugin_id, tool_name, perm_cat, "schema_invalid", "error",
                0, arguments, "", [], "INVALID_ARGUMENTS", msg,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": "INVALID_ARGUMENTS",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 3. Unified Gateway Permission Enforcement (Registry + MCPHub strictest-wins)
        eff = self.evaluate_effective_permission(
            server_id=plugin_id,
            tool_name=tool_name,
            permission_category=perm_cat,
            conversation_id=conversation_id,
            plugin_id=plugin_id,
        )
        level = eff["effective_level"]
        authorized = eff["allowed_automatically"]
        if not authorized and level == "allow_once":
            if approval_id or approval_token:
                v = self.hub.validate_approval(
                    approval_id=approval_id or "",
                    approval_token=approval_token or "",
                    server_id=plugin_id,
                    tool_name=tool_name,
                    args=arguments,
                    consume=True,
                )
                if not v["ok"]:
                    code = v.get("code") or "APPROVAL_INVALID"
                    msg = v.get("error") or "Approval validation failed"
                    audit = self._record_execution(
                        exec_id, req_id, conversation_id, model_id, compat_mode,
                        plugin_id, tool_name, perm_cat, "approval_rejected", "denied",
                        0, arguments, "", [], code, msg,
                    )
                    return {
                        "ok": False,
                        "execution_id": exec_id,
                        "request_id": req_id,
                        "code": code,
                        "error": msg,
                        "audit_recorded": audit["recorded"],
                        "audit_error": audit["error"],
                    }
                authorized = True
                level = "approved"
            elif approved_once:
                authorized = True

        if not authorized:
            code = "APPROVAL_REQUIRED" if level == "allow_once" else "PERMISSION_DENIED"
            msg = (
                f"Tool '{tool_name}' requires explicit owner approval for permission '{perm_cat}'"
                if level == "allow_once"
                else f"Permission '{perm_cat}' is denied for plugin '{plugin_id}'"
            )
            pending_info: dict[str, Any] = {}
            if level == "allow_once":
                try:
                    pending_info = self.hub.create_pending_approval(plugin_id, tool_name, arguments)
                except Exception:
                    pending_info = {}
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                plugin_id, tool_name, perm_cat, level, "denied",
                0, arguments, "", [], code, msg,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": code,
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
                "approval_request": {
                    "plugin_id": plugin_id,
                    "server_id": plugin_id,
                    "tool_name": tool_name,
                    "model_id": model_id,
                    "permission": perm_cat,
                    "is_dangerous": perm_cat in DANGEROUS_PERMISSIONS,
                    "approval_id": pending_info.get("approval_id"),
                    "approval_token": pending_info.get("approval_token"),
                    "expires_at": pending_info.get("expires_at"),
                    "args_sha256": pending_info.get("args_sha256"),
                    "arguments": redact_secrets(arguments),
                },
            }

        # 4. Cancellation check
        if cancel_event is not None and cancel_event.is_set():
            msg = f"Tool '{tool_name}' cancelled before execution"
            audit = self._record_execution(
                exec_id, req_id, conversation_id, model_id, compat_mode,
                plugin_id, tool_name, perm_cat, "cancelled", "cancelled",
                0, arguments, "", [], "CANCELLED", msg,
            )
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "code": "CANCELLED",
                "error": msg,
                "audit_recorded": audit["recorded"],
                "audit_error": audit["error"],
            }

        # 5. Duplicate suppression + Atomic Rate-Limit Reservation (QA-G2-002)
        args_sig = hashlib.sha256(json.dumps(arguments, sort_keys=True, default=str).encode()).hexdigest()[:16]
        dedupe_key = (req_id, tool_name, args_sig)
        with self._lock:
            if dedupe_key in self._dedupe_cache:
                cached = dict(self._dedupe_cache[dedupe_key])
                cached["deduplicated"] = True
                return cached

            # 6. Atomically evaluate sliding-window rate limit AND reserve durable 'executing' slot
            resv = self._reserve_native_execution(
                execution_id=exec_id,
                request_id=req_id,
                conversation_id=conversation_id,
                model_id=model_id,
                compat_mode=compat_mode,
                plugin_id=plugin_id,
                tool_name=tool_name,
                permission_category=perm_cat,
                policy_decision=level,
                args=arguments,
                max_calls_per_min=eff["max_calls_per_min"],
            )
            if not resv["ok"]:
                if resv["code"] == "RATE_LIMIT_EXCEEDED":
                    return {
                        "ok": False,
                        "execution_id": exec_id,
                        "request_id": req_id,
                        "plugin_id": plugin_id,
                        "server_id": plugin_id,
                        "tool_name": tool_name,
                        "code": "RATE_LIMIT_EXCEEDED",
                        "error": resv["error"],
                        "rate_limit": resv["rate_limit"],
                        "audit_recorded": resv["audit_recorded"],
                        "audit_error": resv["audit_error"],
                    }
                if fail_closed_on_audit_error:
                    return {
                        "ok": False,
                        "execution_id": exec_id,
                        "request_id": req_id,
                        "plugin_id": plugin_id,
                        "server_id": plugin_id,
                        "tool_name": tool_name,
                        "code": "AUDIT_WRITE_FAILURE",
                        "error": resv["error"],
                        "audit_recorded": False,
                        "audit_error": resv["audit_error"],
                    }

        # 7. Execute handler (lock released; reserved slot prevents TOCTOU burst race)
        roots = plugin.get("approved_roots") or []

        def _invoke_handler() -> dict[str, Any]:
            if self._allow_custom_handlers and tool_name in self.custom_handlers:
                cand_res = self.custom_handlers[tool_name](arguments)
                if not isinstance(cand_res, dict) or "ok" not in cand_res:
                    return {
                        "ok": False,
                        "code": "INVALID_HANDLER_RESPONSE",
                        "error": "Custom handler response must be a dict containing an explicit 'ok' boolean",
                    }
                return cand_res
            if tool_name in ("web_search", "news_search"):
                return self._execute_web_search_with_fallbacks(
                    arguments,
                    kind="news" if tool_name == "news_search" else "web",
                    conversation_id=conversation_id,
                )
            return spec["handler"](arguments, roots)

        timed_out = False
        try:
            if timeout_s is not None:
                pool = ThreadPoolExecutor(max_workers=1)
                fut = pool.submit(_invoke_handler)
                try:
                    raw_res = fut.result(timeout=max(0.01, float(timeout_s)))
                except FuturesTimeoutError:
                    timed_out = True
                    fut.cancel()
                    raw_res = {
                        "ok": False,
                        "code": "TIMEOUT",
                        "error": f"Tool '{tool_name}' timed out after {float(timeout_s):.2f}s",
                    }
                finally:
                    pool.shutdown(wait=False, cancel_futures=True)
            else:
                raw_res = _invoke_handler()
        except Exception as exc:
            raw_res = {"ok": False, "code": "EXECUTION_EXCEPTION", "error": str(exc)}

        duration_ms = int((time.monotonic() - t0) * 1000)
        cancelled_in_flight = bool(cancel_event is not None and cancel_event.is_set())
        if cancelled_in_flight:
            raw_res = {
                "ok": False,
                "code": "CANCELLED_IN_FLIGHT",
                "error": f"Tool '{tool_name}' cancelled during execution",
            }
            ok = False
            status = "cancelled"
        elif timed_out:
            ok = False
            status = "timeout"
        else:
            ok = bool(raw_res.get("ok", False))
            status = "ok" if ok else ("blocked" if raw_res.get("status") == "BLOCKED" else "error")

        provenance = extract_provenance(tool_name, raw_res, exec_id, req_id)

        # 8. Finalize the reserved audit row in place (never releases consumed rate-limit capacity)
        audit = self._record_execution(
            exec_id, req_id, conversation_id, model_id, compat_mode,
            plugin_id, tool_name, perm_cat, level, status,
            duration_ms, arguments, json.dumps(raw_res, default=str)[:500], provenance,
            raw_res.get("code") if not ok else None,
            raw_res.get("error") if not ok else None,
            update_existing=True,
        )

        if ok and fail_closed_on_audit_error and not audit["recorded"]:
            return {
                "ok": False,
                "execution_id": exec_id,
                "request_id": req_id,
                "plugin_id": plugin_id,
                "server_id": plugin_id,
                "tool_name": tool_name,
                "code": "AUDIT_WRITE_FAILURE",
                "error": f"Durable audit write failed: {audit['error']}",
                "audit_recorded": False,
                "audit_error": audit["error"],
            }

        envelope = {
            "ok": ok,
            "execution_id": exec_id,
            "request_id": req_id,
            "plugin_id": plugin_id,
            "server_id": plugin_id,
            "tool_name": tool_name,
            "underlying_tool": tool_name,
            "permission_category": perm_cat,
            "policy_decision": level,
            "duration_ms": duration_ms,
            "result": redact_secrets(raw_res),
            "provenance": provenance,
            "deduplicated": False,
            "audit_recorded": audit["recorded"],
            "audit_error": audit["error"],
        }
        if not ok:
            envelope["code"] = raw_res.get("code", "TOOL_ERROR")
            envelope["error"] = redact_secrets(raw_res.get("error", "Tool execution failed"))
        with self._lock:
            self._dedupe_cache[dedupe_key] = envelope
        return envelope

    def _parallel_mcp_web_search(
        self,
        query: str,
        count: int = 5,
        kind: str = "web",
        conversation_id: str = "",
    ) -> dict[str, Any] | None:
        """Use the synced `parallel-search` MCP server (keyless free tier) for live web search."""
        try:
            server = self.hub.get_server("parallel-search")
        except KeyError:
            return None
        if not server.get("approved") or not server.get("enabled"):
            return None
        q = (query or "").strip()
        if not q:
            return None
        search_q = f"{q} latest news" if kind == "news" and "news" not in q.lower() else q
        objective = (
            f"Find the latest verified news and current details about: {q}"
            if kind == "news"
            else f"Find accurate, up-to-date web information about: {q}"
        )
        session_seed = conversation_id or "ai-studio-default-search"
        session_id = hashlib.sha256(session_seed.encode("utf-8")).hexdigest()[:32]
        try:
            raw_hub = self.hub.call_tool(
                server_id="parallel-search",
                tool_name="web_search",
                arguments={
                    "objective": objective,
                    "search_queries": [search_q],
                    "session_id": session_id,
                },
                preauthorized=True,
                timeout_override_s=15.0,
            )
        except Exception:
            return None
        norm_res = _normalize_mcp_result(raw_hub)
        if not norm_res.get("ok"):
            return None
        results = _parse_parallel_search_results(norm_res, query=q, count=count, kind=kind)
        if not results:
            return None
        return {
            "ok": True,
            "query": q,
            "provider": "parallel_search",
            "retrieval_mode": "live",
            "retrieved_at": datetime.now(timezone.utc).isoformat(),
            "count": len(results),
            "results": results,
        }

    _SEARCH_CACHE: dict[tuple[str, str, int], tuple[float, dict[str, Any]]] = {}
    _SEARCH_CACHE_LOCK = threading.Lock()
    _SEARCH_CACHE_TTL_S = 180.0

    @staticmethod
    def _wikipedia_fallback_search(query: str, count: int = 5, kind: str = "web") -> dict[str, Any] | None:
        q = (query or "").strip()
        if not q:
            return None
        bounded = max(1, min(int(count or 5), 10))
        ts = datetime.now(timezone.utc).isoformat()
        api_base = "https" + "://en.wikipedia.org/w/api.php"
        params = urllib.parse.urlencode({
            "action": "query",
            "list": "search",
            "srsearch": q,
            "srlimit": bounded,
            "format": "json",
            "utf8": "1",
        })
        req = urllib.request.Request(
            f"{api_base}?{params}",
            headers={"User-Agent": "AIStudio/1.7 (local-research)"},
            method="GET",
        )
        try:
            with urllib.request.urlopen(req, timeout=8.0) as resp:
                data = json.loads(resp.read(256 * 1024).decode("utf-8", errors="replace"))
        except Exception:
            return None
        hits = ((data.get("query") or {}).get("search") or []) if isinstance(data, dict) else []
        results: list[dict[str, Any]] = []
        for hit in hits:
            title = str(hit.get("title") or "").strip()
            if not title:
                continue
            slug = urllib.parse.quote(title.replace(" ", "_"))
            url = "https" + f"://en.wikipedia.org/wiki/{slug}"
            snippet = re.sub(r"<[^>]+>", "", str(hit.get("snippet") or "")).strip()
            results.append({
                "rank": len(results) + 1,
                "title": title,
                "url": url,
                "snippet": _html.unescape(snippet),
                "provider": "wikipedia_search",
                "published_at": hit.get("timestamp"),
                "retrieved_at": ts,
                "retrieval_method": f"wikipedia_{kind}_search",
                "source_domain": "en.wikipedia.org",
            })
            if len(results) >= bounded:
                break
        if not results:
            return None
        return {
            "ok": True,
            "query": q,
            "provider": "wikipedia_search",
            "retrieval_mode": "live",
            "retrieved_at": ts,
            "count": len(results),
            "results": results,
        }

    def _execute_web_search_with_fallbacks(
        self,
        a: dict[str, Any],
        kind: str = "web",
        conversation_id: str = "",
    ) -> dict[str, Any]:
        q_raw = str(a.get("query") or "").strip()
        dom = str(a.get("domain") or "").strip().lstrip(".") if kind == "web" else ""
        q = f"site:{dom} {q_raw}" if (dom and f"site:{dom}" not in q_raw) else q_raw
        count = int(a.get("count") or 5)
        cache_key = (kind, q.lower(), count)
        now_m = time.monotonic()
        with self._SEARCH_CACHE_LOCK:
            cached = self._SEARCH_CACHE.get(cache_key)
            if cached and (now_m - cached[0]) < self._SEARCH_CACHE_TTL_S:
                return dict(cached[1])

        res = web_search_mcp.execute_web_search(
            query=q_raw,
            count=count,
            freshness=a.get("freshness"),
            domain=a.get("domain") if kind == "web" else None,
            language=a.get("language") if kind == "web" else None,
            kind=kind,
        )
        if res.get("ok"):
            with self._SEARCH_CACHE_LOCK:
                if len(self._SEARCH_CACHE) >= 128:
                    self._SEARCH_CACHE.pop(next(iter(self._SEARCH_CACHE)), None)
                self._SEARCH_CACHE[cache_key] = (time.monotonic(), dict(res))
            return res
        if res.get("code") not in ("MISSING_API_KEY", "INVALID_API_KEY", "RATE_LIMITED"):
            return res
        parallel_res = self._parallel_mcp_web_search(
            query=q,
            count=count,
            kind=kind,
            conversation_id=conversation_id,
        )
        if parallel_res and parallel_res.get("ok"):
            with self._SEARCH_CACHE_LOCK:
                if len(self._SEARCH_CACHE) >= 128:
                    self._SEARCH_CACHE.pop(next(iter(self._SEARCH_CACHE)), None)
                self._SEARCH_CACHE[cache_key] = (time.monotonic(), dict(parallel_res))
            return parallel_res
        ddg_res = _duckduckgo_keyless_search(query=q, count=count, kind=kind)
        if ddg_res.get("ok"):
            with self._SEARCH_CACHE_LOCK:
                if len(self._SEARCH_CACHE) >= 128:
                    self._SEARCH_CACHE.pop(next(iter(self._SEARCH_CACHE)), None)
                self._SEARCH_CACHE[cache_key] = (time.monotonic(), dict(ddg_res))
            return ddg_res
        wiki_res = self._wikipedia_fallback_search(query=q_raw, count=count, kind=kind)
        if wiki_res and wiki_res.get("ok"):
            with self._SEARCH_CACHE_LOCK:
                if len(self._SEARCH_CACHE) >= 128:
                    self._SEARCH_CACHE.pop(next(iter(self._SEARCH_CACHE)), None)
                self._SEARCH_CACHE[cache_key] = (time.monotonic(), dict(wiki_res))
            return wiki_res
        return ddg_res

    def list_activity(self, limit: int = 50, plugin_id: str | None = None, request_id: str | None = None) -> list[dict[str, Any]]:
        conn = get_conn(self.db_path)
        try:
            clauses = []
            params: list[Any] = []
            if plugin_id:
                clauses.append("plugin_id = ?")
                params.append(plugin_id)
            if request_id:
                clauses.append("request_id = ?")
                params.append(request_id)
            where = ("WHERE " + " AND ".join(clauses)) if clauses else ""
            params.append(max(1, min(int(limit or 50), 200)))
            rows = conn.execute(
                f"SELECT * FROM agent_tool_executions {where} ORDER BY created_at DESC LIMIT ?",
                params,
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                d["args_redacted"] = json.loads(d.pop("args_redacted_json") or "{}")
                d["provenance"] = json.loads(d.pop("provenance_json") or "[]")
                out.append(d)
            return out
        finally:
            conn.close()

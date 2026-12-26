#!/usr/bin/env python3
"""Phase A/B — Read-Only GitHub Repository Inspector MCP Server (`studio-github`).

Supports public/authenticated read-only inspection of GitHub repositories, files,
issues, commits, and releases via api.github.com with optional GITHUB_TOKEN.
Write operations are intentionally omitted / denied by default.
"""
from __future__ import annotations

import base64
import json
import os
import re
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
from integrations.plugins.security import wrap_untrusted_content

GITHUB_API_BASE = "https://api.github.com"
OWNER_REPO_RE = re.compile(r"^[A-Za-z0-9._-]{1,100}$")


def _validate_owner_repo(owner: str, repo: str) -> dict[str, Any] | None:
    if not OWNER_REPO_RE.match(owner or "") or not OWNER_REPO_RE.match(repo or ""):
        return {"ok": False, "code": "INVALID_REPO", "error": "Invalid GitHub owner or repository name"}
    return None


def _github_get(path: str, timeout_s: float = 10.0) -> dict[str, Any]:
    url = f"{GITHUB_API_BASE}{path}"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "AIStudio-GitHubInspector/1.7",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    token = (os.environ.get("GITHUB_TOKEN") or "").strip()
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            raw = resp.read(1024 * 1024).decode("utf-8", errors="replace")
            return {"ok": True, "data": json.loads(raw), "url": url, "retrieved_at": datetime.now(timezone.utc).isoformat()}
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return {"ok": False, "code": "NOT_FOUND", "error": f"GitHub resource not found ({path})"}
        if exc.code in (401, 403):
            return {"ok": False, "code": "AUTH_OR_RATE_LIMIT", "error": f"GitHub API returned HTTP {exc.code}"}
        return {"ok": False, "code": f"HTTP_{exc.code}", "error": f"GitHub API HTTP {exc.code}"}
    except urllib.error.URLError as exc:
        return {"ok": False, "code": "NETWORK_UNAVAILABLE", "error": f"GitHub network error: {exc.reason}"}


def github_repo_info(owner: str, repo: str) -> dict[str, Any]:
    err = _validate_owner_repo(owner, repo)
    if err:
        return err
    res = _github_get(f"/repos/{owner}/{repo}")
    if not res["ok"]:
        return res
    d = res["data"]
    return {
        "ok": True,
        "full_name": d.get("full_name"),
        "description": d.get("description"),
        "html_url": d.get("html_url"),
        "default_branch": d.get("default_branch"),
        "language": d.get("language"),
        "stargazers_count": d.get("stargazers_count"),
        "forks_count": d.get("forks_count"),
        "open_issues_count": d.get("open_issues_count"),
        "license": (d.get("license") or {}).get("spdx_id"),
        "updated_at": d.get("updated_at"),
        "retrieved_at": res["retrieved_at"],
    }


def github_read_file(owner: str, repo: str, path: str, ref: str | None = None, max_chars: int = 12000) -> dict[str, Any]:
    err = _validate_owner_repo(owner, repo)
    if err:
        return err
    clean_path = (path or "").strip().lstrip("/")
    if not clean_path or ".." in clean_path.split("/"):
        return {"ok": False, "code": "INVALID_PATH", "error": "Invalid repository file path"}
    q = f"?ref={urllib.parse.quote(ref)}" if ref else ""
    res = _github_get(f"/repos/{owner}/{repo}/contents/{urllib.parse.quote(clean_path)}{q}")
    if not res["ok"]:
        return res
    d = res["data"]
    if isinstance(d, list):
        return {
            "ok": True,
            "kind": "directory",
            "entries": [{"name": e.get("name"), "path": e.get("path"), "type": e.get("type"), "size": e.get("size")} for e in d[:100]],
            "retrieved_at": res["retrieved_at"],
        }
    content_b64 = d.get("content") or ""
    decoded = base64.b64decode(content_b64).decode("utf-8", errors="replace") if content_b64 else ""
    wrapped = wrap_untrusted_content(decoded, source=d.get("html_url") or clean_path, content_type="github_file", max_chars=max_chars)
    return {
        "ok": True,
        "kind": "file",
        "path": d.get("path"),
        "sha": d.get("sha"),
        "html_url": d.get("html_url"),
        "content": wrapped["content"],
        "truncated": wrapped["truncated"],
        "retrieved_at": res["retrieved_at"],
    }


def github_list_issues(owner: str, repo: str, state: str = "open", limit: int = 10) -> dict[str, Any]:
    err = _validate_owner_repo(owner, repo)
    if err:
        return err
    st = state if state in ("open", "closed", "all") else "open"
    per_page = max(1, min(int(limit or 10), 25))
    res = _github_get(f"/repos/{owner}/{repo}/issues?state={st}&per_page={per_page}")
    if not res["ok"]:
        return res
    items = [
        {
            "number": it.get("number"),
            "title": it.get("title"),
            "state": it.get("state"),
            "is_pr": "pull_request" in it,
            "html_url": it.get("html_url"),
            "updated_at": it.get("updated_at"),
        }
        for it in (res["data"] or [])
    ]
    return {"ok": True, "count": len(items), "issues": items, "retrieved_at": res["retrieved_at"]}


def github_list_commits(owner: str, repo: str, limit: int = 10) -> dict[str, Any]:
    err = _validate_owner_repo(owner, repo)
    if err:
        return err
    per_page = max(1, min(int(limit or 10), 25))
    res = _github_get(f"/repos/{owner}/{repo}/commits?per_page={per_page}")
    if not res["ok"]:
        return res
    commits = [
        {
            "sha": (c.get("sha") or "")[:12],
            "message": ((c.get("commit") or {}).get("message") or "").splitlines()[0],
            "date": ((c.get("commit") or {}).get("author") or {}).get("date"),
            "html_url": c.get("html_url"),
        }
        for c in (res["data"] or [])
    ]
    return {"ok": True, "count": len(commits), "commits": commits, "retrieved_at": res["retrieved_at"]}


def github_list_releases(owner: str, repo: str, limit: int = 5) -> dict[str, Any]:
    err = _validate_owner_repo(owner, repo)
    if err:
        return err
    per_page = max(1, min(int(limit or 5), 15))
    res = _github_get(f"/repos/{owner}/{repo}/releases?per_page={per_page}")
    if not res["ok"]:
        return res
    releases = [
        {
            "tag_name": r.get("tag_name"),
            "name": r.get("name"),
            "published_at": r.get("published_at"),
            "html_url": r.get("html_url"),
        }
        for r in (res["data"] or [])
    ]
    return {"ok": True, "count": len(releases), "releases": releases, "retrieved_at": res["retrieved_at"]}


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-github", version="1.7.0")
    srv.register_tool(
        "github_repo_info",
        "Get read-only metadata for a GitHub repository.",
        {"type": "object", "properties": {"owner": {"type": "string"}, "repo": {"type": "string"}}, "required": ["owner", "repo"]},
        lambda a: github_repo_info(str(a.get("owner") or ""), str(a.get("repo") or "")),
        {"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        "github_read_file",
        "Read a file or directory listing from a GitHub repository.",
        {"type": "object", "properties": {"owner": {"type": "string"}, "repo": {"type": "string"}, "path": {"type": "string"}, "ref": {"type": "string"}}, "required": ["owner", "repo", "path"]},
        lambda a: github_read_file(str(a.get("owner") or ""), str(a.get("repo") or ""), str(a.get("path") or ""), a.get("ref")),
        {"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        "github_list_issues",
        "List issues and pull requests in a GitHub repository.",
        {"type": "object", "properties": {"owner": {"type": "string"}, "repo": {"type": "string"}, "state": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["owner", "repo"]},
        lambda a: github_list_issues(str(a.get("owner") or ""), str(a.get("repo") or ""), str(a.get("state") or "open"), int(a.get("limit") or 10)),
        {"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        "github_list_commits",
        "List recent commits in a GitHub repository.",
        {"type": "object", "properties": {"owner": {"type": "string"}, "repo": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["owner", "repo"]},
        lambda a: github_list_commits(str(a.get("owner") or ""), str(a.get("repo") or ""), int(a.get("limit") or 10)),
        {"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        "github_list_releases",
        "List recent releases for a GitHub repository.",
        {"type": "object", "properties": {"owner": {"type": "string"}, "repo": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["owner", "repo"]},
        lambda a: github_list_releases(str(a.get("owner") or ""), str(a.get("repo") or ""), int(a.get("limit") or 5)),
        {"readOnlyHint": True, "openWorldHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()

#!/usr/bin/env python3
"""Phase A — SSRF-Hardened Web Reader & Fetch MCP Server (`studio-web-fetch`).

Security guarantees:
- Validates initial URL AND every redirect hop against SSRF policy
  (blocks loopback, RFC1918 private, link-local, metadata, non-HTTP(S) schemes).
- Enforces strict max response bytes (2 MB) and bounded extracted character counts.
- Never executes JavaScript or forwards local credentials.
- Wraps extracted content in explicit untrusted-content delimiters to resist prompt injection.
"""
from __future__ import annotations

import hashlib
import re
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path
from typing import Any
from urllib.parse import urljoin

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import validate_external_url, wrap_untrusted_content

MAX_RESPONSE_BYTES = 2 * 1024 * 1024  # 2 MB
MAX_REDIRECTS = 5
DEFAULT_MAX_CHARS = 12000
USER_AGENT = "AIStudio-WebFetch/1.7 (+https://local.aistudio)"


class _ReadableHTMLParser(HTMLParser):
    """Lightweight zero-dep HTML-to-Markdown + headings + canonical + links extractor."""

    SKIP_TAGS = frozenset({"script", "style", "noscript", "svg", "iframe", "template"})
    BLOCK_TAGS = frozenset({"p", "div", "section", "article", "li", "tr", "br", "pre", "blockquote"})
    HEADING_TAGS = {"h1": "#", "h2": "##", "h3": "###", "h4": "####"}

    def __init__(self, base_url: str = ""):
        super().__init__(convert_charrefs=True)
        self.base_url = base_url
        self.skip_depth = 0
        self.in_title = False
        self.current_heading: str | None = None
        self.heading_buf: list[str] = []
        self.title_buf: list[str] = []
        self.canonical_url: str | None = None
        self.headings: list[dict[str, str]] = []
        self.links: list[dict[str, str]] = []
        self.chunks: list[str] = []
        self._current_href: str | None = None
        self._link_text: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        if t in self.SKIP_TAGS:
            self.skip_depth += 1
            return
        if self.skip_depth > 0:
            return
        if t == "title":
            self.in_title = True
        elif t == "link" and attr_map.get("rel", "").lower() == "canonical" and attr_map.get("href"):
            self.canonical_url = urljoin(self.base_url, attr_map["href"].strip())
        elif t in self.HEADING_TAGS:
            self.current_heading = t
            self.heading_buf = []
            self.chunks.append(f"\n\n{self.HEADING_TAGS[t]} ")
        elif t == "li":
            self.chunks.append("\n- ")
        elif t in self.BLOCK_TAGS:
            self.chunks.append("\n")
        elif t == "a" and attr_map.get("href"):
            self._current_href = urljoin(self.base_url, attr_map["href"].strip())
            self._link_text = []

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t in self.SKIP_TAGS and self.skip_depth > 0:
            self.skip_depth -= 1
            return
        if self.skip_depth > 0:
            return
        if t == "title":
            self.in_title = False
        elif t == self.current_heading:
            text = " ".join("".join(self.heading_buf).split())
            if text:
                self.headings.append({"level": t, "text": text})
            self.current_heading = None
            self.chunks.append("\n")
        elif t == "a" and self._current_href:
            label = " ".join("".join(self._link_text).split())
            if self._current_href.startswith(("http://", "https://")) and len(self.links) < 100:
                self.links.append({"text": label or self._current_href, "url": self._current_href})
            self._current_href = None
            self._link_text = []
        elif t in ("p", "pre", "blockquote"):
            self.chunks.append("\n")

    def handle_data(self, data: str) -> None:
        if self.skip_depth > 0:
            return
        if self.in_title:
            self.title_buf.append(data)
            return
        if self.current_heading is not None:
            self.heading_buf.append(data)
        if self._current_href is not None:
            self._link_text.append(data)
        self.chunks.append(data)

    def finalize(self) -> dict[str, Any]:
        raw_md = "".join(self.chunks)
        lines = [" ".join(line.split()) for line in raw_md.splitlines()]
        compact = re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()
        title = " ".join("".join(self.title_buf).split())
        return {
            "title": title,
            "canonical_url": self.canonical_url or self.base_url,
            "markdown": compact,
            "headings": self.headings[:40],
            "links": self.links[:50],
        }


def parse_html_to_markdown(html: str, base_url: str, max_chars: int = DEFAULT_MAX_CHARS) -> dict[str, Any]:
    parser = _ReadableHTMLParser(base_url=base_url)
    parser.feed(html or "")
    parser.close()
    parsed = parser.finalize()
    wrapped = wrap_untrusted_content(
        parsed["markdown"],
        source=parsed["canonical_url"] or base_url,
        content_type="web_page_markdown",
        max_chars=max(500, min(int(max_chars), 40000)),
    )
    content_hash = hashlib.sha256((parsed["markdown"] or "").encode("utf-8")).hexdigest()
    return {
        "ok": True,
        "title": parsed["title"],
        "canonical_url": parsed["canonical_url"],
        "retrieved_url": base_url,
        "retrieved_at": datetime.now(timezone.utc).isoformat(),
        "retrieval_method": "web_fetch",
        "content_sha256": content_hash,
        "headings": parsed["headings"],
        "links": parsed["links"],
        "content": wrapped["content"],
        "truncated": wrapped["truncated"],
        "char_count": wrapped["char_count"],
        "original_char_count": wrapped["original_char_count"],
        "untrusted_wrapped": True,
    }


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _extract_pdf_text(raw: bytes) -> str:
    """Best-effort text extraction for PDFs (pypdf -> macOS native PDFKit -> stream fallback)."""
    for mod_name in ("pypdf", "PyPDF2"):
        try:
            import io
            mod = __import__(mod_name)
            reader = mod.PdfReader(io.BytesIO(raw))
            pages = [(p.extract_text() or "").strip() for p in reader.pages[:25]]
            joined = "\n\n".join(p for p in pages if p)
            if joined:
                return joined
        except Exception:
            pass
    # macOS native PDFKit via JXA (zero external dependencies; handles CMap/FlateDecode/fonts)
    if sys.platform == "darwin":
        import os
        import subprocess
        import tempfile
        tmp_path = None
        try:
            with tempfile.NamedTemporaryFile(suffix=".pdf", delete=False) as tf:
                tf.write(raw)
                tmp_path = tf.name
            jxa = (
                'ObjC.import("PDFKit");'
                'function run(argv){'
                'var u=$.NSURL.fileURLWithPath(argv[0]);'
                'var d=$.PDFDocument.alloc.initWithURL(u);'
                'if(!d)return "";'
                'return ObjC.unwrap(d.string)||"";'
                '}'
            )
            proc = subprocess.run(
                ["/usr/bin/osascript", "-l", "JavaScript", "-e", jxa, tmp_path],
                capture_output=True,
                text=True,
                timeout=8,
            )
            extracted = (proc.stdout or "").strip()
            if proc.returncode == 0 and extracted:
                return extracted
        except Exception:
            pass
        finally:
            if tmp_path:
                try:
                    os.unlink(tmp_path)
                except OSError:
                    pass
    import zlib
    chunks: list[str] = []
    for match in re.finditer(rb"stream\r?\n(.*?)\r?\nendstream", raw, re.DOTALL):
        blob = match.group(1)
        try:
            decoded = zlib.decompress(blob).decode("latin-1", errors="ignore")
        except Exception:
            decoded = blob.decode("latin-1", errors="ignore")
        for t in re.findall(r"\(([^()\\]*(?:\\.[^()\\]*)*)\)\s*Tj", decoded):
            cleaned = t.replace(r"\(", "(").replace(r"\)", ")").replace(r"\\", "\\").strip()
            if cleaned:
                chunks.append(cleaned)
        for arr in re.findall(r"\[(.*?)\]\s*TJ", decoded, re.DOTALL):
            parts = [
                p.replace(r"\(", "(").replace(r"\)", ")").replace(r"\\", "\\")
                for p in re.findall(r"\(([^()\\]*(?:\\.[^()\\]*)*)\)", arr)
            ]
            line = "".join(parts).strip()
            if line:
                chunks.append(line)
    if chunks:
        return "\n".join(chunks)
    return f"[PDF document, {len(raw)} bytes — no extractable plain text streams found]"


def fetch_url(
    url: str,
    max_chars: int = DEFAULT_MAX_CHARS,
    timeout_s: float = 12.0,
    resolve_dns: bool = True,
) -> dict[str, Any]:
    """Fetch a public webpage or PDF with per-hop SSRF validation and bounded extraction."""
    current_url = url
    redirect_chain: list[str] = []
    opener = urllib.request.build_opener(_NoRedirectHandler())

    for hop in range(MAX_REDIRECTS + 1):
        check = validate_external_url(current_url, resolve_dns=resolve_dns)
        if not check["ok"]:
            return {
                "ok": False,
                "code": check["code"],
                "error": check["error"],
                "url": current_url,
                "redirect_chain": redirect_chain,
            }

        req = urllib.request.Request(
            current_url,
            headers={
                "User-Agent": USER_AGENT,
                "Accept": "text/html,text/plain,text/markdown,application/json,application/pdf;q=0.9,*/*;q=0.1",
            },
            method="GET",
        )
        try:
            with opener.open(req, timeout=max(1.0, min(float(timeout_s), 30.0))) as resp:
                status = getattr(resp, "status", 200)
                ctype = (resp.headers.get("Content-Type") or "text/html").lower()
                raw = resp.read(MAX_RESPONSE_BYTES + 1)
                oversized = len(raw) > MAX_RESPONSE_BYTES
                if oversized:
                    raw = raw[:MAX_RESPONSE_BYTES]
                if "application/pdf" in ctype or raw.startswith(b"%PDF-"):
                    pdf_text = _extract_pdf_text(raw)
                    wrapped = wrap_untrusted_content(
                        pdf_text,
                        source=current_url,
                        content_type="pdf_text",
                        max_chars=max(500, min(int(max_chars), 40000)),
                    )
                    result = {
                        "ok": True,
                        "title": current_url.rsplit("/", 1)[-1] or current_url,
                        "canonical_url": current_url,
                        "retrieved_url": current_url,
                        "retrieved_at": datetime.now(timezone.utc).isoformat(),
                        "retrieval_method": "web_fetch_pdf",
                        "byte_size": len(raw),
                        "content_sha256": hashlib.sha256(raw).hexdigest(),
                        "headings": [],
                        "links": [],
                        "content": wrapped["content"],
                        "truncated": wrapped["truncated"] or oversized,
                        "char_count": wrapped["char_count"],
                        "original_char_count": wrapped["original_char_count"],
                        "untrusted_wrapped": True,
                    }
                else:
                    charset = resp.headers.get_content_charset() or "utf-8"
                    text = raw.decode(charset, errors="replace")
                    if "html" in ctype or "<html" in text[:400].lower():
                        result = parse_html_to_markdown(text, base_url=current_url, max_chars=max_chars)
                    else:
                        wrapped = wrap_untrusted_content(
                            text,
                            source=current_url,
                            content_type="web_text",
                            max_chars=max(500, min(int(max_chars), 40000)),
                        )
                        result = {
                            "ok": True,
                            "title": current_url,
                            "canonical_url": current_url,
                            "retrieved_url": current_url,
                            "retrieved_at": datetime.now(timezone.utc).isoformat(),
                            "retrieval_method": "web_fetch",
                            "content_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
                            "headings": [],
                            "links": [],
                            "content": wrapped["content"],
                            "truncated": wrapped["truncated"] or oversized,
                            "char_count": wrapped["char_count"],
                            "original_char_count": wrapped["original_char_count"],
                            "untrusted_wrapped": True,
                        }
                result["status_code"] = status
                result["content_type"] = ctype
                result["redirect_chain"] = redirect_chain
                result["response_truncated_at_byte_limit"] = oversized
                return result
        except urllib.error.HTTPError as exc:
            if exc.code in (301, 302, 303, 307, 308) and exc.headers.get("Location"):
                next_url = urljoin(current_url, exc.headers["Location"].strip())
                redirect_chain.append(current_url)
                current_url = next_url
                continue
            return {
                "ok": False,
                "code": f"HTTP_{exc.code}",
                "error": f"HTTP {exc.code}: {exc.reason}",
                "url": current_url,
                "redirect_chain": redirect_chain,
            }
        except TimeoutError:
            return {"ok": False, "code": "FETCH_TIMEOUT", "error": f"Request timed out after {timeout_s}s", "url": current_url}
        except urllib.error.URLError as exc:
            return {"ok": False, "code": "NETWORK_ERROR", "error": f"Network error: {exc.reason}", "url": current_url}

    return {
        "ok": False,
        "code": "TOO_MANY_REDIRECTS",
        "error": f"Exceeded maximum redirect limit ({MAX_REDIRECTS})",
        "url": current_url,
        "redirect_chain": redirect_chain,
    }


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-web-fetch", version="1.7.0")
    srv.register_tool(
        name="fetch_url",
        description="Fetch a public HTTP(S) webpage with SSRF protection, convert HTML to bounded Markdown, and preserve canonical URL and provenance.",
        input_schema={
            "type": "object",
            "properties": {
                "url": {"type": "string", "description": "Public http:// or https:// URL to fetch"},
                "max_chars": {"type": "integer", "minimum": 500, "maximum": 40000, "default": DEFAULT_MAX_CHARS},
                "timeout_s": {"type": "number", "minimum": 1, "maximum": 30, "default": 12},
            },
            "required": ["url"],
        },
        handler=lambda a: fetch_url(
            url=str(a.get("url") or ""),
            max_chars=int(a.get("max_chars") or DEFAULT_MAX_CHARS),
            timeout_s=float(a.get("timeout_s") or 12.0),
        ),
        annotations={"readOnlyHint": True, "openWorldHint": True},
    )
    srv.register_tool(
        name="extract_links",
        description="Fetch a public HTTP(S) webpage and return its extracted outbound HTTP(S) links and headings.",
        input_schema={
            "type": "object",
            "properties": {"url": {"type": "string"}},
            "required": ["url"],
        },
        handler=lambda a: (
            lambda res: (
                {
                    "ok": True,
                    "canonical_url": res["canonical_url"],
                    "title": res["title"],
                    "headings": res["headings"],
                    "links": res["links"],
                    "retrieved_at": res["retrieved_at"],
                }
                if res.get("ok")
                else res
            )
        )(fetch_url(url=str(a.get("url") or ""), max_chars=2000)),
        annotations={"readOnlyHint": True, "openWorldHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()

#!/usr/bin/env python3
"""AI Studio ModelScope adapter (Directive 02 / Worker A).

Reviewed server-side network boundary for the ModelScope hosted inference API
base ``https://api-inference.modelscope.ai/v1``. Standard library only.

Design invariants
-----------------
* The base URL is fixed to the reviewed ModelScope host. Only ``http``/``https``
  schemes are accepted anywhere a URL is parsed, and the resolved host is
  rejected if it is localhost, loopback, private, link-local, multicast or
  otherwise reserved (SSRF guard). The adapter never follows redirects.
* The API token is read only from the environment variable
  ``MODELSCOPE_API_TOKEN`` or from a ``0600`` file path passed as ``argv``.
  There is no source literal and no default token. The token is never logged,
  never echoed, and never placed in the JSON result.
* No shell. No ``eval``/``exec``/``os.system``/``subprocess``. All HTTP is done
  with ``urllib`` over a fixed, validated URL. Request bodies are JSON built
  from validated parameters only (parameterized, never string-interpolated into
  a URL or a shell).
* No paid fallback. If the configured provider cannot serve the request the
  adapter reports the actual provider error and exits non-zero; it never
  silently switches to another provider or a paid endpoint.
* Output is a single JSON object on stdout with: ``ok``, ``status`` (HTTP code),
  ``model`` identity when present, ``usage`` when the provider returns it, and
  ``error`` (the actual provider error) when the call fails.

CLI
---
    modelscope_adapter.py test   [--token-file PATH]
    modelscope_adapter.py models [--token-file PATH]
    modelscope_adapter.py chat   --model ID --prompt TEXT
                                 [--max-tokens N] [--stream] [--token-file PATH]

``--token-file`` points at a 0600 file whose contents are the token. When it is
omitted the token is taken from ``MODELSCOPE_API_TOKEN``.
"""
import argparse
import ipaddress
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

# Reviewed ModelScope hosted inference base. The path is fixed; the host is the
# only part that is ever parsed for the SSRF guard.
BASE_URL = "https://api-inference.modelscope.ai/v1"

# Candidate models offered by default. A manual id is accepted only if it
# matches MODEL_ID_RE.
DEFAULT_MODELS = (
    "deepseek-ai/DeepSeek-V4-Pro",
    "deepseek-ai/DeepSeek-V4.1-Flash-1017",
)
MODEL_ID_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}\Z")

TOKEN_ENV = "MODELSCOPE_API_TOKEN"
MAX_TOKENS_DEFAULT = 64
MAX_TOKENS_LIMIT = 4096
PROMPT_MAX = 4000
REQUEST_TIMEOUT = 30


class AdapterError(Exception):
    """Validation or transport failure. Never carries the token or executed code."""


# --------------------------------------------------------------------------- #
# SSRF / URL guard
# --------------------------------------------------------------------------- #
def _guard_host(host):
    """Reject localhost, loopback, private, link-local and reserved hosts."""
    if not host:
        raise AdapterError("empty host")
    lowered = host.lower().rstrip(".")
    if lowered in ("localhost",):
        raise AdapterError("host is not allowed: localhost")
    # Strip a single trailing dot already handled; reject bracketed IPv6.
    bare = lowered[1:-1] if lowered.startswith("[") and lowered.endswith("]") else lowered
    try:
        ip = ipaddress.ip_address(bare)
    except ValueError:
        # Not an IP literal: reject obvious loopback-ish names, otherwise allow
        # the DNS name (resolution happens inside urllib, which we cannot pin,
        # so the reviewed host is fixed and never taken from user input).
        if "localhost" in bare or bare.endswith(".local"):
            raise AdapterError("host is not allowed: %s" % host)
        return
    if ip.is_loopback or ip.is_private or ip.is_link_local or ip.is_multicast \
            or ip.is_reserved or ip.is_unspecified:
        raise AdapterError("host is not allowed: %s" % host)


def _validate_base_url(url):
    """Parse the base URL, require http/https, and run the SSRF guard."""
    parsed = urllib.parse.urlsplit(url)
    if parsed.scheme not in ("http", "https"):
        raise AdapterError("only http/https schemes are allowed")
    if not parsed.netloc:
        raise AdapterError("url has no host")
    host = parsed.hostname
    _guard_host(host)
    return parsed


# --------------------------------------------------------------------------- #
# token
# --------------------------------------------------------------------------- #
def _read_token_file(path):
    """Read a token from a 0600 file path supplied via argv."""
    if not path:
        return None
    try:
        st = os.stat(path)
    except OSError as exc:
        raise AdapterError("cannot stat token file: %s" % exc.strerror)
    # On POSIX, refuse a token file that is group/world accessible.
    if st.st_mode & 0o077:
        raise AdapterError("token file must be 0600")
    try:
        with open(path, "r", encoding="utf-8") as fh:
            token = fh.read().strip()
    except OSError as exc:
        raise AdapterError("cannot read token file: %s" % exc.strerror)
    if not token:
        raise AdapterError("token file is empty")
    return token


def resolve_token(token_file):
    """Token from the 0600 file (argv) or the environment. Never a literal."""
    token = _read_token_file(token_file)
    if token:
        return token
    token = os.environ.get(TOKEN_ENV, "").strip()
    if token:
        return token
    raise AdapterError(
        "no token: set %s or pass --token-file pointing at a 0600 file" % TOKEN_ENV
    )


# --------------------------------------------------------------------------- #
# model id
# --------------------------------------------------------------------------- #
def validate_model_id(model_id):
    if not isinstance(model_id, str) or not MODEL_ID_RE.match(model_id):
        raise AdapterError("invalid model id: %r" % (model_id,))
    return model_id


# --------------------------------------------------------------------------- #
# HTTP
# --------------------------------------------------------------------------- #
def _endpoint(path):
    """Build a fixed endpoint URL under the reviewed base and re-guard it."""
    base = _validate_base_url(BASE_URL)
    url = BASE_URL.rstrip("/") + "/" + path.lstrip("/")
    _validate_base_url(url)  # re-validate the composed URL
    return url


def _request(url, method, token, body=None):
    """Perform a single JSON request. Returns (status, parsed_or_text, raw)."""
    data = None
    headers = {
        "Authorization": "Bearer " + token,
        "Accept": "application/json",
        "User-Agent": "ai-studio-modelscope-adapter/1",
    }
    if body is not None:
        data = json.dumps(body, separators=(",", ":")).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    # A custom opener that never follows redirects (SSRF: no redirect to a
    # private host). urllib's default HTTPRedirectHandler is replaced.
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(req, timeout=REQUEST_TIMEOUT) as resp:
            status = resp.getcode()
            raw = resp.read()
    except urllib.error.HTTPError as exc:
        status = exc.code
        raw = exc.read()
    except urllib.error.URLError as exc:
        raise AdapterError("transport error: %s" % exc.reason)
    except OSError as exc:
        raise AdapterError("transport error: %s" % exc)
    text = raw.decode("utf-8", "replace") if raw else ""
    parsed = None
    if text:
        try:
            parsed = json.loads(text)
        except ValueError:
            parsed = None
    return status, parsed, text


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None  # refuse redirects


def _provider_error(status, parsed, text):
    """Extract the actual provider error message without leaking the token."""
    if isinstance(parsed, dict):
        err = parsed.get("error")
        if isinstance(err, dict):
            msg = err.get("message") or err.get("code")
            if msg:
                return str(msg)
        if isinstance(err, str) and err:
            return err
        msg = parsed.get("message") or parsed.get("msg")
        if msg:
            return str(msg)
    snippet = (text or "").strip()
    if snippet:
        return snippet[:300]
    return "HTTP %s" % status


# --------------------------------------------------------------------------- #
# commands
# --------------------------------------------------------------------------- #
def _emit(status, model=None, usage=None, error=None, answer=None):
    out = {"ok": error is None and status is not None and 200 <= status < 300}
    out["status"] = status
    if model is not None:
        out["model"] = model
    if usage is not None:
        out["usage"] = usage
    if answer is not None:
        out["answer"] = answer
    if error is not None:
        out["error"] = error
    print(json.dumps(out, indent=2, sort_keys=True))
    return 0 if out["ok"] else 1


def cmd_test(args):
    token = resolve_token(args.token_file)
    status, parsed, text = _request(_endpoint("models"), "GET", token)
    if 200 <= status < 300:
        return _emit(status)
    return _emit(status, error=_provider_error(status, parsed, text))


def cmd_models(args):
    token = resolve_token(args.token_file)
    status, parsed, text = _request(_endpoint("models"), "GET", token)
    if 200 <= status < 300:
        # Surface the model list when the provider returns one.
        out = {"ok": True, "status": status}
        data = parsed.get("data") if isinstance(parsed, dict) else None
        if isinstance(data, list):
            ids = [m.get("id") for m in data if isinstance(m, dict) and m.get("id")]
            out["models"] = ids
            out["candidates"] = list(DEFAULT_MODELS)
        print(json.dumps(out, indent=2, sort_keys=True))
        return 0
    return _emit(status, error=_provider_error(status, parsed, text))


def cmd_chat(args):
    token = resolve_token(args.token_file)
    model = validate_model_id(args.model)
    if args.prompt_file:
        mode = os.stat(args.prompt_file).st_mode & 0o777
        if mode & 0o077:
            raise AdapterError("prompt file must be 0600")
        with open(args.prompt_file, "r", encoding="utf-8") as fh:
            prompt = fh.read().strip()
    else:
        prompt = (args.prompt or "").strip()
    if not prompt:
        raise AdapterError("prompt must not be empty")
    if len(prompt) > PROMPT_MAX:
        raise AdapterError("prompt exceeds %d characters" % PROMPT_MAX)
    max_tokens = args.max_tokens
    if max_tokens is None:
        max_tokens = MAX_TOKENS_DEFAULT
    if not isinstance(max_tokens, int) or max_tokens < 1 or max_tokens > MAX_TOKENS_LIMIT:
        raise AdapterError("max-tokens must be an integer in [1, %d]" % MAX_TOKENS_LIMIT)

    body = {
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": max_tokens,
    }
    if args.stream:
        body["stream"] = True

    status, parsed, text = _request(_endpoint("chat/completions"), "POST", token, body)
    if not (200 <= status < 300):
        return _emit(status, model=model, error=_provider_error(status, parsed, text))

    usage = parsed.get("usage") if isinstance(parsed, dict) else None
    answer = _answer(parsed, text, args.stream)
    return _emit(status, model=model, usage=usage, answer=answer)


def _answer(parsed, text, streaming):
    """Extract generated text without inventing a response."""
    if isinstance(parsed, dict):
        choices = parsed.get("choices") or []
        if choices and isinstance(choices[0], dict):
            message = choices[0].get("message") or {}
            content = message.get("content")
            if isinstance(content, str) and content.strip():
                return content
    if not streaming or not text:
        return None
    parts = []
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("data:"):
            continue
        payload = line[5:].strip()
        if payload == "[DONE]":
            break
        try:
            event = json.loads(payload)
        except Exception:
            continue
        choices = event.get("choices") or []
        if not choices or not isinstance(choices[0], dict):
            continue
        delta = choices[0].get("delta") or choices[0].get("message") or {}
        content = delta.get("content")
        if isinstance(content, str):
            parts.append(content)
    return "".join(parts) or None


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def build_parser():
    p = argparse.ArgumentParser(
        prog="modelscope_adapter.py",
        description="AI Studio ModelScope hosted inference adapter (SSRF-guarded, no shell).",
    )
    sub = p.add_subparsers(dest="command", required=True)

    pt = sub.add_parser("test", help="GET /models to verify the token")
    pt.add_argument("--token-file", default=None, help="0600 file containing the token")
    pt.set_defaults(func=cmd_test)

    pm = sub.add_parser("models", help="list models offered by the provider")
    pm.add_argument("--token-file", default=None, help="0600 file containing the token")
    pm.set_defaults(func=cmd_models)

    pc = sub.add_parser("chat", help="POST /chat/completions with a short prompt")
    pc.add_argument("--model", required=True, help="validated model id")
    pc.add_argument("--prompt", default=None, help="short prompt text (avoid; use --prompt-file)")
    pc.add_argument("--prompt-file", default=None, help="0600 file containing the prompt")
    pc.add_argument("--max-tokens", type=int, default=None, help="1..%d" % MAX_TOKENS_LIMIT)
    pc.add_argument("--stream", action="store_true", help="request a streaming response")
    pc.add_argument("--token-file", default=None, help="0600 file containing the token")
    pc.set_defaults(func=cmd_chat)
    return p


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except AdapterError as exc:
        # Provider/validation error: JSON on stdout, no token, non-zero exit.
        print(json.dumps({"ok": False, "status": None, "error": str(exc)},
                         indent=2, sort_keys=True))
        return 1


if __name__ == "__main__":
    sys.exit(main())
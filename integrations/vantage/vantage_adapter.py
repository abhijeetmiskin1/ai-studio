#!/usr/bin/env python3
"""Vantage & Remote Client Integration Adapter for AI Studio Central Platform.

Dependency-free Python client supporting:
- Local loopback (default http://127.0.0.1:17802) or authenticated remote HTTPS/VPN hosts
- One-time device pairing (`claim_pairing`)
- Unified multi-provider model discovery & modality-aware routing (`/api/v1/models`, `/api/v1/models/route`)
- Authenticated media asset upload, listing, metadata, and range-capable download/streaming (`/api/v1/assets`)
- Asynchronous jobs, cancellation, waiting, and request intelligence (`/api/jobs`, `/api/v1/requests`)
"""
from __future__ import annotations

import http.client
import json
import os
import ssl
import time
from pathlib import Path
from typing import Any
from urllib.parse import urlencode, urlparse

_DEFAULT_ROOT = Path(__file__).resolve().parent.parent.parent
DEFAULT_BASE_URL = os.environ.get("AI_STUDIO_BASE_URL", "http://127.0.0.1:17802")
DEFAULT_TOKEN_FILE = Path(os.environ.get("AI_STUDIO_TOKEN_FILE", str(_DEFAULT_ROOT / "config" / "api_token")))


class StudioError(RuntimeError):
    def __init__(self, message: str, status_code: int | None = None, payload: Any = None):
        super().__init__(message)
        self.status_code = status_code
        self.payload = payload


class StudioClient:
    def __init__(self, base_url: str | None = None, token: str | None = None, timeout: int = 30):
        self.base_url = (base_url or DEFAULT_BASE_URL).rstrip("/")
        parsed = urlparse(self.base_url)
        self.scheme = parsed.scheme or "http"
        self.host = parsed.hostname or "127.0.0.1"
        self.port = parsed.port or (443 if self.scheme == "https" else 17802)
        self.timeout = timeout
        self._token = token if token is not None else self._read_token()

    @staticmethod
    def _read_token() -> str:
        env_tok = os.environ.get("AI_STUDIO_TOKEN", "").strip()
        if env_tok:
            return env_tok
        try:
            return DEFAULT_TOKEN_FILE.read_text(encoding="utf-8").strip()
        except Exception:
            return ""

    def _connect(self) -> http.client.HTTPConnection:
        if self.scheme == "https":
            return http.client.HTTPSConnection(self.host, self.port, timeout=self.timeout, context=ssl.create_default_context())
        return http.client.HTTPConnection(self.host, self.port, timeout=self.timeout)

    def _call(
        self,
        method: str,
        path: str,
        body: Any = None,
        extra_headers: dict[str, str] | None = None,
        raw_bytes: bool = False,
        auth: bool = True,
    ) -> Any:
        conn = self._connect()
        headers: dict[str, str] = {}
        if auth and self._token:
            headers["Authorization"] = "Bearer " + self._token
        payload: bytes | str | None = None
        if body is not None:
            if isinstance(body, (bytes, bytearray)):
                payload = bytes(body)
            else:
                payload = json.dumps(body).encode("utf-8")
                headers["Content-Type"] = "application/json"
            headers["X-Studio-Request"] = "1"
        elif method in ("POST", "PATCH", "DELETE", "PUT"):
            headers["X-Studio-Request"] = "1"
        if extra_headers:
            headers.update(extra_headers)
        try:
            conn.request(method, path, body=payload, headers=headers)
            resp = conn.getresponse()
            raw = resp.read()
            status = resp.status
            resp_headers = dict(resp.getheaders())
        finally:
            conn.close()

        if raw_bytes:
            if status >= 400:
                raise StudioError(f"HTTP {status}: {raw[:200].decode('utf-8', 'replace')}", status_code=status)
            return raw, resp_headers, status

        try:
            data = json.loads(raw) if raw else {}
        except Exception:
            raise StudioError(f"Invalid JSON response (HTTP {status})", status_code=status)
        if status >= 400 or not data.get("ok", True):
            raise StudioError(data.get("error", f"studio error HTTP {status}"), status_code=status, payload=data)
        return data

    # ------------------------------------------------------------ pairing
    def claim_pairing(self, pairing_code: str, token_ttl_days: int | None = None) -> dict[str, Any]:
        """Claim a one-time pairing code generated in AI Studio and adopt the returned scoped token."""
        body: dict[str, Any] = {"pairing_code": pairing_code}
        if token_ttl_days:
            body["token_ttl_days"] = token_ttl_days
        res = self._call("POST", "/api/v1/pairing/claim", body=body, auth=False)
        self._token = res["token"]
        return res

    # ------------------------------------------------------------ discovery & models
    def status(self) -> dict[str, Any]:
        return self._call("GET", "/api/status")["status"]

    def capabilities(self) -> dict[str, Any]:
        return self._call("GET", "/api/capabilities")

    def models(self, modality: str | None = None, provider: str | None = None, state: str | None = None) -> list[dict[str, Any]]:
        params = {k: v for k, v in (("modality", modality), ("provider", provider), ("state", state)) if v}
        qs = ("?" + urlencode(params)) if params else ""
        return self._call("GET", f"/api/v1/models{qs}")["models"]

    def providers(self) -> list[dict[str, Any]]:
        return self._call("GET", "/api/v1/models/providers")["providers"]

    def model_detail(self, model_id: str) -> dict[str, Any]:
        return self._call("GET", f"/api/v1/models/{model_id}")["model"]

    def load_model_v1(self, model_id: str, context: int = 8192, parallel: int = 1, ttl: int = 600) -> dict[str, Any]:
        return self._call("POST", f"/api/v1/models/{model_id}/load", body={"context": context, "parallel": parallel, "ttl": ttl})

    def unload_model_v1(self, model_id: str, force: bool = False) -> dict[str, Any]:
        return self._call("POST", f"/api/v1/models/{model_id}/unload", body={"force": force})

    def switch_model(self, model_id: str, context: int = 8192, force: bool = False) -> dict[str, Any]:
        return self._call("POST", f"/api/v1/models/{model_id}/switch", body={"context": context, "force": force})

    def route(self, task_type: str = "text_generation", requested_model: str | None = None) -> dict[str, Any]:
        body: dict[str, Any] = {"task_type": task_type}
        if requested_model:
            body["model"] = requested_model
        return self._call("POST", "/api/v1/models/route", body=body)

    # ------------------------------------------------------------ media assets
    def upload_asset(
        self,
        file_path: Path | str,
        sharing_scope: str = "private",
        collection: str = "vantage",
        tags: list[str] | None = None,
    ) -> dict[str, Any]:
        p = Path(file_path)
        data = p.read_bytes()
        headers = {
            "Content-Type": "application/octet-stream",
            "X-Asset-Filename": p.name,
            "X-Asset-Sharing": sharing_scope,
            "X-Asset-Collection": collection,
            "X-Asset-Tags": ",".join(tags or []),
        }
        return self._call("POST", "/api/v1/assets", body=data, extra_headers=headers)["asset"]

    def list_assets(self, modality: str | None = None, limit: int = 50, offset: int = 0) -> dict[str, Any]:
        params: dict[str, Any] = {"limit": limit, "offset": offset}
        if modality:
            params["modality"] = modality
        return self._call("GET", "/api/v1/assets?" + urlencode(params))

    def verify_asset(self, asset_id: str) -> dict[str, Any]:
        return self._call("GET", f"/api/v1/assets/{asset_id}/verify")

    def download_asset(self, asset_id: str, byte_range: tuple[int, int] | None = None) -> tuple[bytes, dict[str, str], int]:
        extra = {"Range": f"bytes={byte_range[0]}-{byte_range[1]}"} if byte_range else None
        return self._call("GET", f"/api/v1/assets/{asset_id}/stream", extra_headers=extra, raw_bytes=True)

    # ------------------------------------------------------------ jobs & requests
    def submit(
        self,
        capability: str,
        model: str = "",
        payload: dict[str, Any] | None = None,
        idempotency_key: str | None = None,
        input_asset_id: str | None = None,
    ) -> dict[str, Any]:
        extra = {"Idempotency-Key": idempotency_key} if idempotency_key else None
        body: dict[str, Any] = {"capability": capability, "model": model, "payload": payload or {}}
        if input_asset_id:
            body["input_asset_id"] = input_asset_id
        return self._call("POST", "/api/jobs", body, extra_headers=extra)

    def submit_asset_job(
        self,
        capability: str,
        input_asset_id: str,
        model: str = "",
        payload: dict[str, Any] | None = None,
        idempotency_key: str | None = None,
    ) -> dict[str, Any]:
        return self.submit(
            capability=capability,
            model=model,
            payload=payload or {},
            idempotency_key=idempotency_key,
            input_asset_id=input_asset_id,
        )

    def job(self, job_id: str) -> dict[str, Any]:
        return self._call("GET", "/api/jobs/" + job_id)["job"]

    def cancel(self, job_id: str) -> dict[str, Any]:
        return self._call("POST", f"/api/jobs/{job_id}/cancel", {})

    def wait(self, job_id: str, timeout: int = 1800, interval: float = 2.0) -> dict[str, Any]:
        end = time.time() + timeout
        while time.time() < end:
            j = self.job(job_id)
            if j["state"] in ("COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"):
                return j
            time.sleep(interval)
        raise StudioError("job timeout")

    def requests(self, limit: int = 50, status: str | None = None) -> dict[str, Any]:
        params: dict[str, Any] = {"limit": limit}
        if status:
            params["status"] = status
        return self._call("GET", "/api/v1/requests?" + urlencode(params))

    # ------------------------------------------------------------ capabilities
    def calculate(self, expr: str | None = None, **request: Any) -> dict[str, Any]:
        if expr is not None and "op" not in request:
            request = {"op": "eval", "expr": expr}
        return self._call("POST", "/api/calc", request)

    def chat(self, messages: list[dict[str, str]], model: str = "qwen3.8-9b-distill", max_tokens: int = 512) -> dict[str, Any]:
        return self.submit("chat", model, {"messages": messages, "max_tokens": max_tokens, "reasoning_effort": "none"})

    def generate_image(self, prompt: str, width: int = 512, height: int = 512, steps: int = 8, seed: int = 42) -> dict[str, Any]:
        return self.submit("image", "z-image-turbo", {"prompt": prompt, "width": width, "height": height, "steps": steps, "seed": seed})

    def load_model(self, model: str, context: int = 8192) -> dict[str, Any]:
        return self.submit("model_load", model, {"context": context, "parallel": 1, "ttl": 600})

    def unload_model(self, model: str = "", force: bool = False) -> dict[str, Any]:
        return self.submit("model_unload", model, {"model": model, "force": force})

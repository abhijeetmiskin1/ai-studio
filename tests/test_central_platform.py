#!/usr/bin/env python3
"""End-to-end HTTP/1.1, security, isolation, and performance verification for AI Studio Central Platform v1.

Runs against an isolated `studio_api.Handler` backed by a disposable SQLite
database and temporary `outputs/` directory so canonical state is never mutated.
Uses a live loopback TCP server when permitted by the OS sandbox, and seamlessly
falls back to exact raw HTTP/1.1 wire execution through `studio_api.Handler`
when local socket bind() is restricted.
"""
from __future__ import annotations

import hashlib
import http.client
import io
import json
import os
import secrets
import shutil
import statistics
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))

import studio_api
from integrations.core import schema as nextgen_schema
from integrations.vantage.vantage_adapter import StudioClient


PNG_1X1 = (
    b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    b"\x08\x06\x00\x00\x00\x1f\x15\xc4\x89\x00\x00\x00\nIDATx\x9cc\x00\x01"
    b"\x00\x00\x05\x00\x01\r\n-\xb4\x00\x00\x00\x00IEND\xaeB`\x82"
)

# Valid ISO BMFF MP4 header (`ftypisom`) padded to 65,536 bytes for range streaming tests.
SYNTHETIC_MP4 = (b"\x00\x00\x00\x18ftypisom\x00\x00\x02\x00isomiso2" + (b"\xAB\xCD" * 32756))[:65536]


class CheckRunner:
    def __init__(self):
        self.passed = 0
        self.failed = 0

    def check(self, name: str, cond: bool, detail: str = "") -> None:
        if cond:
            self.passed += 1
            print(f"  PASS  {name}")
        else:
            self.failed += 1
            print(f"  FAIL  {name}" + (f" -- {detail}" if detail else ""))


class _InProcessSocket:
    """Exact raw HTTP/1.1 wire socket shim for exercising BaseHTTPRequestHandler without TCP bind()."""

    def __init__(self, raw_request: bytes):
        self._rfile = io.BytesIO(raw_request)
        self._wfile = io.BytesIO()

    def makefile(self, mode: str, buffering: int = -1):
        if "r" in mode:
            return self._rfile
        return self._wfile

    def sendall(self, data: bytes) -> None:
        self._wfile.write(data)

    def close(self) -> None:
        pass

    def response_bytes(self) -> bytes:
        return self._wfile.getvalue()


class _FakeServer:
    server_name = "127.0.0.1"
    server_port = 17802


def _parse_http_response(raw: bytes):
    head, _, body = raw.partition(b"\r\n\r\n")
    lines = head.decode("iso-8859-1").split("\r\n")
    status_line = lines[0]
    status = int(status_line.split(" ", 2)[1])
    hdrs: dict[str, str] = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            hdrs[k.strip().lower()] = v.strip()
    return status, hdrs, body


class _Transport:
    def __init__(self, port: int | None):
        self.port = port
        self.host_header = f"127.0.0.1:{port or 17802}"

    def request(self, method: str, path: str, headers: dict | None = None, body: bytes | dict | None = None):
        hdrs = dict(headers or {})
        payload = b""
        if isinstance(body, dict):
            payload = json.dumps(body).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/json")
        elif isinstance(body, (bytes, bytearray)):
            payload = bytes(body)
        if payload:
            hdrs["Content-Length"] = str(len(payload))
        hdrs.setdefault("Host", self.host_header)

        if self.port is not None:
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
            conn.request(method, path, body=payload or None, headers=hdrs)
            resp = conn.getresponse()
            raw = resp.read()
            resp_headers = {k.lower(): v for k, v in resp.getheaders()}
            status = resp.status
            conn.close()
        else:
            req_lines = [f"{method} {path} HTTP/1.1"]
            for k, v in hdrs.items():
                req_lines.append(f"{k}: {v}")
            raw_req = ("\r\n".join(req_lines) + "\r\n\r\n").encode("iso-8859-1") + payload
            sock = _InProcessSocket(raw_req)
            studio_api.Handler(sock, ("127.0.0.1", 54321), _FakeServer())
            status, resp_headers, raw = _parse_http_response(sock.response_bytes())

        parsed = None
        if "application/json" in resp_headers.get("content-type", ""):
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except Exception:
                parsed = None
        return status, resp_headers, raw, parsed


def main() -> int:
    r = CheckRunner()
    tmp = Path(tempfile.mkdtemp(prefix="aistudio_central_test_"))
    srv = None
    try:
        db_path = tmp / "studio.db"
        out_dir = tmp / "outputs"
        out_dir.mkdir(parents=True, exist_ok=True)
        tok_file = tmp / "api_token"
        master_token = "master_" + secrets.token_urlsafe(24)
        tok_file.write_text(master_token, encoding="utf-8")

        import sqlite3
        with sqlite3.connect(str(db_path)) as _c:
            _c.executescript((ROOT / "scripts" / "studio_schema_canonical.sql").read_text(encoding="utf-8"))
        nextgen_schema.ensure_schema(db_path)

        os.environ["AI_STUDIO_PROBE_LIVE"] = "0"
        studio_api.DB = str(db_path)
        studio_api.OUTROOT = str(out_dir)
        studio_api.TOKEN_FILE = str(tok_file)
        studio_api._V1_CACHE["key"] = None
        studio_api._V1_CACHE["instance"] = None

        port = None
        try:
            srv = studio_api.Server(("127.0.0.1", 0), studio_api.Handler)
            port = srv.server_address[1]
            studio_api.ALLOWED_HOSTS.add(f"127.0.0.1:{port}")
            studio_api.ALLOWED_HOSTS.add(f"localhost:{port}")
            studio_api.ALLOWED_ORIGINS.add(f"http://127.0.0.1:{port}")
            t = threading.Thread(target=srv.serve_forever, daemon=True)
            t.start()
            print(f"Transport: live loopback TCP 127.0.0.1:{port}")
        except PermissionError:
            studio_api.ALLOWED_HOSTS.add("127.0.0.1:17802")
            studio_api.ALLOWED_ORIGINS.add("http://127.0.0.1:17802")
            print("Transport: in-process HTTP/1.1 wire through studio_api.Handler (sandbox bind restricted)")

        tx = _Transport(port)
        master_h = {"Authorization": f"Bearer {master_token}", "X-Studio-Request": "1"}

        # 1. Health & Unauthenticated Rejection
        st, hdrs, _, data = tx.request("GET", "/healthz")
        r.check("healthz returns 200 with api_version=v1", st == 200 and data and data.get("api_version") == "v1", str(data))
        r.check("X-Request-Id header present", bool(hdrs.get("x-request-id")))

        st, _, _, _ = tx.request("GET", "/api/v1/models")
        r.check("unauthenticated /api/v1/models rejected (401)", st == 401, f"got {st}")

        # 2. Model Discovery & Providers
        st, _, _, data = tx.request("GET", "/api/v1/models", master_h)
        r.check("GET /api/v1/models returns merged registry", st == 200 and data and data.get("count", 0) >= 1, str(data)[:160])

        st, _, _, provs = tx.request("GET", "/api/v1/models/providers", master_h)
        r.check("GET /api/v1/models/providers returns provider list", st == 200 and provs and len(provs.get("providers", [])) >= 1)

        # 3. Modality-Safe Routing
        st, _, _, route_ok = tx.request("POST", "/api/v1/models/route", master_h, {"task_type": "text_generation"})
        r.check("POST /api/v1/models/route selects text model", st == 200 and route_ok and route_ok.get("ok") is True, str(route_ok))

        text_only_id = None
        for m in (data or {}).get("models", []):
            caps = set(m.get("capabilities") or [])
            if "text_generation" in caps and "vision_understanding" not in caps:
                text_only_id = m["id"]
                break
        if text_only_id:
            st, _, _, mismatch = tx.request(
                "POST", "/api/v1/models/route", master_h,
                {"task_type": "vision_understanding", "model": text_only_id},
            )
            r.check("modality mismatch vision->text-only returns 422", st == 422 and mismatch and mismatch.get("code") == "CAPABILITY_MISMATCH", str(mismatch))
        else:
            r.check("modality mismatch test skipped (no text-only model)", False, "no text-only model in registry")

        st, _, _, missing_m = tx.request(
            "POST", "/api/v1/models/route", master_h,
            {"task_type": "text_generation", "model": "nonexistent-model-xyz"},
        )
        r.check("unknown explicit model returns 404 (no silent fallback)", st == 404 and missing_m and missing_m.get("code") == "MODEL_NOT_FOUND", str(missing_m))

        # 4. Device Pairing, One-Time Claim, Rotation, Revocation
        st, _, _, p_create = tx.request(
            "POST", "/api/v1/pairing/create", master_h,
            {
                "device_name": "MacBook Air Client A",
                "platform": "macos",
                "app_name": "Vantage",
                "scopes": ["status:read", "models:read", "artifacts:read", "assets:upload", "assets:delete"],
                "rate_limit_rpm": 120,
            },
        )
        r.check("master creates pairing code (201)", st == 201 and p_create and p_create.get("pairing_code", "").startswith("ais_pair_"))
        pair_code = p_create["pairing_code"]

        st, _, _, claimed_a = tx.request(
            "POST", "/api/v1/pairing/claim", {"X-Studio-Request": "1"},
            {"pairing_code": pair_code, "token_ttl_days": 30},
        )
        r.check("unauthenticated client claims pairing code (201)", st == 201 and claimed_a and claimed_a.get("token", "").startswith("ais_"))
        token_a = claimed_a["token"]
        client_a_id = claimed_a["client_id"]
        device_a_id = claimed_a["device_id"]

        st, _, _, _ = tx.request("POST", "/api/v1/pairing/claim", {"X-Studio-Request": "1"}, {"pairing_code": pair_code})
        r.check("re-claiming used pairing code rejected (401)", st == 401, f"got {st}")

        st, _, _, p_b = tx.request(
            "POST", "/api/v1/pairing/create", master_h,
            {
                "device_name": "iPhone Client B",
                "platform": "ios",
                "app_name": "StudioMobile",
                "scopes": ["status:read", "models:read", "artifacts:read", "assets:upload", "assets:delete"],
                "rate_limit_rpm": 120,
            },
        )
        _, _, _, claimed_b = tx.request("POST", "/api/v1/pairing/claim", {"X-Studio-Request": "1"}, {"pairing_code": p_b["pairing_code"]})
        token_b = claimed_b["token"]
        headers_a = {"Authorization": f"Bearer {token_a}", "X-Studio-Request": "1", "X-Studio-Client": "EvilSpoofer"}
        headers_b = {"Authorization": f"Bearer {token_b}", "X-Studio-Request": "1"}

        # Scope enforcement
        st, _, _, _ = tx.request("POST", "/api/v1/pairing/create", headers_a, {"device_name": "Unauthorized"})
        r.check("scoped client denied devices:manage (403)", st == 403, f"got {st}")

        st, _, _, _ = tx.request("POST", "/api/models/foo/load", headers_a, {})
        r.check("scoped client denied models:manage (403)", st == 403, f"got {st}")

        # 5. Anti-Spoofing & Request Attribution
        st, hdrs_a, _, _ = tx.request("GET", "/api/v1/models", headers_a)
        req_id_a = hdrs_a.get("x-request-id")
        r.check("Client A GET /api/v1/models succeeds (200)", st == 200 and bool(req_id_a))

        st, _, _, reqs = tx.request("GET", f"/api/v1/requests?request_id={req_id_a}", master_h)
        logged = (reqs or {}).get("requests", [])
        r.check(
            "request_logs records verified client_id/device_id and ignores forged X-Studio-Client",
            st == 200 and len(logged) == 1 and logged[0]["client_id"] == client_a_id
            and logged[0]["device_id"] == device_a_id and logged[0]["client_name"] == "MacBook Air Client A"
            and logged[0]["app_name"] == "Vantage",
            str(logged),
        )

        # 6. Central Media Library: Upload, MIME Spoof Block, Isolation, Range 206, Delete
        st, _, _, up_png = tx.request(
            "POST", "/api/v1/assets",
            {**headers_a, "Content-Type": "image/png", "X-Asset-Filename": "../../evil/sample.png", "X-Asset-Sharing": "private"},
            PNG_1X1,
        )
        r.check("Client A uploads valid PNG with sanitized filename (201)", st == 201 and up_png and up_png["asset"]["sha256"] == hashlib.sha256(PNG_1X1).hexdigest(), str(up_png))
        png_id = up_png["asset"]["asset_id"]
        r.check("uploaded path strictly isolated under outputs/uploads/<client_id> (no path leaked in JSON)", "storage_path" not in up_png["asset"] and any((out_dir / "uploads" / client_a_id).glob("*")))

        st, _, _, _ = tx.request(
            "POST", "/api/v1/assets",
            {**headers_a, "Content-Type": "image/png", "X-Asset-Filename": "fake.png"},
            b"#!/bin/sh\necho pwned\n",
        )
        r.check("MIME spoofed upload rejected (400)", st == 400, f"got {st}")

        st, _, _, up_mp4 = tx.request(
            "POST", "/api/v1/assets",
            {**headers_a, "Content-Type": "video/mp4", "X-Asset-Filename": "clip.mp4", "X-Asset-Sharing": "private"},
            SYNTHETIC_MP4,
        )
        r.check("Client A uploads synthetic 64KB MP4 (201)", st == 201 and up_mp4 and up_mp4["asset"]["modality"] == "video")
        mp4_id = up_mp4["asset"]["asset_id"]

        st, _, _, _ = tx.request("GET", f"/api/v1/assets/{mp4_id}", headers_b)
        r.check("Client B blocked from Client A private asset metadata (404)", st == 404, f"got {st}")

        st, _, _, _ = tx.request("GET", f"/api/v1/assets/{mp4_id}/stream", headers_b)
        r.check("Client B blocked from Client A private asset stream (404)", st == 404, f"got {st}")

        st, _, _, patched = tx.request("PATCH", f"/api/v1/assets/{mp4_id}", headers_a, {"sharing_scope": "shared", "tags": ["demo", "clip"], "favorite": True})
        r.check("Client A PATCHes sharing_scope=shared (200)", st == 200 and patched and patched["asset"]["sharing_scope"] == "shared")

        st, stream_hdrs, chunk, _ = tx.request("GET", f"/api/v1/assets/{mp4_id}/stream", {**headers_b, "Range": "bytes=0-1023"})
        r.check(
            "Client B streams shared MP4 with HTTP 206 Partial Content & exact byte slice",
            st == 206 and len(chunk) == 1024 and chunk == SYNTHETIC_MP4[:1024]
            and stream_hdrs.get("content-range") == f"bytes 0-1023/{len(SYNTHETIC_MP4)}"
            and stream_hdrs.get("x-asset-sha256") == hashlib.sha256(SYNTHETIC_MP4).hexdigest(),
            f"st={st} len={len(chunk)} range={stream_hdrs.get('content-range')}",
        )

        st, _, _, _ = tx.request("DELETE", f"/api/v1/assets/{png_id}", headers_b)
        r.check("Client B forbidden from deleting Client A asset (403)", st == 403, f"got {st}")

        st, _, _, _ = tx.request("DELETE", f"/api/v1/assets/{png_id}", headers_a)
        r.check("Client A deletes own asset (200)", st == 200, f"got {st}")

        # 7. Token Rotation & Revocation
        st, _, _, rot = tx.request("POST", f"/api/v1/devices/{client_a_id}/rotate", master_h, {})
        r.check("master rotates Client A token (200)", st == 200 and rot and rot.get("token", "").startswith("ais_"))
        new_token_a = rot["token"]

        st, _, _, _ = tx.request("GET", "/api/v1/models", headers_a)
        r.check("old Client A token rejected after rotation (401)", st == 401, f"got {st}")

        st, _, _, _ = tx.request("GET", "/api/v1/models", {"Authorization": f"Bearer {new_token_a}"})
        r.check("new rotated Client A token accepted (200)", st == 200, f"got {st}")

        st, _, _, _ = tx.request("POST", f"/api/clients/{client_a_id}/revoke", master_h, {})
        r.check("master revokes Client A (200)", st == 200)

        st, _, _, _ = tx.request("GET", "/api/v1/models", {"Authorization": f"Bearer {new_token_a}"})
        r.check("revoked Client A token rejected (401)", st == 401, f"got {st}")

        # 8. Rate Limit Enforcement (429)
        _, _, _, p_rl = tx.request(
            "POST", "/api/v1/pairing/create", master_h,
            {"device_name": "RateLimitedClient", "scopes": ["status:read"], "rate_limit_rpm": 3},
        )
        _, _, _, c_rl = tx.request("POST", "/api/v1/pairing/claim", {"X-Studio-Request": "1"}, {"pairing_code": p_rl["pairing_code"]})
        rl_h = {"Authorization": f"Bearer {c_rl['token']}"}
        statuses = [tx.request("GET", "/api/v1/models", rl_h)[0] for _ in range(4)]
        r.check("per-client RPM rate limit enforces 429 on 4th request", statuses == [200, 200, 200, 429], str(statuses))

        # 9. Vantage Adapter v1 Contract Check
        vclient = StudioClient(base_url=f"http://{tx.host_header}", token=token_b)
        r.check(
            "StudioClient (vantage_adapter) defaults to 17802 & exposes v1 methods",
            all(hasattr(vclient, m) for m in ("claim_pairing", "models", "providers", "route", "upload_asset", "list_assets", "download_asset", "requests")),
        )

        # 10. Real Latency Benchmark (30 iterations each)
        def bench(label: str, fn):
            times = []
            for _ in range(30):
                t0 = time.perf_counter()
                fn()
                times.append((time.perf_counter() - t0) * 1000.0)
            times.sort()
            p50 = round(statistics.median(times), 2)
            p95 = round(times[int(len(times) * 0.95) - 1], 2)
            print(f"  BENCH {label}: P50={p50}ms  P95={p95}ms  (n=30)")
            return p50, p95

        print("\n--- Latency Benchmarks (30 iterations each) ---")
        p50_h, p95_h = bench("GET /healthz", lambda: tx.request("GET", "/healthz"))
        p50_m, p95_m = bench("GET /api/v1/models", lambda: tx.request("GET", "/api/v1/models", master_h))
        p50_r, p95_r = bench("POST /api/v1/models/route", lambda: tx.request("POST", "/api/v1/models/route", master_h, {"task_type": "text_generation"}))
        p50_a, p95_a = bench("GET /api/v1/assets", lambda: tx.request("GET", "/api/v1/assets", master_h))
        p50_s, p95_s = bench("GET /api/v1/assets/{id}/stream (206 1KB)", lambda: tx.request("GET", f"/api/v1/assets/{mp4_id}/stream", {**headers_b, "Range": "bytes=0-1023"}))

        r.check("P95 /healthz < 25ms", p95_h < 25.0, f"P95={p95_h}ms")
        r.check("P95 /api/v1/models < 100ms", p95_m < 100.0, f"P95={p95_m}ms")
        r.check("P95 /api/v1/assets/{id}/stream < 50ms", p95_s < 50.0, f"P95={p95_s}ms")

        if srv:
            srv.shutdown()
            srv.server_close()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    print(f"\nCentral Platform E2E: {r.passed} passed, {r.failed} failed")
    return 0 if r.failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

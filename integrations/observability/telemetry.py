#!/usr/bin/env python3
"""OpenTelemetry Local Trace Ledger & Optional Langfuse v4 OTLP/HTTP Exporter.

Local-first and zero-egress by default (`STUDIO_OTLP_ENABLED=false`).
Writes W3C TraceContext spans (`otel_traces`, `otel_spans`) into `registry/studio.db`.
Optional Langfuse v4 OTLP/HTTP JSON exporter sends spans to `/api/public/otel/v1/traces`
with `x-langfuse-ingestion-version: 4`, restricted to loopback unless
`STUDIO_OTLP_ALLOW_REMOTE=true` is explicitly enabled.
"""
from __future__ import annotations

import base64
import json
import os
import secrets
import sys
import time
import urllib.parse
import urllib.request
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(STUDIO_ROOT))
from integrations.core import schema as nextgen_schema  # noqa: E402

LOOPBACK_HOST = "127.0.0.1"
DEFAULT_LANGFUSE_PORT = 3000


def _default_langfuse_url() -> str:
    return os.environ.get("LANGFUSE_BASE_URL", f"http://{LOOPBACK_HOST}:{DEFAULT_LANGFUSE_PORT}")


def _now_ns() -> int:
    return time.time_ns()


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class StudioTracer:
    def __init__(self, db_path: Path | str | None = None):
        self.db_path = db_path
        nextgen_schema.ensure_schema(db_path)

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    def status(self) -> dict:
        enabled = os.environ.get("STUDIO_OTLP_ENABLED", "false").lower() == "true"
        base_url = _default_langfuse_url()
        has_creds = bool(os.environ.get("LANGFUSE_PK") and os.environ.get("LANGFUSE_SK"))
        allow_remote = os.environ.get("STUDIO_OTLP_ALLOW_REMOTE", "false").lower() == "true"
        with self._conn() as c:
            trace_count = c.execute("SELECT COUNT(*) FROM otel_traces").fetchone()[0]
            span_count = c.execute("SELECT COUNT(*) FROM otel_spans").fetchone()[0]
            pending = c.execute("SELECT COUNT(*) FROM otel_export_queue WHERE status='pending'").fetchone()[0]
            exported = c.execute("SELECT COUNT(*) FROM otel_export_queue WHERE status='exported'").fetchone()[0]
        return {
            "mode": "OTLP Export Active" if (enabled and has_creds) else "Local Only",
            "otlp_enabled": enabled,
            "langfuse_base_url": base_url,
            "langfuse_configured": has_creds,
            "allow_remote": allow_remote,
            "trace_count": trace_count,
            "span_count": span_count,
            "export_pending": pending,
            "export_completed": exported,
        }

    def start_trace(
        self,
        source: str,
        user_request_preview: str = "",
        selected_model_id: str | None = None,
        endpoint_url: str | None = None,
        session_id: str | None = None,
        attributes: dict | None = None,
    ) -> str:
        tid = secrets.token_hex(16)
        preview = (user_request_preview or "")[:240]
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO otel_traces(
                    trace_id, session_id, source, user_request_preview, selected_model_id,
                    endpoint_url, status, started_at_ns, attributes_json
                ) VALUES(?,?,?,?,?,?,?,?,?)
                """,
                (tid, session_id, source, preview, selected_model_id, endpoint_url, "UNSET", _now_ns(), json.dumps(attributes or {})),
            )
            c.commit()
        return tid

    def finish_trace(
        self,
        trace_id: str,
        status: str = "OK",
        outcome: str = "completed",
        error_type: str | None = None,
        selected_model_id: str | None = None,
    ) -> dict:
        end_ns = _now_ns()
        with self._conn() as c:
            row = c.execute("SELECT started_at_ns, selected_model_id FROM otel_traces WHERE trace_id=?", (trace_id,)).fetchone()
            if not row:
                raise KeyError(f"trace not found: {trace_id}")
            dur_ms = (end_ns - row["started_at_ns"]) / 1e6
            totals = c.execute(
                "SELECT COALESCE(SUM(input_tokens),0) as i, COALESCE(SUM(output_tokens),0) as o FROM otel_spans WHERE trace_id=?",
                (trace_id,),
            ).fetchone()
            c.execute(
                """
                UPDATE otel_traces
                SET status=?, ended_at_ns=?, duration_ms=?, total_input_tokens=?, total_output_tokens=?,
                    error_type=?, outcome=?, selected_model_id=?
                WHERE trace_id=?
                """,
                (
                    status, end_ns, round(dur_ms, 2), totals["i"], totals["o"],
                    error_type, outcome, selected_model_id or row["selected_model_id"], trace_id,
                ),
            )
            if os.environ.get("STUDIO_OTLP_ENABLED", "false").lower() == "true":
                c.execute(
                    "INSERT OR REPLACE INTO otel_export_queue(trace_id, status, attempts, updated_at) VALUES(?,?,0,?)",
                    (trace_id, "pending", _now_iso()),
                )
            c.commit()
        return self.get_trace(trace_id)

    @contextmanager
    def span(
        self,
        trace_id: str,
        name: str,
        span_type: str,
        parent_span_id: str | None = None,
        kind: str = "INTERNAL",
        model_id: str | None = None,
        attributes: dict | None = None,
    ):
        sid = secrets.token_hex(8)
        start_ns = _now_ns()
        ctx: dict[str, Any] = {
            "span_id": sid,
            "model_id": model_id,
            "input_tokens": None,
            "output_tokens": None,
            "attributes": dict(attributes or {}),
            "events": [],
            "status_code": "OK",
            "status_message": None,
        }
        try:
            yield ctx
        except Exception as exc:
            ctx["status_code"] = "ERROR"
            ctx["status_message"] = str(exc)[:300]
            ctx["events"].append({"name": "exception", "message": str(exc)[:300], "time_ns": _now_ns()})
            raise
        finally:
            end_ns = _now_ns()
            dur_ms = round((end_ns - start_ns) / 1e6, 2)
            attrs = dict(ctx["attributes"])
            if ctx["model_id"]:
                attrs.setdefault("gen_ai.request.model", ctx["model_id"])
                attrs.setdefault("gen_ai.system", "openai_compatible")
            if ctx["input_tokens"] is not None:
                attrs.setdefault("gen_ai.usage.input_tokens", ctx["input_tokens"])
            if ctx["output_tokens"] is not None:
                attrs.setdefault("gen_ai.usage.output_tokens", ctx["output_tokens"])
            if span_type == "generation":
                attrs.setdefault("langfuse.observation.type", "generation")
            with self._conn() as c:
                c.execute(
                    """
                    INSERT INTO otel_spans(
                        span_id, trace_id, parent_span_id, name, kind, span_type,
                        started_at_ns, ended_at_ns, duration_ms, status_code, status_message,
                        model_id, input_tokens, output_tokens, attributes_json, events_json
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                    """,
                    (
                        sid, trace_id, parent_span_id, name, kind, span_type,
                        start_ns, end_ns, dur_ms, ctx["status_code"], ctx["status_message"],
                        ctx["model_id"], ctx["input_tokens"], ctx["output_tokens"],
                        json.dumps(attrs), json.dumps(ctx["events"]),
                    ),
                )
                c.commit()

    def list_traces(self, limit: int = 40) -> list[dict]:
        with self._conn() as c:
            rows = c.execute(
                "SELECT * FROM otel_traces ORDER BY started_at_ns DESC LIMIT ?", (int(limit),)
            ).fetchall()
            return [dict(r) for r in rows]

    def get_trace(self, trace_id: str) -> dict:
        with self._conn() as c:
            tr = c.execute("SELECT * FROM otel_traces WHERE trace_id=?", (trace_id,)).fetchone()
            if not tr:
                raise KeyError(f"trace not found: {trace_id}")
            spans = c.execute(
                "SELECT * FROM otel_spans WHERE trace_id=? ORDER BY started_at_ns ASC", (trace_id,)
            ).fetchall()
            out = dict(tr)
            out["spans"] = [dict(s) for s in spans]
            return out

    @staticmethod
    def _otel_attrs(d: dict) -> list[dict]:
        items = []
        for k, v in d.items():
            if v is None:
                continue
            if isinstance(v, bool):
                items.append({"key": str(k), "value": {"boolValue": v}})
            elif isinstance(v, int):
                items.append({"key": str(k), "value": {"intValue": str(v)}})
            elif isinstance(v, float):
                items.append({"key": str(k), "value": {"doubleValue": v}})
            else:
                items.append({"key": str(k), "value": {"stringValue": str(v)}})
        return items

    def build_otlp_payload(self, trace_id: str) -> dict:
        tr = self.get_trace(trace_id)
        otlp_spans = []
        for s in tr["spans"]:
            attrs = json.loads(s["attributes_json"] or "{}")
            otlp_spans.append(
                {
                    "traceId": tr["trace_id"],
                    "spanId": s["span_id"],
                    "parentSpanId": s["parent_span_id"] or "",
                    "name": s["name"],
                    "kind": 1 if s["kind"] == "INTERNAL" else (3 if s["kind"] == "CLIENT" else 2),
                    "startTimeUnixNano": str(s["started_at_ns"]),
                    "endTimeUnixNano": str(s["ended_at_ns"] or s["started_at_ns"]),
                    "attributes": self._otel_attrs(attrs),
                    "status": {"code": 1 if s["status_code"] == "OK" else (2 if s["status_code"] == "ERROR" else 0)},
                }
            )
        return {
            "resourceSpans": [
                {
                    "resource": {"attributes": self._otel_attrs({"service.name": "ai-studio", "service.version": "1.5.35"})},
                    "scopeSpans": [{"scope": {"name": "ai-studio.telemetry", "version": "1.0.0"}, "spans": otlp_spans}],
                }
            ]
        }

    def export_trace_otlp(
        self,
        trace_id: str,
        base_url: str | None = None,
        pub_id: str | None = None,
        priv_val: str | None = None,
        allow_remote: bool | None = None,
        timeout_s: float = 5.0,
    ) -> dict:
        url = (base_url or _default_langfuse_url()).rstrip("/")
        parsed = urllib.parse.urlparse(url)
        host = (parsed.hostname or "").lower()
        remote_ok = allow_remote if allow_remote is not None else (os.environ.get("STUDIO_OTLP_ALLOW_REMOTE", "false").lower() == "true")
        if host not in (LOOPBACK_HOST, "localhost", "::1") and not remote_ok:
            return {"ok": False, "error": "Remote OTLP export blocked unless STUDIO_OTLP_ALLOW_REMOTE=true"}

        pk = pub_id or os.environ.get("LANGFUSE_PK", "")
        sk = priv_val or os.environ.get("LANGFUSE_SK", "")
        if not pk or not sk:
            return {"ok": False, "error": "Langfuse OTLP credentials are not configured"}

        payload = self.build_otlp_payload(trace_id)
        endpoint = f"{url}/api/public/otel/v1/traces"
        encoded = base64.b64encode(f"{pk}:{sk}".encode("utf-8")).decode("ascii")
        req = urllib.request.Request(
            endpoint,
            data=json.dumps(payload).encode("utf-8"),
            method="POST",
            headers={
                "Content-Type": "application/json",
                "Authorization": "Basic " + encoded,
                "x-langfuse-ingestion-version": "4",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as resp:
                code = resp.status
            with self._conn() as c:
                c.execute(
                    "INSERT OR REPLACE INTO otel_export_queue(trace_id, status, attempts, last_error, updated_at) VALUES(?,?,1,NULL,?)",
                    (trace_id, "exported", _now_iso()),
                )
                c.commit()
            return {"ok": True, "http_status": code, "endpoint": endpoint, "trace_id": trace_id}
        except Exception as exc:
            with self._conn() as c:
                c.execute(
                    "INSERT OR REPLACE INTO otel_export_queue(trace_id, status, attempts, last_error, updated_at) VALUES(?,?,1,?,?)",
                    (trace_id, "failed", str(exc)[:300], _now_iso()),
                )
                c.commit()
            return {"ok": False, "endpoint": endpoint, "error": str(exc)}

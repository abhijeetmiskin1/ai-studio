#!/usr/bin/env python3
"""OpenTelemetry GenAI-compatible phase-span telemetry backed by SQLite WAL.

Conforms to the canonical `otel_spans` table in `studio.db` with zero external
dependencies, enabling TTFT/load/decode latency breakdowns and OTLP-JSON export.
"""
import json
import os
import secrets
import sqlite3
import sys
import time
from datetime import datetime, timezone

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_ROOT = os.path.dirname(_SCRIPT_DIR)
STUDIO_ROOT = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_ROOT)
DEFAULT_DB = os.environ.get("AI_STUDIO_DB", os.path.join(STUDIO_ROOT, "registry", "studio.db"))

OTEL_SCHEMA_VERSION = "otel-genai-1.0"


def _iso_to_ns(ts: str) -> int:
    if not ts:
        return time.time_ns()
    try:
        raw = str(ts).strip()
        if raw.endswith("Z"):
            raw = raw[:-1] + "+00:00"
        dt = datetime.fromisoformat(raw)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return int(dt.timestamp() * 1_000_000_000)
    except Exception:
        return time.time_ns()


def ensure_otel_schema(c: sqlite3.Connection) -> None:
    c.execute(
        """
        CREATE TABLE IF NOT EXISTS otel_spans (
            span_id TEXT PRIMARY KEY,
            trace_id TEXT NOT NULL,
            parent_span_id TEXT,
            name TEXT NOT NULL,
            kind TEXT NOT NULL,
            span_type TEXT NOT NULL,
            started_at_ns INTEGER NOT NULL,
            ended_at_ns INTEGER,
            duration_ms REAL,
            status_code TEXT NOT NULL,
            status_message TEXT,
            model_id TEXT,
            input_tokens INTEGER,
            output_tokens INTEGER,
            attributes_json TEXT NOT NULL,
            events_json TEXT
        )
        """
    )
    c.execute("CREATE INDEX IF NOT EXISTS idx_otel_trace ON otel_spans(trace_id)")
    c.execute("CREATE INDEX IF NOT EXISTS idx_otel_started_ns ON otel_spans(started_at_ns DESC)")
    c.execute("CREATE INDEX IF NOT EXISTS idx_otel_span_type ON otel_spans(span_type)")


def record_phase_spans(
    c: sqlite3.Connection,
    *,
    job_id: str,
    model: str,
    runtime: str,
    client: str,
    status: str,
    started_at: str = None,
    ended_at: str = None,
    total_ms: int = 0,
    ttft_ms: int = None,
    load_ms: int = None,
    input_tokens: int = None,
    output_tokens: int = None,
    attributes: dict = None,
    trace_id: str = None,
) -> dict:
    """Insert a parent gen_ai.request span and child phase spans in one call."""
    ensure_otel_schema(c)
    tid = trace_id or secrets.token_hex(16)
    root_span_id = secrets.token_hex(8)
    start_ns = _iso_to_ns(started_at)
    total_f = max(0.0, float(total_ms or 0))
    end_ns = _iso_to_ns(ended_at) if ended_at else (start_ns + int(total_f * 1_000_000))
    otel_status = "OK" if str(status or "").upper() == "COMPLETED" else "ERROR"
    status_msg = "" if otel_status == "OK" else str(status or "ERROR")

    base_attrs = {
        "gen_ai.system": runtime or "local",
        "gen_ai.request.model": model or "",
        "ai_studio.job_id": job_id or "",
        "ai_studio.client": client or "local",
        "ai_studio.status": status or "UNKNOWN",
        "otel.schema": OTEL_SCHEMA_VERSION,
    }
    if input_tokens is not None:
        base_attrs["gen_ai.usage.input_tokens"] = int(input_tokens)
    if output_tokens is not None:
        base_attrs["gen_ai.usage.output_tokens"] = int(output_tokens)
    if ttft_ms is not None:
        base_attrs["gen_ai.response.ttft_ms"] = int(ttft_ms)
    if isinstance(attributes, dict):
        base_attrs.update(attributes)

    rows = [
        (
            root_span_id, tid, None, "gen_ai.request", "SERVER", "total_request",
            start_ns, end_ns, total_f, otel_status, status_msg, model,
            input_tokens, output_tokens, json.dumps(base_attrs, default=str), "[]",
        )
    ]

    if load_ms is not None and float(load_ms) > 0:
        lm = float(load_ms)
        rows.append(
            (
                secrets.token_hex(8), tid, root_span_id,
                "ai_studio.model_load", "INTERNAL", "model_load",
                start_ns, start_ns + int(lm * 1_000_000), lm,
                otel_status, status_msg, model, None, None,
                json.dumps({"ai_studio.phase": "model_load", "ai_studio.job_id": job_id, "gen_ai.request.model": model}),
                "[]",
            )
        )

    if ttft_ms is not None and float(ttft_ms) >= 0:
        ttft_f = float(ttft_ms)
        ttft_end_ns = start_ns + int(ttft_f * 1_000_000)
        rows.append(
            (
                secrets.token_hex(8), tid, root_span_id,
                "ai_studio.prefill_ttft", "INTERNAL", "prefill_ttft",
                start_ns, ttft_end_ns, ttft_f,
                otel_status, status_msg, model, input_tokens, None,
                json.dumps({"ai_studio.phase": "prefill_ttft", "ai_studio.job_id": job_id, "gen_ai.request.model": model}),
                "[]",
            )
        )
        decode_f = max(0.0, total_f - ttft_f)
        rows.append(
            (
                secrets.token_hex(8), tid, root_span_id,
                "ai_studio.decode", "INTERNAL", "decode",
                ttft_end_ns, end_ns, decode_f,
                otel_status, status_msg, model, None, output_tokens,
                json.dumps({"ai_studio.phase": "decode", "ai_studio.job_id": job_id, "gen_ai.request.model": model}),
                "[]",
            )
        )

    c.executemany(
        """
        INSERT OR REPLACE INTO otel_spans(
            span_id, trace_id, parent_span_id, name, kind, span_type,
            started_at_ns, ended_at_ns, duration_ms, status_code, status_message,
            model_id, input_tokens, output_tokens, attributes_json, events_json
        ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """,
        rows,
    )
    return {"trace_id": tid, "root_span_id": root_span_id, "spans_written": len(rows)}


def _percentile(values, p: float):
    if not values:
        return None
    s = sorted(values)
    idx = max(0, min(len(s) - 1, int(round((len(s) - 1) * p))))
    return round(float(s[idx]), 2)


def query_recent_spans(db_path: str = None, limit: int = 50, model: str = None, phase: str = None) -> list:
    dbp = db_path or DEFAULT_DB
    if not os.path.isfile(dbp):
        return []
    c = sqlite3.connect(dbp, timeout=5)
    c.row_factory = sqlite3.Row
    try:
        ensure_otel_schema(c)
        sql = "SELECT * FROM otel_spans WHERE 1=1"
        params = []
        if model:
            sql += " AND model_id=?"
            params.append(model)
        if phase:
            sql += " AND span_type=?"
            params.append(phase)
        sql += " ORDER BY started_at_ns DESC LIMIT ?"
        params.append(max(1, min(int(limit or 50), 500)))
        out = []
        for r in c.execute(sql, params).fetchall():
            d = dict(r)
            try:
                attrs = json.loads(d.pop("attributes_json") or "{}")
            except Exception:
                attrs = {}
            d["attributes"] = attrs
            d["phase"] = d.get("span_type")
            d["model"] = d.get("model_id")
            d["status"] = d.get("status_code")
            out.append(d)
        return out
    finally:
        c.close()


def summarize_spans(db_path: str = None) -> dict:
    dbp = db_path or DEFAULT_DB
    if not os.path.isfile(dbp):
        return {"ok": True, "schema": OTEL_SCHEMA_VERSION, "total_spans": 0, "phases": {}}
    c = sqlite3.connect(dbp, timeout=5)
    c.row_factory = sqlite3.Row
    try:
        ensure_otel_schema(c)
        total = c.execute("SELECT COUNT(*) FROM otel_spans").fetchone()[0]
        phases = {}
        for phase_row in c.execute("SELECT DISTINCT span_type FROM otel_spans").fetchall():
            ph = phase_row[0]
            durs = [
                float(r[0])
                for r in c.execute(
                    "SELECT duration_ms FROM otel_spans WHERE span_type=? AND duration_ms IS NOT NULL ORDER BY duration_ms LIMIT 10000",
                    (ph,),
                )
            ]
            errs = c.execute("SELECT COUNT(*) FROM otel_spans WHERE span_type=? AND status_code!='OK'", (ph,)).fetchone()[0]
            phases[ph] = {
                "count": len(durs),
                "errors": errs,
                "p50_ms": _percentile(durs, 0.50),
                "p95_ms": _percentile(durs, 0.95),
            }
        return {
            "ok": True,
            "schema": OTEL_SCHEMA_VERSION,
            "total_spans": total,
            "phases": phases,
        }
    finally:
        c.close()


def export_otlp_json(db_path: str = None, limit: int = 100) -> dict:
    spans = query_recent_spans(db_path=db_path, limit=limit)
    otlp_spans = []
    for s in spans:
        attrs = [{"key": k, "value": {"stringValue": str(v)}} for k, v in (s.get("attributes") or {}).items()]
        otlp_spans.append({
            "traceId": s["trace_id"],
            "spanId": s["span_id"],
            "parentSpanId": s.get("parent_span_id") or "",
            "name": s["name"],
            "kind": s.get("kind") or "INTERNAL",
            "startTimeUnixNano": str(s.get("started_at_ns") or 0),
            "endTimeUnixNano": str(s.get("ended_at_ns") or 0),
            "status": {"code": 1 if s.get("status_code") == "OK" else 2},
            "durationMs": s.get("duration_ms"),
            "attributes": attrs,
        })
    return {
        "resourceSpans": [
            {
                "resource": {
                    "attributes": [
                        {"key": "service.name", "value": {"stringValue": "ai-studio"}},
                        {"key": "telemetry.schema", "value": {"stringValue": OTEL_SCHEMA_VERSION}},
                    ]
                },
                "scopeSpans": [
                    {
                        "scope": {"name": "ai-studio.gateway", "version": "1.0"},
                        "spans": otlp_spans,
                    }
                ],
            }
        ]
    }


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "summary"
    if cmd == "summary":
        print(json.dumps(summarize_spans(), indent=2))
        return 0
    if cmd == "spans":
        limit = int(sys.argv[2]) if len(sys.argv) > 2 else 25
        print(json.dumps({"ok": True, "spans": query_recent_spans(limit=limit)}, indent=2))
        return 0
    if cmd == "export":
        limit = int(sys.argv[2]) if len(sys.argv) > 2 else 50
        print(json.dumps(export_otlp_json(limit=limit), indent=2))
        return 0
    print("Usage: otel_spans.py [summary|spans [limit]|export [limit]]")
    return 2


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""AI Studio Device Pairing, Credential Rotation, Rate Limiting & Request Intelligence."""
from __future__ import annotations

import hashlib
import json
import os
import queue
import secrets
import threading
import time
from collections import deque
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from integrations.core import schema as nextgen_schema

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent


def _utc() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class ActivityEventBus:
    """Thread-safe Server-Sent Events broadcast bus for live request & model activity."""

    def __init__(self, max_subscribers: int = 32):
        self._lock = threading.Lock()
        self._subscribers: list[queue.Queue] = []
        self._max_subscribers = max_subscribers

    def subscribe(self) -> queue.Queue:
        q: queue.Queue = queue.Queue(maxsize=100)
        with self._lock:
            if len(self._subscribers) >= self._max_subscribers:
                self._subscribers.pop(0)
            self._subscribers.append(q)
        return q

    def unsubscribe(self, q: queue.Queue) -> None:
        with self._lock:
            if q in self._subscribers:
                self._subscribers.remove(q)

    def publish(self, event_type: str, payload: dict[str, Any]) -> None:
        msg = {"type": event_type, "at": _utc(), "data": payload}
        with self._lock:
            dead = []
            for q in self._subscribers:
                try:
                    q.put_nowait(msg)
                except queue.Full:
                    dead.append(q)
            for q in dead:
                self._subscribers.remove(q)


class RateLimiter:
    """In-memory per-client sliding-window RPM rate limiter."""

    def __init__(self):
        self._lock = threading.Lock()
        self._windows: dict[str, deque[float]] = {}

    def allow(self, client_id: str, rpm: int) -> tuple[bool, int]:
        if rpm <= 0:
            return True, 0
        now = time.monotonic()
        cutoff = now - 60.0
        with self._lock:
            dq = self._windows.setdefault(client_id, deque())
            while dq and dq[0] < cutoff:
                dq.popleft()
            if len(dq) >= rpm:
                retry_after = max(1, int(60 - (now - dq[0])))
                return False, retry_after
            dq.append(now)
            return True, 0


class DeviceAuthAndAttribution:
    def __init__(self, db_path: Path | str | None = None):
        self.db_path = Path(db_path) if db_path else (Path(os.environ.get("AI_STUDIO_ROOT", str(STUDIO_ROOT))) / "registry" / "studio.db")
        nextgen_schema.ensure_schema(self.db_path)
        self.limiter = RateLimiter()
        self.bus = ActivityEventBus()

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    # ------------------------------------------------------------------
    # Pairing & Device Lifecycle
    # ------------------------------------------------------------------
    def create_pairing(
        self,
        *,
        device_name: str,
        platform: str = "macos",
        app_name: str = "client",
        scopes: list[str],
        rate_limit_rpm: int = 60,
        ttl_seconds: int = 600,
    ) -> dict[str, Any]:
        code = "ais_pair_" + secrets.token_urlsafe(18)
        code_sha = hashlib.sha256(code.encode("utf-8")).hexdigest()
        pairing_id = "pair_" + secrets.token_hex(6)
        now = _utc()
        exp = (datetime.now(timezone.utc) + timedelta(seconds=max(60, min(ttl_seconds, 3600)))).strftime("%Y-%m-%dT%H:%M:%SZ")
        scope_str = ",".join(sorted(set(scopes)))
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO device_pairings(
                    code_sha256, pairing_id, device_name, platform, app_name,
                    scopes, rate_limit_rpm, expires_at, created_at
                ) VALUES(?,?,?,?,?,?,?,?,?)
                """,
                (code_sha, pairing_id, device_name[:60], platform[:32], app_name[:60], scope_str, int(rate_limit_rpm), exp, now),
            )
            c.commit()
        return {
            "pairing_id": pairing_id,
            "pairing_code": code,
            "device_name": device_name[:60],
            "platform": platform[:32],
            "app_name": app_name[:60],
            "scopes": scope_str,
            "rate_limit_rpm": int(rate_limit_rpm),
            "expires_at": exp,
        }

    def claim_pairing(
        self,
        *,
        pairing_code: str,
        source_ip: str | None = None,
        token_ttl_days: int | None = None,
    ) -> dict[str, Any]:
        code_sha = hashlib.sha256(pairing_code.strip().encode("utf-8")).hexdigest()
        now = _utc()
        with self._conn() as c:
            row = c.execute("SELECT * FROM device_pairings WHERE code_sha256=?", (code_sha,)).fetchone()
            if not row:
                raise ValueError("Invalid pairing code")
            if row["claimed_at"]:
                raise ValueError("Pairing code already claimed")
            if row["expires_at"] < now:
                raise ValueError("Pairing code expired")

            cid = secrets.token_hex(5)
            device_id = "dev_" + secrets.token_hex(6)
            cred_id = "cred_" + secrets.token_hex(6)
            raw_token = "ais_" + secrets.token_urlsafe(28)
            token_sha = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
            exp_at = None
            if token_ttl_days and token_ttl_days > 0:
                exp_at = (datetime.now(timezone.utc) + timedelta(days=int(token_ttl_days))).strftime("%Y-%m-%dT%H:%M:%SZ")

            c.execute(
                "INSERT INTO api_clients(id,name,token_sha256,created_at,last_used_at,revoked,note,scopes) VALUES(?,?,?,?,?,?,?,?)",
                (cid, row["device_name"], token_sha, now, now, 0, f"{row['app_name']} ({row['platform']})", row["scopes"]),
            )
            c.execute(
                """
                INSERT INTO client_devices(
                    client_id, device_id, platform, app_name, credential_id,
                    expires_at, rate_limit_rpm, last_ip, updated_at
                ) VALUES(?,?,?,?,?,?,?,?,?)
                """,
                (cid, device_id, row["platform"], row["app_name"], cred_id, exp_at, row["rate_limit_rpm"], source_ip, now),
            )
            c.execute(
                "UPDATE device_pairings SET claimed_at=?, claimed_client_id=? WHERE code_sha256=?",
                (now, cid, code_sha),
            )
            c.commit()

        self.bus.publish("device_paired", {"client_id": cid, "device_id": device_id, "name": row["device_name"], "app_name": row["app_name"]})
        return {
            "client_id": cid,
            "device_id": device_id,
            "credential_id": cred_id,
            "name": row["device_name"],
            "platform": row["platform"],
            "app_name": row["app_name"],
            "scopes": row["scopes"].split(","),
            "rate_limit_rpm": row["rate_limit_rpm"],
            "expires_at": exp_at,
            "token": raw_token,
        }

    def list_devices(self) -> list[dict[str, Any]]:
        with self._conn() as c:
            rows = c.execute(
                """
                SELECT a.id, a.name, a.created_at, a.last_used_at, a.revoked, a.note, a.scopes,
                       d.device_id, d.platform, d.app_name, d.credential_id, d.expires_at,
                       d.rate_limit_rpm, d.last_ip, d.rotated_at
                FROM api_clients a
                LEFT JOIN client_devices d ON d.client_id = a.id
                ORDER BY a.created_at DESC
                """
            ).fetchall()
        out = []
        for r in rows:
            d = dict(r)
            d["scopes"] = [s.strip() for s in (d.get("scopes") or "").split(",") if s.strip()]
            d["status"] = "revoked" if d.get("revoked") else ("expired" if (d.get("expires_at") and d["expires_at"] < _utc()) else "active")
            out.append(d)
        return out

    def rotate_token(self, client_id: str) -> dict[str, Any]:
        raw_token = "ais_" + secrets.token_urlsafe(28)
        token_sha = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
        cred_id = "cred_" + secrets.token_hex(6)
        now = _utc()
        with self._conn() as c:
            row = c.execute("SELECT id, name, revoked FROM api_clients WHERE id=?", (client_id,)).fetchone()
            if not row:
                raise KeyError("Client not found")
            if row["revoked"]:
                raise ValueError("Cannot rotate a revoked client")
            c.execute("UPDATE api_clients SET token_sha256=? WHERE id=?", (token_sha, client_id))
            c.execute(
                """
                INSERT INTO client_devices(client_id, device_id, platform, app_name, credential_id, rotated_at, updated_at)
                VALUES(?, ?, 'unknown', 'client', ?, ?, ?)
                ON CONFLICT(client_id) DO UPDATE SET
                    credential_id=excluded.credential_id,
                    rotated_at=excluded.rotated_at,
                    updated_at=excluded.updated_at
                """,
                (client_id, "dev_" + client_id, cred_id, now, now),
            )
            c.commit()
        self.bus.publish("device_rotated", {"client_id": client_id, "credential_id": cred_id})
        return {"client_id": client_id, "credential_id": cred_id, "token": raw_token, "rotated_at": now}

    def get_device_meta(self, client_id: str) -> dict[str, Any]:
        with self._conn() as c:
            row = c.execute("SELECT * FROM client_devices WHERE client_id=?", (client_id,)).fetchone()
        return dict(row) if row else {}

    def touch_client_ip(self, client_id: str, ip: str | None) -> None:
        if not ip:
            return
        try:
            with self._conn() as c:
                c.execute("UPDATE client_devices SET last_ip=?, updated_at=? WHERE client_id=?", (ip, _utc(), client_id))
                c.commit()
        except Exception:
            pass

    # ------------------------------------------------------------------
    # Request Attribution Ledger (Metadata-Only, Zero Secret Leakage)
    # ------------------------------------------------------------------
    def log_request(
        self,
        *,
        request_id: str,
        client_id: str,
        client_name: str,
        method: str,
        endpoint: str,
        status_code: int,
        status: str,
        exec_ms: int,
        device_id: str | None = None,
        app_name: str | None = None,
        platform: str | None = None,
        credential_id: str | None = None,
        source_ip: str | None = None,
        requested_model: str | None = None,
        selected_model: str | None = None,
        provider: str | None = None,
        task_type: str | None = None,
        job_id: str | None = None,
        asset_ids: list[str] | None = None,
        input_tokens: int | None = None,
        output_tokens: int | None = None,
        bytes_in: int | None = None,
        bytes_out: int | None = None,
        error_code: str | None = None,
        cancelled: bool = False,
        started_at: str | None = None,
    ) -> None:
        now = _utc()
        st = started_at or now
        try:
            with self._conn() as c:
                c.execute(
                    """
                    INSERT OR REPLACE INTO request_logs(
                        request_id, client_id, client_name, device_id, app_name, platform,
                        credential_id, source_ip, method, endpoint, requested_model, selected_model,
                        provider, task_type, job_id, asset_ids_json, status_code, status,
                        exec_ms, input_tokens, output_tokens, bytes_in, bytes_out,
                        error_code, cancelled, started_at, finished_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                    """,
                    (
                        request_id, client_id, client_name, device_id, app_name, platform,
                        credential_id, source_ip, method, endpoint, requested_model, selected_model,
                        provider, task_type, job_id, json.dumps(asset_ids or []), int(status_code), status,
                        int(exec_ms), input_tokens, output_tokens, bytes_in, bytes_out,
                        error_code, 1 if cancelled else 0, st, now,
                    ),
                )
                self._log_write_count = getattr(self, "_log_write_count", 0) + 1
                if self._log_write_count % 250 == 0:
                    c.execute(
                        """DELETE FROM request_logs WHERE request_id NOT IN (
                            SELECT request_id FROM request_logs ORDER BY started_at DESC LIMIT 5000
                        )"""
                    )
                c.commit()
            self.bus.publish(
                "request",
                {
                    "request_id": request_id,
                    "client_id": client_id,
                    "client_name": client_name,
                    "device_id": device_id,
                    "app_name": app_name,
                    "method": method,
                    "endpoint": endpoint,
                    "model": selected_model or requested_model,
                    "provider": provider,
                    "status_code": status_code,
                    "status": status,
                    "exec_ms": exec_ms,
                },
            )
        except Exception:
            pass

    def query_requests(
        self,
        *,
        requester_client_id: str,
        is_master: bool,
        client_id: str | None = None,
        device_id: str | None = None,
        app_name: str | None = None,
        model: str | None = None,
        provider: str | None = None,
        status: str | None = None,
        request_id: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, Any]:
        sql = "SELECT * FROM request_logs WHERE 1=1"
        params: list[Any] = []
        if not is_master:
            sql += " AND client_id=?"
            params.append(requester_client_id)
        elif client_id:
            sql += " AND client_id=?"
            params.append(client_id)
        if device_id:
            sql += " AND device_id=?"
            params.append(device_id)
        if app_name:
            sql += " AND app_name=?"
            params.append(app_name)
        if model:
            sql += " AND (selected_model=? OR requested_model=?)"
            params.extend([model, model])
        if provider:
            sql += " AND provider=?"
            params.append(provider)
        if status:
            sql += " AND status=?"
            params.append(status)
        if request_id:
            sql += " AND request_id=?"
            params.append(request_id)
        count_sql = sql.replace("SELECT *", "SELECT COUNT(*)", 1)
        sql += " ORDER BY started_at DESC LIMIT ? OFFSET ?"
        lim = max(1, min(int(limit), 200))
        off = max(0, int(offset))
        with self._conn() as c:
            total = c.execute(count_sql, params).fetchone()[0]
            rows = c.execute(sql, params + [lim, off]).fetchall()
        items = []
        for r in rows:
            d = dict(r)
            d["asset_ids"] = json.loads(d.pop("asset_ids_json", "[]") or "[]")
            items.append(d)
        return {"requests": items, "total": total, "limit": lim, "offset": off}

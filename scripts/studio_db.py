#!/usr/bin/env python3
"""Studio job registry: parameterised CRUD CLI.

All SQL is written inline as bound placeholders. Schema lives in
studio_schema.sql and is applied by the `ai-studio` CLI via the sqlite3 binary.
Database: ~/AI-Studio/registry/studio.db (WAL mode).
"""
import base64
import json
import os
import sqlite3
import sys
import uuid
from datetime import datetime, timezone

_DEFAULT_STUDIO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = os.environ.get("AI_STUDIO_DB", os.path.join(_DEFAULT_STUDIO, "registry", "studio.db"))


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except Exception:
        return False


class _ClosingConnection(sqlite3.Connection):
    def __exit__(self, exc_type, exc_val, exc_tb):
        try:
            return super().__exit__(exc_type, exc_val, exc_tb)
        finally:
            try:
                self.close()
            except Exception:
                pass


def conn():
    c = sqlite3.connect(DB, timeout=15, factory=_ClosingConnection)
    c.row_factory = sqlite3.Row
    c.execute("PRAGMA busy_timeout=15000")
    c.execute("PRAGMA journal_mode=WAL")
    c.execute("PRAGMA synchronous=NORMAL")
    return c


def arg(name, default=None, required=False):
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1]
    if required:
        raise SystemExit("missing " + name)
    return default


def out(obj):
    print(json.dumps(obj, indent=2, default=str))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "help"
    os.makedirs(os.path.dirname(DB), exist_ok=True)
    c = conn()

    if cmd == "job-add":
        jid = arg("--id") or uuid.uuid4().hex[:12]
        t = now()
        cap = arg("--capability", required=True)
        est = arg("--est-mb")
        c.execute(
            "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner,payload_b64,est_memory_mb,client) VALUES(?,?,?,?,?,?,?,?,?,?)",
            (jid, t, t, cap, "QUEUED", arg("--model"), arg("--owner", "studio"),
             arg("--payload-b64"), int(est) if est else None, arg("--client")))
        c.execute(
            "INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
            (jid, t, "created", cap))
        c.commit()
        out({"ok": True, "id": jid, "state": "QUEUED"})

    elif cmd == "job-set":
        jid = arg("--id", required=True)
        row = c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
        if not row:
            raise SystemExit("job not found")
        cur = dict(row)

        def pick(name, key, cast=int):
            if name in sys.argv:
                v = arg(name)
                return cast(v) if v not in (None, "") else None
            return cur.get(key)

        c.execute(
            "UPDATE jobs SET state=?, output_path=?, error=?, pid=?, peak_memory_mb=?, est_memory_mb=?, receipt_file=?, cancel_requested=?, attempts=?, next_attempt_at=?, wait_reason=?, lease_id=?, client=?, updated_at=? WHERE id=?",
            (pick("--state", "state", str) or cur["state"],
             pick("--output", "output_path", str),
             pick("--error", "error", str),
             pick("--pid", "pid", int),
             pick("--peak-mb", "peak_memory_mb", int),
             pick("--est-mb", "est_memory_mb", int),
             pick("--receipt-file", "receipt_file", str),
             pick("--cancel-requested", "cancel_requested", int) or 0,
             pick("--attempts", "attempts", int) or 0,
             pick("--next-attempt", "next_attempt_at", str),
             pick("--wait-reason", "wait_reason", str),
             pick("--lease-id", "lease_id", str),
             pick("--client", "client", str),
             now(), jid))
        c.commit()
        out(dict(c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()))

    elif cmd == "job-get":
        row = c.execute("SELECT * FROM jobs WHERE id=?",
                        (arg("--id", required=True),)).fetchone()
        out(dict(row) if row else {"ok": False, "error": "not found"})

    elif cmd == "job-next":
        caps_i = [x.strip() for x in os.environ.get("AI_STUDIO_CAP_FILTER", "").split(",") if x.strip()]
        caps_e = [x.strip() for x in os.environ.get("AI_STUDIO_CAP_EXCLUDE", "").split(",") if x.strip()]
        claim = "--claim" in sys.argv
        if claim:
            c.execute("BEGIN IMMEDIATE")
        t = now()
        sql = (
            "SELECT * FROM jobs WHERE state IN ('QUEUED','WAITING_FOR_MEMORY','WAITING_FOR_LEASE') "
            "AND (next_attempt_at IS NULL OR next_attempt_at<=?) "
        )
        params = [t]
        if caps_i:
            sql += "AND capability IN (" + ",".join("?" for _ in caps_i) + ") "
            params.extend(caps_i)
        if caps_e:
            sql += "AND capability NOT IN (" + ",".join("?" for _ in caps_e) + ") "
            params.extend(caps_e)
        sql += "ORDER BY created_at ASC LIMIT 1"
        row = c.execute(sql, params).fetchone()
        if row and claim:
            cur = c.execute(
                "UPDATE jobs SET state='CLAIMING', updated_at=? WHERE id=? "
                "AND state IN ('QUEUED','WAITING_FOR_MEMORY','WAITING_FOR_LEASE')",
                (t, row["id"]),
            )
            c.commit()
            print(row["id"] if cur.rowcount == 1 else "")
        else:
            if claim:
                c.rollback()
            print(row["id"] if row else "")

    elif cmd == "lock-acquire":
        gid = arg("--gid", required=True)
        pid = int(arg("--pid", required=True))
        ttl = int(arg("--ttl", "7200"))
        if pid <= 0:
            raise SystemExit("--pid must be positive")
        c.execute("CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER)")
        c.commit()
        c.execute("BEGIN IMMEDIATE")
        row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
        epoch = int(datetime.now(timezone.utc).timestamp())
        if row:
            if pid_alive(row["pid"]):
                c.rollback()
                out({"ok": False, "held": True})
                sys.exit(2)
            c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=? AND pid=? AND at=?",
                      (row["gid"], row["pid"], row["at"]))
        c.execute("INSERT INTO gw_lock(id,gid,pid,at) VALUES(1,?,?,?)", (gid, pid, epoch))
        c.commit()
        out({"ok": True, "gid": gid, "pid": pid})

    elif cmd == "lock-release":
        gid = arg("--gid", required=True)
        c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=?", (gid,))
        c.commit()
        out({"ok": True, "released": c.total_changes})

    elif cmd == "lock-state":
        c.execute("CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER)")
        row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
        if not row:
            out({"state": "free"})
        else:
            epoch = int(datetime.now(timezone.utc).timestamp())
            age = epoch - int(row["at"] or 0)
            if not pid_alive(row["pid"]):
                out({"state": "stale", "job": row["gid"], "pid": row["pid"], "age": age})
            else:
                out({"state": "held", "job": row["gid"], "pid": row["pid"], "age": age})

    elif cmd == "lease-add":
        lid = uuid.uuid4().hex[:12]
        ttl = int(arg("--ttl", "300"))
        t = now()
        exp = datetime.fromtimestamp(
            datetime.now(timezone.utc).timestamp() + ttl, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ")
        c.execute(
            "INSERT INTO model_leases(id,model,job_id,owner,acquired_at,renewed_at,expires_at,state,note) VALUES(?,?,?,?,?,?,?,?,?)",
            (lid, arg("--model", required=True), arg("--job"), "studio", t, t, exp,
             "active", arg("--note", "")))
        c.commit()
        out({"ok": True, "lease": lid, "expires_at": exp})

    elif cmd == "lease-renew":
        ttl = int(arg("--ttl", "300"))
        exp = datetime.fromtimestamp(
            datetime.now(timezone.utc).timestamp() + ttl, timezone.utc
        ).strftime("%Y-%m-%dT%H:%M:%SZ")
        c.execute(
            "UPDATE model_leases SET renewed_at=?, expires_at=? WHERE id=? AND state='active'",
            (now(), exp, arg("--id", required=True)))
        c.commit()
        out({"ok": True, "expires_at": exp, "renewed": c.total_changes})

    elif cmd == "lease-release":
        if arg("--id"):
            c.execute("UPDATE model_leases SET state='released' WHERE id=?", (arg("--id"),))
        elif arg("--job"):
            c.execute("UPDATE model_leases SET state='released' WHERE job_id=? AND state='active'",
                      (arg("--job"),))
        else:
            raise SystemExit("lease-release needs --id or --job")
        c.commit()
        out({"ok": True})

    elif cmd == "lease-sweep":
        c.execute("UPDATE model_leases SET state='expired' WHERE state='active' AND expires_at<=?",
                  (now(),))
        c.commit()
        out({"ok": True, "expired": c.total_changes})

    elif cmd == "lease-active":
        m = arg("--model")
        if m:
            rows = c.execute(
                "SELECT * FROM model_leases WHERE state='active' AND expires_at>? AND model=? ORDER BY acquired_at",
                (now(), m)).fetchall()
        else:
            rows = c.execute(
                "SELECT * FROM model_leases WHERE state='active' AND expires_at>? ORDER BY acquired_at",
                (now(),)).fetchall()
        out([dict(r) for r in rows])

    elif cmd == "usage-set":
        peak = arg("--peak", arg("--peak-mb"))
        c.execute(
            "INSERT INTO model_usage(model,last_used_at,last_job_id,peak_memory_mb,load_count) VALUES(?,?,?,?,1) ON CONFLICT(model) DO UPDATE SET last_used_at=excluded.last_used_at, last_job_id=excluded.last_job_id, peak_memory_mb=CASE WHEN excluded.peak_memory_mb>COALESCE(model_usage.peak_memory_mb,0) THEN excluded.peak_memory_mb ELSE model_usage.peak_memory_mb END, load_count=COALESCE(model_usage.load_count,0)+1",
            (arg("--model", required=True), now(), arg("--job"),
             int(peak) if peak else None))
        c.commit()
        out({"ok": True})

    elif cmd == "usage-list":
        out([dict(r) for r in c.execute(
            "SELECT * FROM model_usage ORDER BY last_used_at DESC")])

    elif cmd == "job-list":
        rows = c.execute("SELECT * FROM jobs ORDER BY created_at DESC LIMIT ?",
                         (int(arg("--limit", "30")),)).fetchall()
        out([dict(r) for r in rows])

    elif cmd == "job-active":
        rows = c.execute(
            "SELECT * FROM jobs WHERE state NOT IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED') ORDER BY created_at").fetchall()
        out([dict(r) for r in rows])

    elif cmd == "event":
        c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                  (arg("--job"), now(), arg("--kind", "note"), arg("--detail", "")))
        c.commit()
        out({"ok": True})

    elif cmd == "events":
        rows = c.execute("SELECT * FROM events WHERE job_id=? ORDER BY id",
                         (arg("--job", required=True),)).fetchall()
        out([dict(r) for r in rows])

    elif cmd == "approval-add":
        aid = uuid.uuid4().hex[:10]
        c.execute(
            "INSERT INTO approvals(id,job_id,reason,created_at,state) VALUES(?,?,?,?,?)",
            (aid, arg("--job"), arg("--reason", ""), now(), "pending"))
        c.commit()
        out({"ok": True, "id": aid})

    elif cmd == "approval-list":
        rows = c.execute("SELECT * FROM approvals ORDER BY created_at DESC").fetchall()
        out([dict(r) for r in rows])

    elif cmd == "approval-decide":
        c.execute("UPDATE approvals SET state=? WHERE id=?",
                  (arg("--state", required=True), arg("--id", required=True)))
        c.commit()
        out({"ok": True})

    elif cmd == "model-upsert":
        c.execute(
            "INSERT INTO models(id,source,format,quant,size_bytes,license,revision,verified,updated_at) VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET source=excluded.source, format=excluded.format, quant=excluded.quant, size_bytes=excluded.size_bytes, license=excluded.license, revision=excluded.revision, verified=excluded.verified, updated_at=excluded.updated_at",
            (arg("--id", required=True), arg("--source"), arg("--format"),
             arg("--quant"), int(arg("--size-bytes", "0") or 0),
             arg("--license"), arg("--revision"), int(arg("--verified", "0")),
             now()))
        c.commit()
        out({"ok": True})

    elif cmd == "model-list":
        out([dict(r) for r in c.execute("SELECT * FROM models ORDER BY id").fetchall()])

    elif cmd == "usage-add":
        raw = base64.b64decode(arg("--b64", required=True)).decode("utf-8")
        d = json.loads(raw)
        c.execute(
            "INSERT OR IGNORE INTO usage_events(id,job_id,started_at,completed_at,model,instance,runtime,capability,client,source,status,input_tokens,output_tokens,reasoning_tokens,cached_tokens,total_tokens,ttft_ms,queue_ms,load_ms,infer_ms,e2e_ms,tps,prompt_tps,est_mem_mb,peak_mem_mb,error_category,cancelled,measurement,meta_json) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (d.get("id"), d.get("job_id"), d.get("started_at"), d.get("completed_at"),
             d.get("model"), d.get("instance"), d.get("runtime"), d.get("capability"),
             d.get("client"), d.get("source"), d.get("status"), d.get("input_tokens"),
             d.get("output_tokens"), d.get("reasoning_tokens"), d.get("cached_tokens"),
             d.get("total_tokens"), d.get("ttft_ms"), d.get("queue_ms"), d.get("load_ms"),
             d.get("infer_ms"), d.get("e2e_ms"), d.get("tps"), d.get("prompt_tps"),
             d.get("est_mem_mb"), d.get("peak_mem_mb"), d.get("error_category"),
             d.get("cancelled", 0), d.get("measurement"), d.get("meta_json")))
        c.commit()
        out({"ok": True, "id": d.get("id")})

    elif cmd == "client-add":
        cid = arg("--id") or uuid.uuid4().hex[:10]
        c.execute(
            "INSERT INTO api_clients(id,name,token_sha256,created_at,last_used_at,revoked,note) VALUES(?,?,?,?,?,?,?)",
            (cid, arg("--name", required=True), arg("--hash", required=True), now(), None, 0,
             arg("--note", "")))
        c.commit()
        out({"ok": True, "id": cid})

    elif cmd == "client-list":
        rows = c.execute(
            "SELECT id,name,created_at,last_used_at,revoked,note FROM api_clients ORDER BY created_at DESC").fetchall()
        out([dict(r) for r in rows])

    elif cmd == "client-revoke":
        c.execute("UPDATE api_clients SET revoked=1 WHERE id=?", (arg("--id", required=True),))
        c.commit()
        out({"ok": True, "revoked": c.total_changes})

    elif cmd == "stat":
        out({"db": DB,
             "jobs": c.execute("SELECT COUNT(*) FROM jobs").fetchone()[0],
             "by_state": {r[0]: r[1] for r in c.execute(
                 "SELECT state,COUNT(*) FROM jobs GROUP BY state")},
             "approvals_pending": c.execute(
                 "SELECT COUNT(*) FROM approvals WHERE state='pending'").fetchone()[0]})
    else:
        print(__doc__)
    c.close()


if __name__ == "__main__":
    main()

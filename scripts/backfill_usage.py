#!/usr/bin/env python3
"""One-time backfill of usage_events from existing job rows and output JSON.

Rules:
  * only terminal jobs already in the registry;
  * tokens only from runtime-reported `usage` in the output JSON;
  * durations derived from job timestamps and the `started` event;
  * measurement = exact when runtime tokens exist, otherwise partial;
  * source = "backfill" so imported history is distinguishable;
  * idempotent: skips jobs that already have a usage event.
"""
import json
import os
import sqlite3
from datetime import datetime

_DEFAULT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = os.environ.get("AI_STUDIO_DB", os.path.join(_DEFAULT_ROOT, "registry", "studio.db"))


def epoch(iso):
    try:
        return datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ").timestamp()
    except Exception:
        return None


def runtime_for(cap, model):
    if cap in ("image", "image_edit"):
        return "mflux"
    if cap in ("tts", "stt"):
        return "mlx-audio"
    if cap == "music":
        return "acestep"
    if cap == "audio_op":
        return "ffmpeg"
    if cap == "mode_set":
        return "native"
    if cap in ("rag_ingest", "rag_query", "rag_answer"):
        return "sqlite+llama.cpp"
    if model and "27b" in model.lower():
        return "mlx"
    return "llama.cpp" if model else "none"


def main():
    db = sqlite3.connect(DB, timeout=20)
    db.row_factory = sqlite3.Row
    rows = db.execute("SELECT j.* FROM jobs j LEFT JOIN usage_events u ON u.job_id=j.id WHERE u.id IS NULL AND ?=? AND j.state IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED') AND j.created_at >= '2026-11-28' AND j.capability NOT IN ('mode_set','test','model_load','model_unload') AND COALESCE(j.model,'') NOT IN ('x','recovery-probe') ORDER BY j.created_at", (1, 1)).fetchall()
    inserted = 0
    for job in rows:
        started_evt = db.execute("SELECT at FROM events WHERE job_id=? AND kind='started' ORDER BY id LIMIT 1", (job["id"],)).fetchone()
        start_iso = started_evt["at"] if started_evt else None
        end_iso = job["updated_at"]
        c0, c2 = epoch(job["created_at"]), epoch(end_iso)
        c1 = epoch(start_iso) if start_iso else None
        # A job with no started event never ran inference: queue only, no infer time.
        queue_ms = int(((c1 if c1 else c2) - c0) * 1000) if c0 and c2 else None
        infer_ms = int((c2 - c1) * 1000) if c1 and c2 else None
        e2e_ms = int((c2 - c0) * 1000) if c0 and c2 else None

        in_tok = out_tok = reas = total = None
        measurement = "partial"
        out = job["output_path"]
        if out and out.endswith(".json"):
            try:
                with open(out, "r", encoding="utf-8") as f:
                    body = json.load(f)
                usage = body.get("usage") if isinstance(body, dict) else None
                if isinstance(usage, dict):
                    in_tok = usage.get("prompt_tokens")
                    completion = usage.get("completion_tokens")
                    details = usage.get("completion_tokens_details") or {}
                    reas = details.get("reasoning_tokens")
                    if isinstance(completion, int):
                        out_tok = completion - (reas if isinstance(reas, int) else 0)
                    if isinstance(in_tok, int) and isinstance(completion, int):
                        total = in_tok + completion
                        measurement = "exact"
            except Exception:
                pass

        tps = round(out_tok / (infer_ms / 1000), 2) if out_tok and infer_ms and infer_ms > 0 else None
        errcat = None
        if job["state"] == "CANCELLED":
            errcat = "cancelled"
        elif job["state"] == "FAILED":
            errcat = "runtime"
        elif job["state"] == "INTERRUPTED":
            errcat = "interrupted"

        db.execute("INSERT OR IGNORE INTO usage_events(id,job_id,started_at,completed_at,model,instance,runtime,capability,client,source,status,input_tokens,output_tokens,reasoning_tokens,cached_tokens,total_tokens,ttft_ms,queue_ms,load_ms,infer_ms,e2e_ms,tps,prompt_tps,est_mem_mb,peak_mem_mb,error_category,cancelled,measurement,meta_json) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", ("u-" + job["id"], job["id"], job["created_at"], end_iso, job["model"], job["model"], runtime_for(job["capability"], job["model"]), job["capability"], job["client"], "backfill", job["state"], in_tok, out_tok, reas, None, total, None, queue_ms, None, infer_ms, e2e_ms, tps, None, job["est_memory_mb"], job["peak_memory_mb"], errcat, 1 if job["state"] == "CANCELLED" else 0, measurement, "{}"))
        inserted += 1
    db.commit()
    total_events = db.execute("SELECT COUNT(*) FROM usage_events WHERE ?=?", (1, 1)).fetchone()[0]
    with_tokens = db.execute("SELECT COUNT(*) FROM usage_events WHERE measurement='exact' AND ?=?", (1, 1)).fetchone()[0]
    db.close()
    print(json.dumps({"backfilled": inserted, "events_total": total_events,
                      "events_with_runtime_tokens": with_tokens}, indent=2))


if __name__ == "__main__":
    main()

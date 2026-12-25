#!/usr/bin/env python3
"""Training dataset validator and deterministic splitter (stdlib only).

Reads JSONL, JSON array, or CSV. Detects a supported training schema, validates
rows, computes SHA-256, writes a versioned cleaned dataset and split manifests.
Original input is never modified. No network, no shell, no model calls.
"""
import argparse
import csv
import hashlib
import json
import os
import random
import re
import sys
from datetime import datetime, timezone

ROOT = os.environ.get("AI_STUDIO_TRAINING_ROOT",
                      os.path.join(os.environ.get("AI_STUDIO_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "training"))
MAX_BYTES = 100 * 1024 * 1024
HOME = os.path.expanduser("~")


def utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def safe_input(path):
    real = os.path.realpath(path)
    if os.path.commonpath([os.path.realpath(HOME), real]) != os.path.realpath(HOME):
        raise ValueError("dataset must be under home")
    for sub in ("config", "registry", "scripts", "native", "integrations", "environments"):
        protected = os.path.realpath(os.path.join(os.environ.get("AI_STUDIO_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), sub))
        if real == protected or real.startswith(protected + os.sep):
            raise ValueError("dataset path is protected")
    if os.path.getsize(real) > MAX_BYTES:
        raise ValueError("dataset exceeds 100 MiB")
    return real


def load_rows(path):
    ext = os.path.splitext(path)[1].lower()
    if ext == ".jsonl":
        rows = []
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line:
                    rows.append(json.loads(line))
        return rows
    if ext == ".json":
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, list) else [data]
    if ext == ".csv":
        with open(path, newline="", encoding="utf-8") as fh:
            return list(csv.DictReader(fh))
    if ext == ".txt":
        with open(path, encoding="utf-8") as fh:
            return [{"text": line.strip()} for line in fh if line.strip()]
    raise ValueError("unsupported dataset format")


def schema_of(row):
    if not isinstance(row, dict):
        return None
    if isinstance(row.get("messages"), list) and row["messages"]:
        return "messages"
    if "prompt" in row and "completion" in row:
        return "prompt_completion"
    if "instruction" in row and "output" in row:
        return "instruction"
    if "text" in row:
        return "text"
    return None


def valid_row(row, schema):
    if schema == "messages":
        msgs = row.get("messages")
        if not isinstance(msgs, list) or not msgs:
            return False
        return all(isinstance(m, dict) and m.get("role") in {"system", "user", "assistant"}
                   and isinstance(m.get("content"), str) and m["content"].strip()
                   for m in msgs)
    if schema == "prompt_completion":
        return all(isinstance(row.get(k), str) and row[k].strip() for k in ("prompt", "completion"))
    if schema == "instruction":
        return isinstance(row.get("instruction"), str) and isinstance(row.get("output"), str) \
            and bool(row["instruction"].strip()) and bool(row["output"].strip())
    if schema == "text":
        return isinstance(row.get("text"), str) and bool(row["text"].strip())
    return False


def normalize(row, schema):
    if schema == "messages":
        return {"messages": [{"role": m["role"], "content": m["content"].strip()}
                             for m in row["messages"]]}
    if schema == "prompt_completion":
        return {"prompt": row["prompt"].strip(), "completion": row["completion"].strip()}
    if schema == "instruction":
        user_msg = row["instruction"].strip()
        extra_in = row.get("input")
        if isinstance(extra_in, str) and extra_in.strip():
            user_msg = f"{user_msg}\n\n{extra_in.strip()}"
        return {
            "messages": [
                {"role": "user", "content": user_msg},
                {"role": "assistant", "content": row["output"].strip()},
            ]
        }
    return {"text": row["text"].strip()}


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    pr = sub.add_parser("prepare")
    pr.add_argument("--path", required=True)
    pr.add_argument("--split", type=float, default=0.1)
    pr.add_argument("--seed", type=int, default=42)
    pr.add_argument("--collection", default="training")
    args = p.parse_args()
    try:
        real = safe_input(args.path)
        rows = load_rows(real)
        if not rows:
            raise ValueError("dataset is empty")
        schema = schema_of(rows[0])
        if schema is None:
            raise ValueError("unsupported schema")
        valid = [normalize(r, schema) for r in rows if valid_row(r, schema)]
        duplicates = len(valid) - len({json.dumps(r, sort_keys=True) for r in valid})
        deduped = []
        seen = set()
        for row in valid:
            key = json.dumps(row, sort_keys=True)
            if key not in seen:
                seen.add(key)
                deduped.append(row)
        rng = random.Random(args.seed)
        rng.shuffle(deduped)
        n_eval = max(1, int(len(deduped) * args.split)) if len(deduped) > 1 else 0
        eval_rows = deduped[:n_eval]
        train_rows = deduped[n_eval:]
        data = open(real, "rb").read()
        digest = hashlib.sha256(data).hexdigest()
        dsid = "ds" + digest[:12]
        outdir = os.path.join(ROOT, "datasets", dsid)
        os.makedirs(outdir, exist_ok=True)
        for name, subset in (("train.jsonl", train_rows), ("eval.jsonl", eval_rows), ("valid.jsonl", eval_rows)):
            with open(os.path.join(outdir, name), "w", encoding="utf-8") as fh:
                for row in subset:
                    fh.write(json.dumps(row, sort_keys=True) + "\n")
        manifest = {
            "dataset_id": dsid, "source_path": real, "sha256": digest,
            "schema": schema, "rows": len(rows), "valid_rows": len(valid),
            "invalid_rows": len(rows) - len(valid), "duplicate_rows": duplicates,
            "train_rows": len(train_rows), "eval_rows": len(eval_rows),
            "split": args.split, "seed": args.seed, "created_at": utc(),
            "train_path": os.path.join(outdir, "train.jsonl"),
            "eval_path": os.path.join(outdir, "eval.jsonl"),
            "valid_path": os.path.join(outdir, "valid.jsonl"),
        }
        with open(os.path.join(outdir, "manifest.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, indent=2, sort_keys=True)
        print(json.dumps({"ok": True, "dataset": manifest,
                          "preview": train_rows[:3]}, indent=2))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    sys.exit(main())
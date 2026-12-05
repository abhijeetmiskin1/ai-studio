#!/usr/bin/env python3
"""AI Studio remote worker candidate. Typed jobs only; no shell or network code."""
import json, os, sys

ALLOWED = {"resource_discovery", "dataset", "evaluation"}

def resource_discovery(payload):
    return {"ok": True, "os": sys.platform, "python": sys.version.split()[0],
            "cpu_count": os.cpu_count(), "node": os.uname().nodename if hasattr(os, "uname") else None}

def dataset(payload):
    text = str(payload.get("text") or "")
    op = str(payload.get("operation") or "wordcount")
    if op == "upper": result = text.upper()
    elif op == "reverse": result = text[::-1]
    else: result = len(text.split())
    return {"ok": True, "operation": op, "result": result}

def evaluation(payload):
    expected = payload.get("expected"); actual = payload.get("actual")
    return {"ok": actual == expected, "expected": expected, "actual": actual}

HANDLERS = {"resource_discovery": resource_discovery, "dataset": dataset,
            "evaluation": evaluation}

def main():
    try: job = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"ok": False, "state": "FAILED", "error": "bad job json"})); return 1
    cap = str(job.get("capability") or "")
    if cap not in HANDLERS:
        print(json.dumps({"ok": False, "state": "FAILED", "error": "unsupported capability"})); return 1
    try: result = HANDLERS[cap](job.get("payload") or {})
    except Exception as e: result = {"ok": False, "error": str(e)}
    print(json.dumps({"ok": True, "state": "COMPLETED", "result": result}, indent=2))
    return 0 if result.get("ok") else 2
if __name__ == "__main__": sys.exit(main())
#!/usr/bin/env python3
"""Model code generation with static verification (no process execution).

Execution is performed by scripts/sandbox_run.sh, orchestrated by
scripts/codegen.sh, so this module never spawns a process.

Modes:
  --task "..." --model M [--language python] [--feedback-file F]
      Generate code. If --feedback-file is given, its text is injected as the
      previous failure so the model produces a targeted repair.
Output: JSON with code, static findings and the prompt round used.
"""
import ast
import http.client
import json
import os
import re
import sys
from pathlib import Path

_DEFAULT_ROOT = os.path.realpath(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STUDIO_ROOT = os.path.realpath(os.environ.get("AI_STUDIO_ROOT", _DEFAULT_ROOT))

HOST, PORT = "127.0.0.1", 1234
MAGNITUDE_PORT = int(os.environ.get("AI_STUDIO_MAGNITUDE_PORT", "10100"))
BANNED_IMPORTS = {"subprocess", "socket", "shutil", "ctypes", "multiprocessing"}


def chat(messages, model, max_tokens=1400):
    payload = {"model": model, "messages": messages, "max_tokens": max_tokens,
               "temperature": 0}
    if model.startswith("local:"):
        port, path = MAGNITUDE_PORT, "/inference/v1/chat/completions"
    else:
        port, path = PORT, "/v1/chat/completions"
        payload["reasoning_effort"] = "none"
    conn = http.client.HTTPConnection(HOST, port, timeout=300)
    conn.request("POST", path, body=json.dumps(payload),
                 headers={"Content-Type": "application/json"})
    raw = conn.getresponse().read()
    conn.close()
    try:
        data = json.loads(raw)
    except Exception:
        raise RuntimeError("model endpoint returned non-JSON")
    if "choices" not in data:
        msg = data.get("error") if isinstance(data, dict) else data
        raise RuntimeError("model error: %s" % str(msg)[:200])
    msg = data["choices"][0]["message"]
    return msg.get("content") or msg.get("reasoning_content") or ""


def strip_fences(text):
    if "```" not in text:
        return text.strip()
    parts = text.split("```")
    body = parts[1] if len(parts) > 1 else parts[0]
    if "\n" in body:
        body = body.split("\n", 1)[1]
    return body.strip()


def static_check(code, task):
    findings = []
    ok = True
    try:
        tree = ast.parse(code)
    except SyntaxError as exc:
        return {"syntax": False, "findings": ["syntax error: %s" % exc.msg], "ok": False}

    imports = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for a in node.names:
                imports.add(a.name.split(".")[0])
        elif isinstance(node, ast.ImportFrom) and node.module:
            imports.add(node.module.split(".")[0])
    bad = sorted(imports & BANNED_IMPORTS)
    if bad:
        findings.append("forbidden imports: " + ", ".join(bad))
        ok = False

    low = task.lower()
    if "o(1)" in low or "constant time" in low:
        if re.search(r"\.remove\(", code) or re.search(r"\.pop\(0\)", code):
            findings.append("O(1) requested but list.remove/pop(0) is O(n)")
            ok = False
    if "thread" in low and "lock" in low:
        if not re.search(r"Lock\(|RLock\(|Semaphore\(", code):
            findings.append("thread-safety requested but no lock primitive found")
            ok = False
    if "no recursion" in low or "iterative" in low:
        for node in ast.walk(tree):
            if isinstance(node, ast.FunctionDef):
                recursive = False
                for sub in ast.walk(node):
                    if isinstance(sub, ast.Call) and isinstance(sub.func, ast.Name) and sub.func.id == node.name:
                        recursive = True
                        break
                if recursive:
                    findings.append("function %s is recursive but iterative was requested" % node.name)
                    ok = False
                    break
    return {"syntax": True, "imports": sorted(imports), "findings": findings, "ok": ok}


def main():
    task, model, language, feedback = None, "qwen3.8-9b-distill", "python", ""
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--task" and i + 1 < len(args):
            task = args[i + 1]; i += 2
        elif args[i] == "--model" and i + 1 < len(args):
            model = args[i + 1]; i += 2
        elif args[i] == "--language" and i + 1 < len(args):
            language = args[i + 1]; i += 2
        elif args[i] == "--feedback-file" and i + 1 < len(args):
            p = os.path.realpath(args[i + 1]); i += 2
            if not any(os.path.commonpath([root, p]) == root for root in {STUDIO_ROOT, _DEFAULT_ROOT}):
                print(json.dumps({"ok": False, "error": "feedback file must be inside AI Studio"}))
                return 2
            feedback = Path(p).read_text(encoding="utf-8")
        else:
            i += 1
    if not task:
        print(json.dumps({"ok": False, "error": "usage: code_verify.py --task ..."}))
        return 2

    system = ("You are a coding assistant. Output only %s code, no fences, no commentary. "
              "Satisfy every explicit constraint in the task." % language)
    messages = [{"role": "system", "content": system},
                {"role": "user", "content": task}]
    if feedback:
        messages.append({"role": "user", "content":
                         "A previous attempt failed these checks:\n" + feedback[:1500] +
                         "\nProduce a corrected implementation that satisfies all constraints."})
    try:
        code = strip_fences(chat(messages, model))
    except RuntimeError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 3
    static = static_check(code, task) if language == "python" else {"ok": True, "findings": []}
    print(json.dumps({        "ok": True, "task": task, "model": model, "language": language,
        "round": "repair" if feedback else "initial",
        "code": code, "static": static,
        "limits": ["static checks are heuristic, not a proof",
                   "runtime verification is performed by sandbox_run.sh"],
    }, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

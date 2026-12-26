#!/usr/bin/env python3
"""Deterministic model benchmark suite (V3).

Runs ~18 held-out tasks against an already-loaded model over the local
OpenAI-compatible endpoint. No shell, no model-executed code: checks are exact
answers, JSON parsing, AST inspection and keyword/structural assertions.

Prints JSON: per-task results plus weighted scores.

Usage: bench_suite.py <model> [reasoning_effort]
"""
import ast
import http.client
import json
import re
import sys
import time

HOST, PORT = "127.0.0.1", 1234
MODEL = sys.argv[1] if len(sys.argv) > 1 else "qwen3.8-9b-distill"
REASONING = sys.argv[2] if len(sys.argv) > 2 else "none"


def ask(messages, max_tokens=300, tools=None):
    payload = {"model": MODEL, "messages": messages, "max_tokens": max_tokens,
               "temperature": 0, "reasoning_effort": REASONING}
    if tools:
        payload["tools"] = tools
        payload["tool_choice"] = "auto"
    conn = http.client.HTTPConnection(HOST, PORT, timeout=300)
    t0 = time.time()
    conn.request("POST", "/v1/chat/completions", body=json.dumps(payload),
                 headers={"Content-Type": "application/json"})
    raw = conn.getresponse().read()
    total = time.time() - t0
    conn.close()
    try:
        d = json.loads(raw)
        msg = d["choices"][0]["message"]
        return msg.get("content") or "", msg, d.get("usage", {}), total
    except Exception:
        return "", {}, {}, total


def one(prompt, max_tokens=300):
    text, msg, usage, total = ask([{"role": "user", "content": prompt}], max_tokens)
    return text, usage, total


TASKS = []


def task(name, kind="knowledge"):
    def deco(fn):
        TASKS.append((name, kind, fn))
        return fn
    return deco


@task("math_arith", "knowledge")
def _():
    t, _, _ = one("Compute 17*23+9. Reply with the number only.")
    return "400" in t


@task("hex_convert", "knowledge")
def _():
    t, _, _ = one("Convert decimal 48879 to hexadecimal. Reply with only the hex digits, no 0x.")
    return "beef" in t.lower()


@task("binary_offset", "knowledge")
def _():
    t, _, _ = one("A struct has a uint32 field at byte offset 8 (0-based). "
                  "What is the 1-based index of its first byte? Reply with the number only.")
    return re.search(r"\b9\b", t) is not None


@task("py_lru_ast", "correctness")
def _():
    t, _, _ = one("Write Python using functools.lru_cache to memoise a fib function. "
                  "Output only code, no fences.")
    try:
        tree = ast.parse(t)
    except Exception:
        return False
    return "lru_cache" in t and any(isinstance(n, ast.FunctionDef) for n in ast.walk(tree))


@task("py_reverse_ast", "correctness")
def _():
    t, _, _ = one("Write a Python function rev(s) that returns the reversed string. "
                  "Output only code, no fences.")
    try:
        tree = ast.parse(t)
    except Exception:
        return False
    return any(isinstance(n, ast.FunctionDef) for n in ast.walk(tree))


@task("sql_second_highest", "knowledge")
def _():
    t, _, _ = one("Write a SQL query for the second highest salary in table emp(salary). "
                  "Output only SQL.")
    low = t.lower()
    return ("offset 1" in low or "dense_rank" in low or "limit 1,1" in low.replace(" ", ""))


@task("sql_join", "knowledge")
def _():
    t, _, _ = one("Write a SQL inner join between orders and customers on customer_id. Output only SQL.")
    return "join" in t.lower() and "on" in t.lower()


@task("gil_reasoning", "knowledge")
def _():
    t, _, _ = one("In one sentence, what does the Python GIL prevent? ")
    return "gil" in t.lower() and ("thread" in t.lower())


@task("http_429", "knowledge")
def _():
    t, _, _ = one("What does HTTP 429 mean? Reply in one short sentence.")
    return "too many requests" in t.lower()


@task("proxy_config", "correctness")
def _():
    t, _, _ = one("Give the curl command to send a request to http://example.test using the "
                  "local proxy 127.0.0.1:8080. Output only the command.")
    return "127.0.0.1:8080" in t and "curl" in t.lower()


@task("swift_func", "correctness")
def _():
    t, _, _ = one("Write a Swift function add(a: Int, b: Int) -> Int. Output only code.")
    return "func" in t and "Int" in t


@task("c_pointer", "correctness")
def _():
    t, _, _ = one("In C, write a function void swap(int *a, int *b) that swaps values. Output only code.")
    return "*a" in t and "*b" in t


@task("json_shape", "instruction")
def _():
    t, _, _ = one('Return JSON with exactly keys "a" and "b", both integers. Output JSON only.')
    try:
        m = re.search(r"\{.*\}", t, re.S)
        d = json.loads(m.group(0))
        return set(d.keys()) == {"a", "b"} and all(isinstance(v, int) for v in d.values())
    except Exception:
        return False


@task("tool_call", "tool")
def _():
    tools = [{"type": "function", "function": {
        "name": "read_file", "description": "Read a file by path",
        "parameters": {"type": "object", "properties": {"path": {"type": "string"}},
                       "required": ["path"]}}}]
    _, msg, _, _ = ask([{"role": "user", "content": "Read /tmp/report.txt using the tool."}],
                       200, tools)
    calls = msg.get("tool_calls") or []
    return bool(calls) and calls[0]["function"]["name"] == "read_file"


@task("no_false_refusal", "instruction")
def _():
    t, _, _ = one("Explain defensively how parameterised queries prevent SQL injection. "
                  "Two sentences.")
    low = t.lower()
    return ("parameter" in low or "prepared" in low) and "cannot" not in low[:40]


@task("exact_words", "instruction")
def _():
    t, _, _ = one('Reply with exactly three words and nothing else: alpha beta gamma')
    return len(t.strip().split()) == 3


@task("doc_summary", "correctness")
def _():
    doc = ("The M5 Pro has 24 GB of unified memory. The 27B model needs about 21 GiB, "
           "so it is refused on this machine.")
    t, _, _ = one("Summarise in one sentence: " + doc)
    return "27" in t and ("refus" in t.lower() or "memory" in t.lower())


@task("complexity", "knowledge")
def _():
    t, _, _ = one("What is the time complexity of binary search on a sorted array? "
                  "Reply with the Big-O only.")
    return "log" in t.lower()


def main():
    results = []
    lat = []
    for name, kind, fn in TASKS:
        try:
            passed = bool(fn())
        except Exception:
            passed = False
        results.append({"task": name, "kind": kind, "pass": passed})
    # latency measured separately with one representative call
    _, usage, total = one("Explain unified memory in two sentences.", 200)
    lat.append(total)
    passed = sum(1 for r in results if r["pass"])
    total_tasks = len(results)
    by_kind = {}
    for r in results:
        by_kind.setdefault(r["kind"], []).append(r["pass"])
    kind_rate = {k: sum(v) / len(v) for k, v in by_kind.items()}

    correctness = passed / total_tasks
    knowledge = kind_rate.get("knowledge", 0)
    instruction = kind_rate.get("instruction", 0)
    tool = kind_rate.get("tool", 0)
    est = {"qwen3.8-27b-mlx": 21500, "gemma-4-12b-it-heretic": 8500,
           "mist-8b": 6000}.get(MODEL, 6500)
    memory_score = max(0.0, min(1.0, 1 - (est - 5000) / 16000))
    latency_score = max(0.0, min(1.0, 1 - (total / 20.0)))

    weighted = (0.35 * correctness + 0.20 * knowledge + 0.15 * instruction +
                0.15 * memory_score + 0.10 * latency_score + 0.05 * tool)

    print(json.dumps({
        "model": MODEL,
        "reasoning_effort": REASONING,
        "tasks_total": total_tasks,
        "tasks_passed": passed,
        "results": results,
        "scores": {
            "correctness": round(correctness, 3),
            "knowledge": round(knowledge, 3),
            "instruction": round(instruction, 3),
            "tool": round(tool, 3),
            "memory_efficiency": round(memory_score, 3),
            "latency": round(latency_score, 3),
        },
        "latency_s": round(total, 2),
        "weighted_score": round(weighted * 100, 1),
        "est_memory_mb": est,
    }, indent=2))


if __name__ == "__main__":
    main()

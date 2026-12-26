#!/usr/bin/env python3
"""AI-Studio: LLM throughput benchmark + code-generation capture.

Loopback only (fixed host/port). Measures real tokens/sec from server-reported
usage, separating TTFT from generation.

Prints generated code to stdout only; it writes no files, so model output can be
inspected by a human before anything is executed (studio security rules).

Usage: bench_llm.py <model> [reasoning_effort]
"""
import http.client
import json
import sys
import time

HOST = "127.0.0.1"
PORT = 1234
CHAT_PATH = "/v1/chat/completions"

MODEL = sys.argv[1] if len(sys.argv) > 1 else "qwen3.8-9b-distill"
REASONING = sys.argv[2] if len(sys.argv) > 2 else "none"


def complete(messages, max_tokens=512, temperature=0, timeout=600):
    payload = {
        "model": MODEL,
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": temperature,
        "reasoning_effort": REASONING,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    conn = http.client.HTTPConnection(HOST, PORT, timeout=timeout)
    conn.request("POST", CHAT_PATH, body=json.dumps(payload),
                 headers={"Content-Type": "application/json"})
    resp = conn.getresponse()
    t0 = time.time()
    ttft = None
    text = []
    usage = {}
    try:
        for raw in resp:
            line = raw.decode().strip()
            if not line.startswith("data: "):
                continue
            data = line[6:]
            if data == "[DONE]":
                break
            try:
                obj = json.loads(data)
            except Exception:
                continue
            if obj.get("usage"):
                usage = obj["usage"]
            ch = obj.get("choices") or []
            if not ch:
                continue
            delta = ch[0].get("delta") or {}
            piece = delta.get("content")
            if piece:
                if ttft is None:
                    ttft = time.time() - t0
                text.append(piece)
    finally:
        conn.close()
    total = time.time() - t0
    out = "".join(text)
    reasoning_tokens = (usage.get("completion_tokens_details") or {}).get("reasoning_tokens") or 0
    gen_tokens = (usage.get("completion_tokens") or 0) - reasoning_tokens
    gen_time = max(total - (ttft or 0), 1e-9)
    return {
        "ttft_s": round(ttft, 3) if ttft else None,
        "total_s": round(total, 2),
        "completion_tokens": usage.get("completion_tokens"),
        "reasoning_tokens": reasoning_tokens,
        "prompt_tokens": usage.get("prompt_tokens"),
        "content_tokens": gen_tokens,
        "gen_tokens_per_s": round(gen_tokens / gen_time, 2) if gen_tokens else None,
        "text": out,
    }


def bench_throughput():
    r = complete([{"role": "user", "content":
                   "Write a dense technical paragraph of about 250 words explaining how unified memory "
                   "differs from discrete VRAM for local LLM inference. No lists, prose only."}],
                 max_tokens=600)
    res = {k: v for k, v in r.items() if k != "text"}
    res["words"] = len(r["text"].split())
    return res


def bench_coding_capture():
    prompt = (
        "Implement a Python class LRUCache with __init__(self, capacity: int), "
        "get(self, key) -> int (returns -1 if absent) and put(self, key, value) -> None, "
        "in O(1) average. Output ONLY the Python code for the class, no imports, no tests, "
        "no markdown fences, no commentary."
    )
    r = complete([{"role": "user", "content": prompt}], max_tokens=800)
    code = r["text"].strip()
    if code.startswith("```"):
        parts = code.split("```")
        if len(parts) > 1:
            code = parts[1]
            if "\n" in code:
                code = code.split("\n", 1)[1]
    return {
        "gen_tokens_per_s": r["gen_tokens_per_s"],
        "total_s": r["total_s"],
        "ttft_s": r["ttft_s"],
        "code_chars": len(code),
        "executed": False,
        "code": code,
    }


if __name__ == "__main__":
    out = {"model": MODEL, "reasoning_effort": REASONING,
           "throughput": bench_throughput(), "coding_capture": bench_coding_capture()}
    print(json.dumps(out, indent=2))

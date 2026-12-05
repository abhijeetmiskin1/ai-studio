#!/usr/bin/env python3
"""AI-Studio: LM Studio local API acceptance tests.

Loopback-only by construction: a single fixed host/port pair, fixed path
constants, no URL construction from input. No secrets, no external network.
Tests: streaming throughput, structured JSON output, tool calling, embeddings.
"""
import http.client
import json
import math
import sys
import time

HOST = "127.0.0.1"
PORT = 1234
PATHS = ("/v1/chat/completions", "/v1/embeddings")

MODEL = sys.argv[1] if len(sys.argv) > 1 else "qwen3.8-9b-distill"
# Reasoning control: this runtime honours "reasoning_effort" ("none" disables
# thinking). "chat_template_kwargs":{"enable_thinking":false} is ignored.
REASONING = sys.argv[2] if len(sys.argv) > 2 else "none"
EMBED = "text-embedding-nomic-embed-text-v1.5"


def chat_payload(**extra):
    p = {"model": MODEL, "reasoning_effort": REASONING}
    p.update(extra)
    return p


def post(path, payload, timeout=300, stream=False):
    if path not in PATHS:
        raise ValueError("path not in allowlist")
    conn = http.client.HTTPConnection(HOST, PORT, timeout=timeout)
    body = json.dumps(payload)
    conn.request("POST", path, body=body, headers={"Content-Type": "application/json"})
    return conn, conn.getresponse()


def test_streaming():
    payload = chat_payload(
        messages=[{"role": "user", "content": "List exactly three prime numbers below 20, comma separated, nothing else."}],
        max_tokens=120, temperature=0, stream=True,
    )
    conn, resp = post("/v1/chat/completions", payload)
    t0 = time.time()
    first = None
    chunks = 0
    text = []
    try:
        for raw in resp:
            line = raw.decode().strip()
            if not line.startswith("data: "):
                continue
            data = line[6:]
            if data == "[DONE]":
                break
            chunks += 1
            try:
                delta = json.loads(data)["choices"][0]["delta"]
            except Exception:
                continue
            if first is None and (delta.get("content") or delta.get("reasoning_content")):
                first = time.time() - t0
            if delta.get("content"):
                text.append(delta["content"])
    finally:
        conn.close()
    total = max(time.time() - t0, 1e-9)
    out = "".join(text)
    return {
        "ok": bool(out),
        "ttft_s": round(first, 3) if first else None,
        "total_s": round(total, 2),
        "chunks": chunks,
        "content": out[:120],
        "approx_tokens_per_s": round(len(out.split()) / total, 1),
    }


def test_json_schema():
    schema = {
        "type": "object",
        "properties": {"city": {"type": "string"}, "temp_c": {"type": "number"}, "sunny": {"type": "boolean"}},
        "required": ["city", "temp_c", "sunny"],
        "additionalProperties": False,
    }
    payload = chat_payload(
        messages=[{"role": "user", "content": "Give a plausible weather report for Pune."}],
        max_tokens=300, temperature=0,
        response_format={"type": "json_schema", "json_schema": {"name": "weather", "strict": True, "schema": schema}},
    )
    conn, resp = post("/v1/chat/completions", payload)
    try:
        body = json.loads(resp.read())
    finally:
        conn.close()
    content = body["choices"][0]["message"]["content"]
    try:
        parsed = json.loads(content)
        valid = all(k in parsed for k in ("city", "temp_c", "sunny")) and isinstance(parsed["sunny"], bool)
    except Exception:
        parsed, valid = None, False
    return {"ok": valid, "parsed": parsed, "raw": content[:160]}


def test_tool_call():
    tools = [{
        "type": "function",
        "function": {
            "name": "get_cpu_temp",
            "description": "Return the current CPU temperature in Celsius.",
            "parameters": {"type": "object", "properties": {"unit": {"type": "string", "enum": ["C", "F"]}}, "required": ["unit"]},
        },
    }]
    payload = chat_payload(
        messages=[{"role": "user", "content": "What is the CPU temperature? Use the tool, unit C."}],
        tools=tools, tool_choice="auto", max_tokens=400, temperature=0,
    )
    conn, resp = post("/v1/chat/completions", payload)
    try:
        body = json.loads(resp.read())
    finally:
        conn.close()
    msg = body["choices"][0]["message"]
    calls = msg.get("tool_calls") or []
    name = calls[0]["function"]["name"] if calls else None
    args = calls[0]["function"]["arguments"] if calls else None
    return {"ok": name == "get_cpu_temp", "tool": name, "args": args, "finish": body["choices"][0].get("finish_reason")}


def test_embeddings():
    payload = {"model": EMBED, "input": ["local privacy first", "cloud api call"]}
    conn, resp = post("/v1/embeddings", payload)
    try:
        body = json.loads(resp.read())
    finally:
        conn.close()
    vecs = [d["embedding"] for d in body["data"]]
    dims = len(vecs[0]) if vecs else 0
    a, b = vecs[0], vecs[1]
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    cos = dot / (na * nb) if na and nb else None
    return {"ok": dims > 0, "count": len(vecs), "dims": dims, "cosine": round(cos, 4) if cos is not None else None}


def main():
    results = {}
    for name, fn in (("streaming", test_streaming), ("json_schema", test_json_schema),
                     ("tool_calling", test_tool_call), ("embeddings", test_embeddings)):
        try:
            results[name] = fn()
        except Exception as e:
            results[name] = {"ok": False, "error": f"{type(e).__name__}: {e}"}
    print(json.dumps({"model": MODEL, "results": results}, indent=2))


if __name__ == "__main__":
    main()

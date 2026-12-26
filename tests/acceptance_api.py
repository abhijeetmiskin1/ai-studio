#!/usr/bin/env python3
"""API-driven acceptance checks. Prints JSON to stdout; writes no files."""
import http.client, json, os, time
from pathlib import Path

_ROOT = Path(os.environ.get("AI_STUDIO_ROOT", str(Path(__file__).resolve().parent.parent)))
HOST, PORT = "127.0.0.1", int(os.environ.get("AI_STUDIO_API_PORT", "17802"))
RESULTS = []


def token():
    with open(_ROOT / "config" / "api_token", "r", encoding="utf-8") as f:
        return f.read().strip()


def call(method, path, body=None, auth=True, csrf=True):
    conn = http.client.HTTPConnection(HOST, PORT, timeout=90)
    h = {}
    if auth:
        h["Authorization"] = "Bearer " + token()
    payload = None
    if body is not None:
        payload = json.dumps(body)
        h["Content-Type"] = "application/json"
        if csrf:
            h["X-Studio-Request"] = "1"
    conn.request(method, path, body=payload, headers=h)
    r = conn.getresponse()
    raw = r.read()
    code = r.status
    conn.close()
    try:
        return code, json.loads(raw)
    except Exception:
        return code, {}


def rec(cid, name, status, evidence):
    RESULTS.append({"id": cid, "name": name, "status": status, "evidence": evidence})


def wait(job_id, timeout=600):
    end = time.time() + timeout
    while time.time() < end:
        st = call("GET", "/api/jobs/" + job_id)[1].get("job", {}).get("state")
        if st in ("COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"):
            return call("GET", "/api/jobs/" + job_id)[1]["job"]
        time.sleep(1.5)
    return {"state": "TIMEOUT"}


def submit(cap, model, payload):
    return call("POST", "/api/jobs", {"capability": cap, "model": model, "payload": payload})[1].get("id")


def main():
    c, d = call("GET", "/api/status")
    rec(1, "System status endpoint", "PASS" if c == 200 and d.get("ok") else "FAIL", {"http": c})
    rec(2, "Dashboard authentication", "PASS" if call("GET", "/api/status", auth=False)[0] == 401 else "FAIL", {})
    rec(3, "CSRF protection", "PASS" if call("POST", "/api/mode", {"mode": "balanced"}, csrf=False)[0] == 403 else "FAIL", {})

    n = len(call("GET", "/api/models")[1].get("models", []))
    rec(5, "Model inventory", "PASS" if n >= 8 else "FAIL", {"count": n})

    jid = submit("chat", "qwen3.8-9b-distill",
                 {"messages": [{"role": "user", "content": "Reply with exactly: ACCEPT_OK"}],
                  "max_tokens": 48, "reasoning_effort": "none"})
    job = wait(jid)
    content = ""
    if job.get("state") == "COMPLETED":
        try:
            content = call("GET", "/api/job-output/" + jid)[1]["choices"][0]["message"]["content"]
        except Exception:
            content = ""
    rec(6, "Local chat request", "PASS" if "ACCEPT_OK" in content else "FAIL",
        {"state": job.get("state"), "content": content[:60]})

    schema = {"type": "object", "properties": {"city": {"type": "string"}}, "required": ["city"]}
    parsed, ok = None, False
    for _attempt in range(3):
        conn = http.client.HTTPConnection("127.0.0.1", 1234, timeout=240)
        body = json.dumps({"model": "qwen3.8-9b-distill", "reasoning_effort": "none",
                           "messages": [{"role": "user", "content": "Weather for Pune as JSON."}],
                           "response_format": {"type": "json_schema",
                                               "json_schema": {"name": "w", "strict": True, "schema": schema}}})
        conn.request("POST", "/v1/chat/completions", body=body, headers={"Content-Type": "application/json"})
        raw = conn.getresponse().read()
        conn.close()
        try:
            parsed = json.loads(json.loads(raw)["choices"][0]["message"]["content"])
            ok = "city" in parsed
        except Exception:
            ok, parsed = False, None
        if ok:
            break
        time.sleep(3)
    rec(7, "Structured JSON", "PASS" if ok else "FAIL", {"sample": str(parsed)[:60]})

    rq = submit("rag_query", "", {"query": "How much memory does the 27B model need?",
                                  "collection": "studio", "k": 3})
    rjob = wait(rq)
    cited = False
    if rjob.get("state") == "COMPLETED":
        try:
            cited = "path" in call("GET", "/api/job-output/" + rq)[1]["results"][0]
        except Exception:
            cited = False
    rec(16, "RAG retrieval with citations", "PASS" if cited else "FAIL",
        {"job": rq, "state": rjob.get("state")})

    jid = submit("model_load", "qwen3.8-27b-mlx", {"context": 4096, "parallel": 1, "ttl": 60})
    time.sleep(6)
    j27 = call("GET", "/api/jobs/" + jid)[1].get("job", {})
    rec(18, "Memory-based admission",
        "PASS" if j27.get("state") == "WAITING_FOR_MEMORY" else "FAIL",
        {"state": j27.get("state"), "error": j27.get("error")})
    call("POST", "/api/jobs/%s/cancel" % jid, {})

    a = submit("image", "z-image-turbo", {"prompt": "acc A", "width": 512, "height": 512, "steps": 8, "seed": 1})
    b = submit("image", "z-image-turbo", {"prompt": "acc B", "width": 512, "height": 512, "steps": 8, "seed": 2})
    sa = sb = None
    for _ in range(40):
        sa = call("GET", "/api/jobs/" + a)[1]["job"]["state"]
        sb = call("GET", "/api/jobs/" + b)[1]["job"]["state"]
        if sa == "RUNNING":
            break
        time.sleep(1)
    rec(19, "Conflicting jobs queue",
        "PASS" if sa == "RUNNING" and sb in ("QUEUED", "WAITING_FOR_MEMORY", "WAITING_FOR_LEASE") else "FAIL",
        {"a": sa, "b": sb})
    ja, jb = wait(a), wait(b)
    rec(19.1, "Queued job completes", "PASS" if jb.get("state") == "COMPLETED" else "FAIL",
        {"a": ja.get("state"), "b": jb.get("state")})

    cid = submit("image", "z-image-turbo", {"prompt": "acc cancel", "width": 1024,
                                            "height": 1024, "steps": 24, "seed": 4})
    for _ in range(30):
        if call("GET", "/api/jobs/" + cid)[1]["job"]["state"] == "RUNNING":
            break
        time.sleep(0.5)
    call("POST", "/api/jobs/%s/cancel" % cid, {})
    jc = wait(cid, 120)
    rec(20, "Cancellation", "PASS" if jc.get("state") == "CANCELLED" else "FAIL",
        {"state": jc.get("state"), "error": jc.get("error")})

    ju = wait(submit("model_unload", "", {}), 120)
    rec(21, "Model unloading", "PASS" if ju.get("state") == "COMPLETED" else "FAIL",
        {"state": ju.get("state")})
    rec(23, "Health endpoint", "PASS" if call("GET", "/healthz", auth=False)[0] == 200 else "FAIL", {})

    summary = {}
    for x in RESULTS:
        summary[x["status"]] = summary.get(x["status"], 0) + 1
    print(json.dumps({"summary": summary, "results": RESULTS}, indent=2))


if __name__ == "__main__":
    main()

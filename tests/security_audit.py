#!/usr/bin/env python3
"""Security probes against the live studio API. Prints JSON; writes nothing.

Covers auth bypass, CSRF, Host/Origin, traversal (plain/encoded/symlink),
malicious model ids, invalid parameters, oversized bodies, concurrent submits.
"""
import http.client
import json
import os
import time

HOST = "127.0.0.1"
PORT = int(os.environ.get("AI_STUDIO_PORT", "17802"))
STUDIO_ROOT = os.environ.get(
    "AI_STUDIO_ROOT",
    os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "candidate"),
)
R = []


def tok():
    with open(os.path.join(STUDIO_ROOT, "config", "api_token"), "r", encoding="utf-8") as f:
        return f.read().strip()


def req(method, path, body=None, auth=True, csrf=True, host=None, origin=None):
    conn = http.client.HTTPConnection(HOST, PORT, timeout=30)
    headers = {}
    if auth:
        headers["Authorization"] = "Bearer " + tok()
    if host:
        headers["Host"] = host
    if origin:
        headers["Origin"] = origin
    data = None
    if body is not None:
        data = body if isinstance(body, str) else json.dumps(body)
        headers["Content-Type"] = "application/json"
        if csrf:
            headers["X-Studio-Request"] = "1"
    conn.request(method, path, body=data, headers=headers)
    r = conn.getresponse()
    raw = r.read()
    code = r.status
    conn.close()
    try:
        return code, json.loads(raw)
    except Exception:
        return code, {}


def rec(name, ok, detail):
    R.append({"check": name, "pass": bool(ok), "detail": detail})


def main():
    rec("status_without_token", req("GET", "/api/status", auth=False)[0] == 401,
        "expect 401")
    rec("bad_token", req("GET", "/api/status", auth=True)[0] in (200,), "control: good token works")
    conn = http.client.HTTPConnection(HOST, PORT, timeout=10)
    conn.request("GET", "/api/status", headers={"Authorization": "Bearer wrong"})
    code = conn.getresponse().status
    conn.close()
    rec("wrong_token_rejected", code == 401, "expect 401")

    rec("csrf_missing", req("POST", "/api/mode", {"mode": "balanced"}, csrf=False)[0] == 403,
        "expect 403")
    rec("bad_host", req("GET", "/healthz", auth=False, host="evil.example:17801")[0] == 421,
        "expect 421")
    rec("bad_origin", req("POST", "/api/mode", {"mode": "balanced"},
                          origin="http://evil.example")[0] == 403, "expect 403")
    rec("good_host", req("GET", "/healthz", auth=False, host="127.0.0.1:17801")[0] == 200,
        "control: 200")

    rec("traversal_plain", req("GET", "/api/outputs/../../etc/passwd")[0] == 400,
        "expect 400")
    rec("traversal_encoded", req("GET", "/api/outputs/%2e%2e%2f%2e%2e%2fetc%2fpasswd")[0] == 400,
        "expect 400")
    rec("symlink_escape", req("GET", "/api/outputs/escape-link.png")[0] == 404,
        "O_NOFOLLOW must refuse a symlink to /etc/passwd")

    bad_model = "x'%20OR%201=1--"
    rec("sql_injection_model", req("POST", "/api/jobs",
        {"capability": "model_load", "model": bad_model, "payload": {}})[0] == 400,
        "expect 400")
    rec("dotdot_model", req("POST", "/api/jobs",
        {"capability": "model_load", "model": "../../etc/passwd", "payload": {}})[0] == 400,
        "expect 400")
    rec("bad_capability", req("POST", "/api/jobs",
        {"capability": "shell", "payload": {}})[0] == 400, "expect 400")
    rec("job_output_missing", req("GET", "/api/job-output/deadbeef00")[0] == 404, "expect 404")
    rec("unknown_path", req("GET", "/api/nope")[0] == 404, "expect 404")

    big = {"capability": "mode_set", "payload": {"mode": "balanced", "pad": "x" * 300000}}
    rec("oversized_body", req("POST", "/api/jobs", big)[0] in (400, 413), "expect 400/413")

    # invalid parameters must fail validation in the worker, not be coerced
    code, d = req("POST", "/api/jobs", {"capability": "image", "model": "z-image-turbo",
                                        "payload": {"prompt": "x", "width": 99999,
                                                    "height": 99999}})
    jid = d.get("id")
    state = None
    for _ in range(20):
        _, j = req("GET", "/api/jobs/" + str(jid))
        state = j.get("job", {}).get("state")
        if state in ("FAILED", "COMPLETED"):
            break
        time.sleep(1)
    rec("invalid_parameters", state == "FAILED", "state=%s" % state)

    ids = []
    for i in range(8):
        _, d = req("POST", "/api/jobs", {"capability": "mode_set",
                                         "payload": {"mode": "balanced"}})
        ids.append(d.get("id"))
    ok_ids = all(ids)
    for _ in range(60):
        states = []
        for j in ids:
            _, jj = req("GET", "/api/jobs/" + str(j))
            states.append(jj.get("job", {}).get("state"))
        if all(s == "COMPLETED" for s in states):
            break
        time.sleep(1)
    rec("concurrent_submissions", ok_ids and all(s == "COMPLETED" for s in states),
        "8 jobs, states=%s" % set(states))

    passed = sum(1 for r in R if r["pass"])
    print(json.dumps({"total": len(R), "passed": passed, "results": R}, indent=2))


if __name__ == "__main__":
    main()

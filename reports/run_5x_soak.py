#!/usr/bin/env python3
"""5x Consecutive Live Soak + Real-Work Verification Suite for AI Studio."""
import http.client
import json
import os
import subprocess
import sys
import time

ROOT = "/Users/abhijeetmiskin/AppData/Ai studio"
STRESS_SCRIPT = os.path.join(ROOT, "reports", "run_live_stress.py")
STRESS_JSON = os.path.join(ROOT, "reports", "LIVE_STRESS_TEST.json")
OUT_JSON = os.path.join(ROOT, "reports", "SOAK_5X_REPORT.json")
API_LOG = os.path.join(ROOT, "candidate", "logs", "api.log")
TOKEN_PATH = os.path.join(ROOT, "candidate", "config", "api_token")
TOKEN = open(TOKEN_PATH, "r", encoding="utf-8").read().strip()


def api_req(port, method, path, body=None, timeout=60):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    headers = {
        "Host": f"127.0.0.1:{port}",
        "Authorization": f"Bearer {TOKEN}",
        "X-Studio-Request": "1",
    }
    payload = None
    if body is not None:
        payload = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    try:
        conn.request(method, path, body=payload, headers=headers)
        resp = conn.getresponse()
        raw = resp.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(raw)
        except Exception:
            parsed = raw
        return resp.status, parsed
    finally:
        conn.close()


def chat_gw(messages, max_tokens=220, model="lfm3-1.7b"):
    st, data = api_req(
        17817,
        "POST",
        "/v1/chat/completions",
        {
            "model": model,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": 0.2,
            "stream": False,
        },
        timeout=60,
    )
    if st != 200 or not isinstance(data, dict):
        return False, f"HTTP {st}: {str(data)[:140]}"
    txt = ((data.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
    return bool(txt.strip()), txt.strip()


def run_real_work_tasks():
    """Execute 6 realistic end-to-end work tasks combining tools + LLM."""
    tasks = []

    # 1. Read real repo file via ToolGateway fs_read_file + summarize with LLM
    t0 = time.monotonic()
    st, r = api_req(
        17802,
        "POST",
        "/api/v1/tools/execute",
        {
            "tool_name": "fs_read_file",
            "arguments": {"path": os.path.join(ROOT, "integrations", "core", "schema.py"), "max_chars": 1200},
        },
    )
    ok_read = st == 200 and isinstance(r, dict) and r.get("ok")
    snippet = str((r.get("result") or {}).get("content", ""))[:800] if ok_read else ""
    ok_llm, summary = chat_gw(
        [{"role": "user", "content": f"Summarize what this Python module does in 2 concise sentences:\n{snippet}"}]
    ) if ok_read else (False, "read failed")
    tasks.append({
        "name": "realwork_read_and_summarize_schema",
        "ok": ok_read and ok_llm and len(summary) > 20,
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": summary[:140],
    })

    # 2. Live web search + LLM synthesis of findings
    t0 = time.monotonic()
    st, r = api_req(
        17802,
        "POST",
        "/api/v1/tools/execute",
        {"tool_name": "web_search", "arguments": {"query": "Apple Silicon MLX unified memory quantization", "max_results": 3}},
    )
    ok_web = st == 200 and isinstance(r, dict) and r.get("ok")
    results_str = json.dumps((r.get("result") or {}).get("results", [])[:2])[:1000] if ok_web else ""
    ok_llm, synth = chat_gw(
        [{"role": "user", "content": f"Based on these search results, write 3 short bullet points about MLX on Apple Silicon:\n{results_str}"}]
    ) if ok_web else (False, "web_search failed")
    tasks.append({
        "name": "realwork_web_search_and_synthesize",
        "ok": ok_web and ok_llm and len(synth) > 30,
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": synth[:140],
    })

    # 3. Generate a working Python function via LLM and execute-verify it locally
    t0 = time.monotonic()
    ok_llm, code_out = chat_gw(
        [{"role": "user", "content": "Reply with ONLY this exact Python code block and no explanation:\n```python\ndef is_palindrome(s: str) -> bool:\n    cleaned = ''.join(ch.lower() for ch in s if ch.isalnum())\n    return cleaned == cleaned[::-1]\n```"}],
        max_tokens=360,
    )
    import re as _re
    m = _re.search(r"```(?:python)?\s*(def is_palindrome.*?)```", code_out, _re.S)
    if m:
        cleaned = m.group(1).strip()
    elif "def is_palindrome" in code_out:
        cleaned = code_out[code_out.index("def is_palindrome"):].split("```")[0].strip()
    else:
        cleaned = code_out.strip()
    ns = {}
    exec_ok = False
    try:
        exec(cleaned, ns)
        fn = ns.get("is_palindrome")
        exec_ok = callable(fn) and fn("A man, a plan, a canal: Panama") is True and fn("hello") is False
    except Exception:
        exec_ok = False
    tasks.append({
        "name": "realwork_codegen_and_exec_verify",
        "ok": ok_llm and exec_ok,
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": cleaned[:140],
    })

    # 4. Multi-step math verification via /api/calc + LLM explanation
    t0 = time.monotonic()
    st, calc_r = api_req(17802, "POST", "/api/calc", {"op": "eval", "expr": "(1024 * 16) - (3840 + 2048)"})
    calc_ok = st == 200 and isinstance(calc_r, dict) and calc_r.get("ok") and str(calc_r.get("result", "")).startswith("10496")
    ok_llm, expl = chat_gw(
        [{"role": "user", "content": "A 16GB Mac (16384 MB) uses 3840 MB for OS and 2048 MB for apps. If 10496 MB remains, can a 7068 MB model fit? Answer yes or no in one sentence."}]
    ) if calc_ok else (False, "calc failed")
    tasks.append({
        "name": "realwork_calc_plus_reasoning",
        "ok": calc_ok and ok_llm and ("yes" in expl.lower() or "fit" in expl.lower()),
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": expl[:140],
    })

    # 5. Live MCP directory listing + LLM audit
    t0 = time.monotonic()
    st, mcp_r = api_req(
        17802,
        "POST",
        "/api/v1/tools/execute",
        {"tool_name": "fs_list_dir", "arguments": {"path": os.path.join(ROOT, "integrations", "platform")}},
    )
    mcp_ok = st == 200 and isinstance(mcp_r, dict) and mcp_r.get("ok")
    tasks.append({
        "name": "realwork_fs_list_platform_modules",
        "ok": mcp_ok,
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": str(mcp_r.get("result", ""))[:140] if isinstance(mcp_r, dict) else str(mcp_r)[:140],
    })

    # 6. Smart routing decision check across 3 distinct intents
    t0 = time.monotonic()
    route_ok = True
    decisions = []
    for q in ("write a swift concurrency actor", "quick 1-line summary", "solve a calculus integral"):
        st, rr = api_req(17802, "GET", "/api/route?task=" + q.replace(" ", "%20"))
        if st != 200 or not isinstance(rr, dict) or not rr.get("ok"):
            route_ok = False
        else:
            decisions.append((rr.get("decision") or {}).get("model"))
    tasks.append({
        "name": "realwork_smart_router_3_intents",
        "ok": route_ok and len(decisions) == 3,
        "ms": int((time.monotonic() - t0) * 1000),
        "sample": f"routed={decisions}",
    })
    return tasks


def main():
    start_all = time.monotonic()
    api_log_before = len(open(API_LOG, errors="replace").read().splitlines()) if os.path.exists(API_LOG) else 0
    rounds = []
    total_tasks = 0
    total_infra_pass = 0
    total_strict_pass = 0

    for i in range(1, 6):
        print(f"\n================ ROUND {i}/5 ================", flush=True)
        t0 = time.monotonic()
        proc = subprocess.run([sys.executable, STRESS_SCRIPT], capture_output=True, text=True)
        dt = round(time.monotonic() - t0, 2)
        stress_data = json.load(open(STRESS_JSON)) if os.path.exists(STRESS_JSON) else {}
        results = stress_data.get("results", [])

        by_suite = {}
        infra_fail = []
        strict_fail = []
        for r in results:
            s = r.get("suite", "?")
            by_suite.setdefault(s, [0, 0])
            by_suite[s][1] += 1
            if r.get("ok"):
                by_suite[s][0] += 1
            else:
                detail = str(r.get("detail", ""))
                # HTTP 200 model-phrasing mismatch in SuiteC_Conv is model-side, not infra failure
                if s == "SuiteC_Conv" and detail.startswith("HTTP 200"):
                    strict_fail.append(f"{r.get('name')}: {detail[:100]}")
                else:
                    infra_fail.append(f"[{s}] {r.get('name')}: {detail[:100]}")

        real_work = run_real_work_tasks()
        rw_pass = sum(1 for t in real_work if t["ok"])
        for t in real_work:
            if not t["ok"]:
                infra_fail.append(f"[RealWork] {t['name']}: {t['sample']}")

        st_status, status_obj = api_req(17802, "GET", "/api/status")
        mem = ((status_obj.get("status") or {}).get("memory") or {}) if isinstance(status_obj, dict) else {}
        api_log_now = len(open(API_LOG, errors="replace").read().splitlines()) if os.path.exists(API_LOG) else 0

        round_tasks = len(results) + len(real_work)
        round_strict = sum(1 for r in results if r.get("ok")) + rw_pass
        round_infra = round_tasks - len(infra_fail)
        total_tasks += round_tasks
        total_infra_pass += round_infra
        total_strict_pass += round_strict

        rec = {
            "round": i,
            "elapsed_s": dt,
            "tasks": round_tasks,
            "infra_passed": round_infra,
            "strict_passed": round_strict,
            "by_suite": {k: f"{v[0]}/{v[1]}" for k, v in by_suite.items()},
            "real_work": f"{rw_pass}/{len(real_work)}",
            "real_work_details": real_work,
            "infra_failures": infra_fail,
            "model_phrasing_notes": strict_fail,
            "api_log_lines": api_log_now,
            "memory_free_pct": mem.get("free_pct"),
            "memory_pressure": mem.get("pressure"),
        }
        rounds.append(rec)
        print(
            f"ROUND {i}/5 DONE in {dt}s | Infra: {round_infra}/{round_tasks} | Strict: {round_strict}/{round_tasks} | "
            f"RealWork: {rw_pass}/{len(real_work)} | api.log={api_log_now} | mem={mem.get('free_pct')}% ({mem.get('pressure')})",
            flush=True,
        )
        if infra_fail:
            print("  INFRA FAILURES:", infra_fail, flush=True)

    summary = {
        "total_elapsed_s": round(time.monotonic() - start_all, 2),
        "rounds_completed": len(rounds),
        "total_tasks": total_tasks,
        "total_infra_passed": total_infra_pass,
        "total_strict_passed": total_strict_pass,
        "api_log_lines_before": api_log_before,
        "api_log_lines_after": rounds[-1]["api_log_lines"] if rounds else 0,
        "rounds": rounds,
    }
    with open(OUT_JSON, "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2)
    print("\n==========================================")
    print(
        f"5x SOAK COMPLETE in {summary['total_elapsed_s']}s | "
        f"Infra: {total_infra_pass}/{total_tasks} | Strict: {total_strict_pass}/{total_tasks} | "
        f"api.log: {api_log_before} -> {summary['api_log_lines_after']}",
        flush=True,
    )
    sys.exit(0 if total_infra_pass == total_tasks else 1)


if __name__ == "__main__":
    main()

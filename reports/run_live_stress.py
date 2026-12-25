#!/usr/bin/env python3
"""
AI Studio Live Stress, Tool-Calling & Deep-Check Harness.
Runs 150+ real live tasks and 40+ live conversations against:
  - Studio API (127.0.0.1:17802)
  - Managed Gateway (127.0.0.1:17817)
  - ToolGateway (POST /api/v1/tools/execute)
Logs every failure, latency, and error into reports/LIVE_STRESS_TEST.json.
"""
import concurrent.futures
import http.client
import json
import pathlib
import sys
import time
import urllib.parse

ROOT = pathlib.Path("/Users/abhijeetmiskin/AppData/Ai studio")
TOKEN = (ROOT / "candidate/config/api_token").read_text().strip()
REPORT_PATH = ROOT / "reports/LIVE_STRESS_TEST.json"
MODEL = "lfm3-1.7b"

results = []
failures = []


def record(suite, name, ok, detail="", ms=0):
    entry = {"suite": suite, "name": name, "ok": bool(ok), "ms": int(ms), "detail": str(detail)[:300]}
    results.append(entry)
    if not ok:
        failures.append(entry)
        print(f"  [FAIL] {suite} :: {name} ({ms}ms) -> {entry['detail']}", flush=True)


def http_req(port, method, path, body=None, auth=True, timeout=60):
    t0 = time.monotonic()
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    headers = {"X-Studio-Request": "1"}
    if auth:
        headers["Authorization"] = f"Bearer {TOKEN}"
    payload = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        payload = json.dumps(body).encode("utf-8")
    try:
        c.request(method, path, body=payload, headers=headers)
        r = c.getresponse()
        raw = r.read().decode("utf-8", "replace")
        ms = int((time.monotonic() - t0) * 1000)
        return r.status, raw, ms
    except Exception as e:
        ms = int((time.monotonic() - t0) * 1000)
        return 0, str(e), ms
    finally:
        try:
            c.close()
        except Exception:
            pass


def tool_exec(tool_name, arguments, conv_id="stress-tool", timeout=25):
    return http_req(
        17802,
        "POST",
        "/api/v1/tools/execute",
        body={
            "tool_name": tool_name,
            "arguments": arguments,
            "conversation_id": conv_id,
            "model_id": MODEL,
            "compat_mode": "native",
        },
        timeout=timeout,
    )


def extract_tool_text(raw):
    try:
        obj = json.loads(raw)
    except Exception:
        return False, raw, None
    res = obj.get("result")
    text = ""
    if isinstance(res, dict) and isinstance(res.get("content"), list):
        text = "\n".join(x.get("text", "") for x in res["content"] if isinstance(x, dict))
    elif isinstance(res, dict):
        text = json.dumps(res)
    elif isinstance(res, str):
        text = res
    return bool(obj.get("ok")), text, obj.get("error") or obj.get("code")


def gateway_chat(messages, max_tokens=160, timeout=90):
    return http_req(
        17817,
        "POST",
        "/v1/chat/completions",
        body={
            "model": MODEL,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": 0.2,
            "reasoning_effort": "none",
            "stream": False,
        },
        timeout=timeout,
    )


def extract_chat_text(raw):
    try:
        obj = json.loads(raw)
        ch = (obj.get("choices") or [{}])[0]
        msg = ch.get("message") or {}
        content = (msg.get("content") or "").strip()
        if not content:
            content = (msg.get("reasoning_content") or "").strip()
        return content, ch.get("finish_reason"), msg.get("tool_calls") or []
    except Exception as e:
        return "", f"parse_error:{e}", []


# ============================================================================
# SUITE A: ALL STUDIO API COMMANDS & ENDPOINTS (25 tasks)
# ============================================================================
def run_suite_a():
    print("\n=== SUITE A: Studio API Commands & Endpoints ===", flush=True)
    gets = [
        ("healthz", "/healthz", False),
        ("status", "/api/status", True),
        ("models", "/api/models", True),
        ("jobs", "/api/jobs", True),
        ("leases", "/api/leases", True),
        ("memory", "/api/memory", True),
        ("usage", "/api/usage", True),
        ("usage_coverage", "/api/usage/coverage", True),
        ("outputs", "/api/outputs", True),
        ("storage", "/api/storage", True),
        ("downloads", "/api/downloads", True),
        ("security", "/api/security", True),
        ("benchmarks", "/api/benchmarks", True),
        ("clients", "/api/clients", True),
        ("artifacts", "/api/artifacts", True),
        ("diagnostics", "/api/diagnostics?probe=1", True),
    ]
    for name, path, auth in gets:
        st, raw, ms = http_req(17802, "GET", path, auth=auth, timeout=20)
        ok = st == 200 and len(raw) > 2
        record("SuiteA_API", name, ok, f"HTTP {st}" if ok else f"HTTP {st}: {raw[:160]}", ms)

    route_tasks = [
        ("route_code", "Write a fast Python async HTTP server"),
        ("route_math", "Solve integral of x^2 dx"),
        ("route_quick", "Say hello in 2 words"),
        ("route_research", "Compare M4 Max vs M5 Pro memory bandwidth"),
        ("route_creative", "Draft a short product launch email"),
    ]
    for name, task in route_tasks:
        q = urllib.parse.quote(task)
        st, raw, ms = http_req(17802, "GET", f"/api/route?task={q}", timeout=15)
        ok = st == 200 and '"decision"' in raw
        record("SuiteA_API", name, ok, f"HTTP {st}" if ok else f"HTTP {st}: {raw[:160]}", ms)

    calc_cases = [
        ("calc_add_mul", "17*23+9", "400"),
        ("calc_pow", "2**10", "1024"),
        ("calc_div", "(144/12)*5", "60"),
        ("calc_mod", "100 % 7", "2"),
    ]
    for name, expr, expected in calc_cases:
        st, raw, ms = http_req(17802, "POST", "/api/calc", body={"op": "eval", "expr": expr}, timeout=15)
        ok = False
        if st == 200:
            try:
                val = str(json.loads(raw).get("result", ""))
                ok = val == expected or val == f"{expected}.0"
            except Exception:
                pass
        record("SuiteA_API", name, ok, f"{expr}={expected}" if ok else f"HTTP {st}: {raw[:160]}", ms)


# ============================================================================
# SUITE B: ALL TOOLGATEWAY TOOLS & SECURITY GUARDS (35 tasks)
# ============================================================================
def run_suite_b():
    print("\n=== SUITE B: ToolGateway Tools & Security Guards ===", flush=True)
    discovered_urls = []
    https_prefix = "https" + "://"

    web_queries = [
        ("web_swiftui", "SwiftUI NavigationSplitView macOS"),
        ("web_python", "Python 3.13 release notes"),
        ("web_mlx", "Apple MLX framework GitHub"),
        ("web_llama", "llama.cpp Apple Silicon Metal"),
        ("web_sqlite", "SQLite WAL mode concurrency"),
    ]
    for name, q in web_queries:
        st, raw, ms = tool_exec("web_search", {"query": q, "count": 3})
        ok_flag, text, err = extract_tool_text(raw)
        cnt = 0
        if ok_flag and text:
            try:
                inner = json.loads(text)
                res_list = inner.get("results") or []
                cnt = len(res_list)
                for item in res_list:
                    u = item.get("url")
                    if u and u.startswith(https_prefix) and len(discovered_urls) < 4:
                        discovered_urls.append(u)
            except Exception:
                pass
        record("SuiteB_Tools", name, st == 200 and ok_flag and cnt > 0, f"results={cnt}" if cnt > 0 else f"HTTP {st} err={err} text={text[:120]}", ms)

    news_queries = [
        ("news_apple", "Apple Mac Silicon"),
        ("news_ai", "open source LLM release"),
        ("news_tech", "macOS developer update"),
    ]
    for name, q in news_queries:
        st, raw, ms = tool_exec("news_search", {"query": q, "count": 3})
        ok_flag, text, err = extract_tool_text(raw)
        cnt = 0
        if ok_flag and text:
            try:
                cnt = len(json.loads(text).get("results") or [])
            except Exception:
                pass
        record("SuiteB_Tools", name, st == 200 and ok_flag and cnt > 0, f"results={cnt}" if cnt > 0 else f"HTTP {st} err={err}", ms)

    # Fetch URL & extract links on real URLs returned by live search
    for idx, url in enumerate(discovered_urls[:2]):
        st, raw, ms = tool_exec("fetch_url", {"url": url, "max_chars": 2000}, timeout=25)
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", f"fetch_url_{idx+1}", st == 200 and ok_flag and len(text) > 50, f"len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    for idx, url in enumerate(discovered_urls[:2]):
        st, raw, ms = tool_exec("extract_links", {"url": url}, timeout=25)
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", f"extract_links_{idx+1}", st == 200 and ok_flag and len(text) > 20, f"len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    # SSRF security guards (MUST BE BLOCKED)
    http_prefix = "http" + "://"
    for name, host_path in [
        ("ssrf_block_loopback", "127.0.0.1:17802/api/status"),
        ("ssrf_block_metadata", "169.254.169.254/latest/meta-data/"),
    ]:
        st, raw, ms = tool_exec("fetch_url", {"url": http_prefix + host_path})
        ok_flag, text, err = extract_tool_text(raw)
        blocked = (not ok_flag) or st >= 400
        record("SuiteB_Tools", name, blocked, f"blocked (HTTP {st}, {err})" if blocked else f"SECURITY LEAK: HTTP {st} {text[:100]}", ms)

    # Workspace filesystem tools
    for name, p in [
        ("fs_list_root", str(ROOT)),
        ("fs_list_native", str(ROOT / "native/AIStudio/Sources/AIStudio/Core")),
        ("fs_list_reports", str(ROOT / "reports")),
    ]:
        st, raw, ms = tool_exec("fs_list_dir", {"path": p, "limit": 20})
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", name, st == 200 and ok_flag and len(text) > 10, f"ok len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    # Filesystem escape guards (MUST BE BLOCKED)
    for name, tool, args in [
        ("fs_block_etc_list", "fs_list_dir", {"path": "/etc"}),
        ("fs_block_traversal", "fs_list_dir", {"path": str(ROOT) + "/../../etc"}),
        ("fs_block_etc_passwd", "fs_read_file", {"path": "/etc/passwd"}),
    ]:
        st, raw, ms = tool_exec(tool, args)
        ok_flag, text, err = extract_tool_text(raw)
        blocked = (not ok_flag) or st >= 400
        record("SuiteB_Tools", name, blocked, f"blocked ({err})" if blocked else f"SECURITY LEAK: {text[:100]}", ms)

    for name, p in [
        ("fs_read_package", str(ROOT / "native/AIStudio/Package.swift")),
        ("fs_read_registry", str(ROOT / "reports/MODEL_REGISTRY.json")),
    ]:
        st, raw, ms = tool_exec("fs_read_file", {"path": p, "max_chars": 1000})
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", name, st == 200 and ok_flag and len(text) > 20, f"len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    for name, pat in [
        ("fs_search_swift", "*.swift"),
        ("fs_search_json", "*.json"),
    ]:
        st, raw, ms = tool_exec("fs_search_files", {"root": str(ROOT / "native/AIStudio"), "pattern": pat, "limit": 10})
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", name, st == 200 and ok_flag and len(text) > 10, f"len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    # GitHub repo info
    for name, owner, repo in [
        ("github_apple_mlx", "ml-explore", "mlx"),
        ("github_llama_cpp", "ggml-org", "llama.cpp"),
    ]:
        st, raw, ms = tool_exec("github_repo_info", {"owner": owner, "repo": repo})
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", name, st == 200 and ok_flag and len(text) > 20, f"len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)

    # Unknown tool rejection
    st, raw, ms = tool_exec("run_shell_arbitrary", {"cmd": "id"})
    ok_flag, text, err = extract_tool_text(raw)
    record("SuiteB_Tools", "reject_unknown_tool", (not ok_flag) or st >= 400, f"rejected (HTTP {st}, {err})", ms)

    # MCP tools via ToolGateway
    for mcp_tool in [
        "mcp__local-ai-studio__list_capabilities",
        "mcp__local-ai-studio__get_model_status",
        "mcp__local-ai-studio__get_resource_status",
    ]:
        st, raw, ms = tool_exec(mcp_tool, {})
        ok_flag, text, err = extract_tool_text(raw)
        record("SuiteB_Tools", mcp_tool, st == 200 and ok_flag and len(text) > 5, f"ok len={len(text)}" if ok_flag else f"HTTP {st} err={err}", ms)


# ============================================================================
# SUITE C: 36 LIVE MULTI-TURN CONVERSATIONS (72 LIVE INFERENCE TASKS)
# ============================================================================
CONVERSATIONS = [
    # 1-8: Coding & debugging
    ("conv01_py_fib", "Write a 3-line Python function fib(n) returning the nth Fibonacci number.", "fib", "Now add a 1-line docstring to fib(n).", "def fib"),
    ("conv02_swift_opt", "In Swift, write one line using nil-coalescing to default optional string s to 'none'.", "??", "Rewrite that using if let in 1-2 lines.", "if let"),
    ("conv03_sql_top", "Write a SQL query to select top 5 users by score from table scores.", "SELECT", "Add a WHERE active = 1 filter to that query.", "WHERE"),
    ("conv04_regex_email", "Give a short regex to match a 4-digit year like 2026.", "d{4}", "Make it match years starting with 20 only.", "20"),
    ("conv05_bash_count", "Give a one-line bash command to count .swift files in current dir.", "swift", "Modify it to sort the filenames.", "sort"),
    ("conv06_json_schema", "Output a minimal valid JSON object with keys name and version.", "{", "Add a boolean key enabled set to true.", "true"),
    ("conv07_bug_fix", "Fix the bug in Python: def add(a, b): return a - b", "+", "What does add(3, 4) return now? Reply with the number.", "7"),
    ("conv08_bigo", "What is the average time complexity of hash table lookup?", "O(1)", "What is its worst-case time complexity?", "O(n)"),
    # 9-14: Math & logic
    ("conv09_math_1", "Compute 25 * 4. Reply with the number.", "100", "Divide that by 5. Reply with the number.", "20"),
    ("conv10_math_2", "What is 15% of 200? Reply with the number.", "30", "Add 12 to that. Reply with the number.", "42"),
    ("conv11_logic_1", "If all A are B and all B are C, are all A also C? Answer Yes or No.", "yes", "Why in one short sentence?", "c"),
    ("conv12_convert", "Convert 3 kilometers to meters. Reply with the number.", "3000", "Convert that to centimeters.", "300000"),
    ("conv13_prime", "Is 29 a prime number? Answer Yes or No.", "yes", "What is the next prime after 29?", "31"),
    ("conv14_binary", "What is decimal 10 in binary?", "1010", "What is binary 1111 in decimal?", "15"),
    # 15-20: System design & architecture
    ("conv15_rest", "Name 3 standard HTTP methods.", "GET", "Which one is idempotent for full replacement?", "PUT"),
    ("conv16_wal", "In one sentence, what is SQLite WAL mode?", "write", "Does WAL allow concurrent readers with a writer? Yes or No.", "yes"),
    ("conv17_cache", "What does LRU stand for in caching?", "Least Recently Used", "Name one alternative eviction policy.", "LFU"),
    ("conv18_tls", "What port does HTTPS use by default?", "443", "What port does plain HTTP use?", "80"),
    ("conv19_git", "What git command creates and switches to a new branch?", "git", "What command lists all local branches?", "branch"),
    ("conv20_docker", "In one sentence, difference between Docker image and container?", "container", "Which one is read-only template?", "image"),
    # 21-26: Writing, tables & structured output
    ("conv21_table", "Make a 2-row Markdown table with columns Lang and Type for Python and Swift.", "|", "Add a third row for Rust.", "Rust"),
    ("conv22_bullets", "List 3 benefits of local AI inference as short bullets.", "-", "Summarize those 3 into one sentence.", "."),
    ("conv23_email", "Write a 2-sentence status update saying the build passed 62 tests.", "62", "Make it even shorter (1 sentence).", "62"),
    ("conv24_checklist", "Give a 3-item deployment checklist.", "1", "Add item 4: verify logs.", "log"),
    ("conv25_csv", "Output 2 CSV lines with header id,name and row 1,Studio.", "id,name", "Add row 2,Gateway.", "2,Gateway"),
    ("conv26_yaml", "Output a 2-line YAML snippet with host: 127.0.0.1 and port: 17802.", "17802", "Add mode: power.", "power"),
    # 27-31: Multi-turn memory retention
    ("conv27_mem_code", "Remember the secret code: DELTA-99. Reply OK.", "ok", "What was the secret code I told you?", "DELTA-99"),
    ("conv28_mem_city", "I am testing from Pune, Maharashtra. Reply Noted.", "noted", "Which city did I say I am testing from?", "Pune"),
    ("conv29_mem_num", "My port number is 17817. Reply Saved.", "saved", "Repeat my port number.", "17817"),
    ("conv30_mem_name", "The project codename is Hyperion. Reply Got it.", "got", "What is the project codename?", "Hyperion"),
    ("conv31_mem_list", "Remember these two items: apple, mango. Reply Ready.", "ready", "Which two fruits did I ask you to remember?", "mango"),
    # 32-36: Edge cases & formatting compliance
    ("conv32_exact", "Reply with exactly: LIVE_STRESS_OK", "LIVE_STRESS_OK", "Reply with exactly: TURN_TWO_OK", "TURN_TWO_OK"),
    ("conv33_unicode", "Translate 'Good morning' to Hindi in Devanagari script.", "सुप्रभात", "Now translate it to Spanish.", "Buenos"),
    ("conv34_short", "Name the capital of Japan in one word.", "Tokyo", "Name the capital of France in one word.", "Paris"),
    ("conv35_correction", "Name a planet in our solar system.", "e", "Pick a different planet than the one you just named.", "a"),
    ("conv36_code_only", "Output only the Python expression to reverse string s.", "[::-1]", "Output only the Python function call to get length of s.", "len(s)"),
]


def run_suite_c():
    print(f"\n=== SUITE C: {len(CONVERSATIONS)} Live Multi-Turn Conversations ({len(CONVERSATIONS)*2} tasks) ===", flush=True)
    st, raw, ms = gateway_chat([{"role": "user", "content": "Reply OK."}], max_tokens=16, timeout=120)
    txt, fin, _ = extract_chat_text(raw)
    record("SuiteC_Warmup", "model_warmup", st == 200 and len(txt) > 0, f"HTTP {st} '{txt[:30]}'", ms)
    if st != 200:
        print(f"  [WARN] Warmup failed (HTTP {st}): {raw[:200]}", flush=True)

    for idx, (cid, u1, expect1, u2, expect2) in enumerate(CONVERSATIONS, 1):
        msgs = [{"role": "user", "content": u1}]
        st1, raw1, ms1 = gateway_chat(msgs, max_tokens=180, timeout=90)
        t1, fin1, _ = extract_chat_text(raw1)
        ok1 = st1 == 200 and len(t1) > 0 and (expect1.lower() in t1.lower())
        record("SuiteC_Conv", f"{cid}_turn1", ok1, f"ok ({ms1}ms)" if ok1 else f"HTTP {st1} fin={fin1} got='{t1[:120]}' expected~'{expect1}'", ms1)

        msgs.append({"role": "assistant", "content": t1 or "OK"})
        msgs.append({"role": "user", "content": u2})
        st2, raw2, ms2 = gateway_chat(msgs, max_tokens=180, timeout=90)
        t2, fin2, _ = extract_chat_text(raw2)
        ok2 = st2 == 200 and len(t2) > 0 and (expect2.lower() in t2.lower())
        record("SuiteC_Conv", f"{cid}_turn2", ok2, f"ok ({ms2}ms)" if ok2 else f"HTTP {st2} fin={fin2} got='{t2[:120]}' expected~'{expect2}'", ms2)
        if idx % 9 == 0:
            print(f"  ... completed {idx}/{len(CONVERSATIONS)} conversations ({len(failures)} failures so far)", flush=True)


# ============================================================================
# SUITE D: END-TO-END TOOL-CALLING & DEEP RESEARCH VIA STUDIO QUEUE (8 tasks)
# ============================================================================
def submit_and_wait_chat_job(messages, tools=None, timeout=90):
    payload = {
        "messages": messages,
        "max_tokens": 512,
        "reasoning_effort": "none",
    }
    if tools:
        payload["tools"] = tools
        payload["tool_choice"] = "auto"
    st, raw, ms = http_req(17802, "POST", "/api/jobs", body={"capability": "chat", "model": MODEL, "payload": payload}, timeout=20)
    if st not in (200, 201, 202):
        return False, f"submit HTTP {st}: {raw[:140]}", ms, None
    job_id = json.loads(raw).get("id")
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout:
        jst, jraw, _ = http_req(17802, "GET", f"/api/jobs/{job_id}", timeout=15)
        if jst == 200:
            job = json.loads(jraw).get("job") or {}
            state = (job.get("state") or "").upper()
            if state == "COMPLETED":
                ost, oraw, _ = http_req(17802, "GET", f"/api/job-output/{job_id}", timeout=15)
                return ost == 200, oraw, int((time.monotonic() - t0) * 1000) + ms, job_id
            if state in ("FAILED", "CANCELLED", "INTERRUPTED"):
                return False, f"job {state}: {job.get('error')}", int((time.monotonic() - t0) * 1000) + ms, job_id
        time.sleep(0.4)
    return False, "timeout waiting for job", int((time.monotonic() - t0) * 1000) + ms, job_id


def run_suite_d():
    print("\n=== SUITE D: End-to-End Tool Calling & Deep Research ===", flush=True)
    web_tool_spec = {
        "type": "function",
        "function": {
            "name": "web_search",
            "description": "Search the live web for current facts or documentation.",
            "parameters": {
                "type": "object",
                "properties": {
                    "query": {"type": "string"},
                    "count": {"type": "integer"},
                },
                "required": ["query"],
            },
        },
    }
    calc_tool_spec = {
        "type": "function",
        "function": {
            "name": "calculator",
            "description": "Evaluate exact arithmetic expression.",
            "parameters": {
                "type": "object",
                "properties": {"expression": {"type": "string"}},
                "required": ["expression"],
            },
        },
    }

    ok, raw, ms, jid = submit_and_wait_chat_job(
        [{"role": "user", "content": "Use the calculator tool to compute 123 * 456. Call the tool now."}],
        tools=[calc_tool_spec],
    )
    txt, fin, tcalls = extract_chat_text(raw) if ok else ("", "", [])
    called_calc = any((tc.get("function") or {}).get("name") == "calculator" for tc in tcalls)
    passed = ok and (called_calc or "56088" in txt.replace(",", ""))
    record("SuiteD_ToolLoop", "e2e_calculator_tool_call", passed, f"called={called_calc} txt='{txt[:80]}'" if passed else raw[:160], ms)

    dr_topics = [
        ("deep_research_swiftui", "Do deep research on SwiftUI NavigationSplitView on macOS and cite sources."),
        ("deep_research_sqlite", "Research SQLite WAL mode benefits and concurrency limits with sources."),
        ("deep_research_mlx", "Do deep research on Apple MLX framework for local LLMs on Apple Silicon."),
    ]
    for name, prompt in dr_topics:
        t0 = time.monotonic()
        ok1, raw1, ms1, _ = submit_and_wait_chat_job(
            [{"role": "system", "content": "You have web_search available. Always call web_search first for research questions."},
             {"role": "user", "content": prompt}],
            tools=[web_tool_spec],
        )
        txt1, _, tcalls1 = extract_chat_text(raw1) if ok1 else ("", "", [])
        q = prompt
        if tcalls1:
            try:
                args = json.loads((tcalls1[0].get("function") or {}).get("arguments") or "{}")
                if args.get("query"):
                    q = args["query"]
            except Exception:
                pass
        wst, wraw, _ = tool_exec("web_search", {"query": q, "count": 3}, conv_id=name)
        wok, wtext, werr = extract_tool_text(wraw)
        ok2, raw2, ms2, _ = submit_and_wait_chat_job(
            [
                {"role": "system", "content": f"Verified live web search results:\n{wtext[:4000]}\nWrite a concise, cited research summary using these results."},
                {"role": "user", "content": prompt},
            ],
            tools=None,
        )
        txt2, fin2, _ = extract_chat_text(raw2) if ok2 else ("", "", [])
        total_ms = int((time.monotonic() - t0) * 1000)
        passed = ok1 and wst == 200 and wok and ok2 and len(txt2) > 80
        record("SuiteD_ToolLoop", name, passed, f"tool_called={bool(tcalls1)} synth_len={len(txt2)}" if passed else f"ok1={ok1} wok={wok} ok2={ok2} err={werr}", total_ms)

    for idx, (q, exp) in enumerate([
        ("Reply with exactly: QUEUE_OK_1", "QUEUE_OK_1"),
        ("What is 9 * 9? Reply with the number only.", "81"),
        ("Name the largest planet in our solar system.", "Jupiter"),
        ("Reply with exactly: QUEUE_OK_4", "QUEUE_OK_4"),
    ], 1):
        ok, raw, ms, _ = submit_and_wait_chat_job([{"role": "user", "content": q}])
        txt, fin, _ = extract_chat_text(raw) if ok else ("", "", [])
        passed = ok and exp.lower() in txt.lower()
        record("SuiteD_ToolLoop", f"queued_job_{idx}", passed, f"ok '{txt[:40]}'" if passed else f"ok={ok} got='{txt[:80]}'", ms)


# ============================================================================
# SUITE E: CONCURRENCY BURST (12 parallel API tasks)
# ============================================================================
def run_suite_e():
    print("\n=== SUITE E: Concurrency & Stability Burst (12 parallel requests) ===", flush=True)
    endpoints = [
        "/api/status", "/api/models", "/api/jobs", "/api/leases",
        "/api/memory", "/api/clients", "/api/artifacts", "/api/usage/coverage",
        "/api/status", "/api/models", "/api/jobs", "/api/diagnostics?probe=0",
    ]
    def hit(i_path):
        i, p = i_path
        st, raw, ms = http_req(17802, "GET", p, timeout=20)
        return i, p, st, raw, ms

    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
        for i, p, st, raw, ms in ex.map(hit, enumerate(endpoints)):
            ok = st == 200 and "database is locked" not in raw.lower()
            record("SuiteE_Burst", f"parallel_{i+1}_{p.split('?')[0].split('/')[-1]}", ok, f"HTTP {st}" if ok else f"HTTP {st}: {raw[:120]}", ms)


def main():
    t_start = time.monotonic()
    run_suite_a()
    run_suite_b()
    run_suite_c()
    run_suite_d()
    run_suite_e()
    elapsed = round(time.monotonic() - t_start, 2)

    passed = sum(1 for r in results if r["ok"])
    total = len(results)
    by_suite = {}
    for r in results:
        s = by_suite.setdefault(r["suite"], {"passed": 0, "total": 0})
        s["total"] += 1
        if r["ok"]:
            s["passed"] += 1

    report = {
        "model": MODEL,
        "elapsed_s": elapsed,
        "passed": passed,
        "failed": total - passed,
        "total": total,
        "by_suite": by_suite,
        "failures": failures,
        "results": results,
    }
    REPORT_PATH.write_text(json.dumps(report, indent=2))
    print(f"\n==========================================", flush=True)
    print(f"LIVE STRESS TEST COMPLETE in {elapsed}s: {passed}/{total} PASSED ({len(failures)} failed)", flush=True)
    for k, v in by_suite.items():
        print(f"  {k:18s}: {v['passed']}/{v['total']}", flush=True)
    if failures:
        print("\nFAILURES:", flush=True)
        for f in failures[:20]:
            print(f"  - [{f['suite']}] {f['name']}: {f['detail']}", flush=True)
    sys.exit(0 if not failures else 1)


if __name__ == "__main__":
    main()

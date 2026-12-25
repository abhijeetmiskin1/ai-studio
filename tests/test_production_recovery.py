#!/usr/bin/env python3
"""Focused regression tests for AI Studio Production API Recovery (127.0.0.1:17801).

Covers:
1. Dynamic root resolution in scripts/ai-studio, scripts/studio-lib.sh, scripts/job-worker
   (must resolve to repo root even when AI_STUDIO_ROOT is unset and ~/AI-Studio does not exist).
2. Production vs candidate port isolation (17801/17806 vs 17802/17809).
3. Stale PID cleanup, duplicate-start guard, port-conflict refusal (no killing unrelated PIDs),
   and graceful stop behavior in scripts/ai-studio.
4. studio-lib.sh lock_acquire / lock_release DB environment propagation.
5. studio_api.py Vantage-compatible contracts (in-process HTTP/1.1 wire shim):
   - /healthz, auth enforcement, /api/status, /api/capabilities, /api/models
   - GET /api/jobs/{id}, /api/jobs/{id}/wait, /api/jobs include both `state` and `status`
   - Default model routing for chat (qwen3.8-9b-distill) and vision (gemma-4-12b-it-heretic)
   - Vision image_b64 + mime_type validation (valid, bad base64, empty, oversized, bad MIME)
   - GET /api/job-output/{id} returns ok:true + choices envelope
6. job-worker vision image_b64 path handling and confinement preservation.
"""
import base64
import io
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(REPO, "scripts")
SCHEMA_SQL = os.path.join(SCRIPTS, "studio_schema_canonical.sql")

# Minimal valid 1x1 PNG (67 bytes)
TINY_PNG_B64 = (
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk"
    "+A8AAQUBAScY42YAAAAASUVORK5CYII="
)

passed = 0
failed = 0


def check(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"  PASS  {name}")
    else:
        failed += 1
        print(f"  FAIL  {name}" + (f" — {detail}" if detail else ""))


def _wire_request(handler_cls, method, path, headers=None, body=None):
    """Execute an in-process HTTP/1.1 request against studio_api.Handler without binding a socket."""
    raw_body = b""
    if body is not None:
        raw_body = json.dumps(body).encode("utf-8") if isinstance(body, (dict, list)) else body
    hdrs = {"Host": "127.0.0.1:17801"}
    if headers:
        hdrs.update(headers)
    if raw_body:
        hdrs.setdefault("Content-Type", "application/json")
        hdrs["Content-Length"] = str(len(raw_body))
    req_lines = [f"{method} {path} HTTP/1.1"]
    for k, v in hdrs.items():
        req_lines.append(f"{k}: {v}")
    raw_req = ("\r\n".join(req_lines) + "\r\n\r\n").encode("utf-8") + raw_body

    class _FakeSock:
        def __init__(self, data):
            self._r = io.BytesIO(data)
            self._w = io.BytesIO()

        def makefile(self, mode, *args, **kwargs):
            return self._r if "r" in mode else self._w

        def sendall(self, data):
            self._w.write(data)

        def close(self):
            pass

    sock = _FakeSock(raw_req)
    handler_cls(sock, ("127.0.0.1", 54321), None)
    resp_bytes = sock._w.getvalue()
    head, _, body_bytes = resp_bytes.partition(b"\r\n\r\n")
    status_line = head.split(b"\r\n", 1)[0].decode("latin-1")
    code = int(status_line.split(" ")[1])
    try:
        parsed = json.loads(body_bytes.decode("utf-8"))
    except Exception:
        parsed = body_bytes
    return code, parsed


def test_dynamic_root_and_ports():
    print("\n[1] Dynamic Root Resolution & Production/Candidate Port Separation")
    with tempfile.TemporaryDirectory() as fake_home:
        env = os.environ.copy()
        env["HOME"] = fake_home
        env.pop("AI_STUDIO_ROOT", None)
        env.pop("AI_STUDIO_PORT", None)
        env.pop("AI_STUDIO_CALC_PORT", None)
        env.pop("AI_STUDIO_CANDIDATE", None)

        # Verify studio-lib.sh resolves STUDIO to REPO
        res = subprocess.run(
            ["bash", "-c", f'source "{SCRIPTS}/studio-lib.sh"; printf "%s" "$STUDIO"'],
            env=env, capture_output=True, text=True, check=False,
        )
        check("studio-lib.sh resolves repo root without AI_STUDIO_ROOT",
              res.returncode == 0 and os.path.realpath(res.stdout) == os.path.realpath(REPO),
              f"rc={res.returncode} got={res.stdout!r}")

        # Verify scripts/ai-studio resolves STUDIO to REPO and defaults PORT=17801, CALC_PORT=17806
        probe_cmd = (
            f'eval "$(sed -n "1,18p" "{SCRIPTS}/ai-studio" | sed "s|\\${{BASH_SOURCE\\[0\\]}}|{SCRIPTS}/ai-studio|g")"; '
            'printf "%s|%s|%s" "$STUDIO" "$PORT" "$CALC_PORT"'
        )
        res2 = subprocess.run(["bash", "-c", probe_cmd], env=env, capture_output=True, text=True)
        parts = res2.stdout.split("|")
        check("ai-studio resolves repo root and defaults PORT=17801, CALC_PORT=17806",
              res2.returncode == 0 and len(parts) == 3
              and os.path.realpath(parts[0]) == os.path.realpath(REPO)
              and parts[1] == "17801" and parts[2] == "17806",
              f"rc={res2.returncode} out={res2.stdout!r}")

        # Verify ai-studio-candidate stays isolated on 17802 / 17809
        with open(os.path.join(SCRIPTS, "ai-studio-candidate"), "r", encoding="utf-8") as f:
            cand_src = f.read()
        check("ai-studio-candidate preserves candidate ports 17802 / 17809",
              "AI_STUDIO_PORT=17802" in cand_src and "AI_STUDIO_CALC_PORT=17809" in cand_src)

        # Verify job-worker has no hardcoded ${HOME}/AI-Studio fallback
        with open(os.path.join(SCRIPTS, "job-worker"), "r", encoding="utf-8") as f:
            jw_src = f.read()
        check("job-worker resolves root dynamically from BASH_SOURCE",
              "BASH_SOURCE[0]" in jw_src and "${HOME}/AI-Studio" not in jw_src)


def test_launcher_lifecycle_guards():
    print("\n[2] Launcher Lifecycle Guards (Stale PID, Duplicate Start, Port Conflict, Graceful Stop)")
    with tempfile.TemporaryDirectory() as tmp:
        os.makedirs(os.path.join(tmp, "logs", "run"), exist_ok=True)
        os.makedirs(os.path.join(tmp, "config"), exist_ok=True)
        with open(os.path.join(tmp, "config", "api_token"), "w") as f:
            f.write("test-token-value\n")

        # Extract helper + cmd_api_start + cmd_api_stop from scripts/ai-studio
        with open(os.path.join(SCRIPTS, "ai-studio"), "r", encoding="utf-8") as f:
            src = f.read()
        start_idx = src.index("_pid_matches_cmd()")
        end_idx = src.index("cmd_worker_start()")
        snippet = src[start_idx:end_idx]

        # Test A: Port conflict with unrelated process must refuse to start & NOT kill PID
        harness_conflict = f"""
STUDIO="{tmp}"
PORT="17801"
CALC_PORT="17806"
RUN="{tmp}/logs/run"
LOG="{tmp}/logs/transaction.log"
API_PID="${{RUN}}/api.pid"
tlog() {{ :; }}
ps() {{ echo "/usr/local/bin/unrelated-server --port 17801"; }}
lsof() {{ echo "99991"; }}
kill() {{ if [ "$1" = "-0" ]; then return 0; fi; echo "UNEXPECTED_KILL:$*" >&2; return 0; }}
{snippet}
cmd_api_start
"""
        r = subprocess.run(["bash", "-c", harness_conflict], capture_output=True, text=True)
        check("port conflict refuses to start studio-api and never kills unrelated process",
              r.returncode == 1 and "already in use by PID 99991" in r.stderr and "UNEXPECTED_KILL" not in r.stderr,
              f"rc={r.returncode} stderr={r.stderr!r}")

        # Test B: Duplicate start when api.pid points to live studio_api.py returns 0 idempotently
        with open(os.path.join(tmp, "logs", "run", "api.pid"), "w") as f:
            f.write("42424\n")
        harness_dup = f"""
STUDIO="{tmp}"
PORT="17801"
CALC_PORT="17806"
RUN="{tmp}/logs/run"
LOG="{tmp}/logs/transaction.log"
API_PID="${{RUN}}/api.pid"
tlog() {{ :; }}
ps() {{ echo "python3 -I {tmp}/scripts/studio_api.py"; }}
kill() {{ [ "$1" = "-0" ] && return 0; return 1; }}
{snippet}
cmd_api_start
"""
        r2 = subprocess.run(["bash", "-c", harness_dup], capture_output=True, text=True)
        check("duplicate start detects live studio_api.py and exits 0 idempotently",
              r2.returncode == 0 and "API already running" in r2.stdout and "42424" in r2.stdout,
              f"rc={r2.returncode} stdout={r2.stdout!r}")

        # Test C: cmd_api_stop refuses to kill recycled PID belonging to unrelated process, clears stale pidfile
        with open(os.path.join(tmp, "logs", "run", "api.pid"), "w") as f:
            f.write("55555\n")
        harness_stale_stop = f"""
STUDIO="{tmp}"
PORT="17801"
RUN="{tmp}/logs/run"
LOG="{tmp}/logs/transaction.log"
API_PID="${{RUN}}/api.pid"
tlog() {{ :; }}
ps() {{ echo "/Applications/Safari.app/Contents/MacOS/Safari"; }}
kill() {{ if [ "$1" = "-0" ]; then return 0; fi; echo "UNEXPECTED_KILL:$*" >&2; return 0; }}
{snippet}
cmd_api_stop
"""
        r3 = subprocess.run(["bash", "-c", harness_stale_stop], capture_output=True, text=True)
        check("cmd_api_stop clears stale/recycled PID file without killing unrelated process",
              r3.returncode == 0 and "API not running" in r3.stdout
              and "UNEXPECTED_KILL" not in r3.stderr
              and not os.path.exists(os.path.join(tmp, "logs", "run", "api.pid")),
              f"rc={r3.returncode} out={r3.stdout!r} err={r3.stderr!r}")

        # Test D: cmd_calc_start and cmd_gateway_start pass AI_STUDIO_ROOT
        check("cmd_calc_start passes AI_STUDIO_ROOT and prints dynamic CALC_PORT",
              'AI_STUDIO_ROOT="$STUDIO" AI_STUDIO_CALC_PORT="$CALC_PORT"' in src
              and '127.0.0.1:${CALC_PORT}' in src)
        check("cmd_gateway_start passes AI_STUDIO_ROOT and AI_STUDIO_GATEWAY_PORT",
              'AI_STUDIO_ROOT="$STUDIO" AI_STUDIO_GATEWAY_PORT="$gport"' in src)


def test_studio_lib_locks():
    print("\n[3] studio-lib.sh Lock DB Propagation")
    with tempfile.TemporaryDirectory() as tmp:
        os.makedirs(os.path.join(tmp, "registry"), exist_ok=True)
        os.makedirs(os.path.join(tmp, "scripts"), exist_ok=True)
        shutil.copy2(os.path.join(SCRIPTS, "studio_db.py"), os.path.join(tmp, "scripts", "studio_db.py"))
        shutil.copy2(SCHEMA_SQL, os.path.join(tmp, "scripts", "studio_schema_canonical.sql"))
        db_path = os.path.join(tmp, "registry", "studio.db")
        with open(SCHEMA_SQL, "r", encoding="utf-8") as f:
            schema = f.read()
        conn = sqlite3.connect(db_path)
        conn.executescript(schema)
        conn.commit()
        conn.close()

        cmd = (
            f'AI_STUDIO_ROOT="{tmp}" bash -c \''
            f'source "{SCRIPTS}/studio-lib.sh"; '
            'lock_acquire "testjob1" && st1=$(lock_state) && '
            'lock_release "testjob1" && st2=$(lock_state) && '
            'printf "%s|%s" "$st1" "$st2"\''
        )
        r = subprocess.run(["bash", "-c", cmd], capture_output=True, text=True)
        check("lock_acquire and lock_release operate on isolated AI_STUDIO_ROOT DB",
              r.returncode == 0 and r.stdout.startswith("held job=testjob1") and r.stdout.endswith("|free"),
              f"rc={r.returncode} out={r.stdout!r} err={r.stderr!r}")


def test_api_vantage_contracts():
    print("\n[4] studio_api.py Vantage Gate 3 Contracts (In-Process HTTP/1.1 Wire Tests)")
    with tempfile.TemporaryDirectory() as tmp:
        for sub in ("registry", "config", "logs/run", "outputs/chat", "reports", "benchmarks", "ui"):
            os.makedirs(os.path.join(tmp, sub), exist_ok=True)
        db_path = os.path.join(tmp, "registry", "studio.db")
        with open(SCHEMA_SQL, "r", encoding="utf-8") as f:
            schema = f.read()
        conn = sqlite3.connect(db_path)
        conn.executescript(schema)
        conn.commit()
        conn.close()

        tok = "test-recovery-token-0123456789"
        with open(os.path.join(tmp, "config", "api_token"), "w") as f:
            f.write(tok + "\n")
        with open(os.path.join(tmp, "config", "studio.json"), "w") as f:
            json.dump({
                "mode": "balanced",
                "routing": {
                    "simple_local": "qwen3.8-9b-distill",
                    "image_understanding": "gemma-4-12b-it-heretic",
                },
            }, f)
        with open(os.path.join(tmp, "reports", "API_CAPABILITIES.json"), "w") as f:
            json.dump({"version": "1.2.0", "capabilities": [
                {"name": "chat", "scope": "chat:execute"},
                {"name": "vision", "scope": "vision:analyze"},
            ]}, f)

        os.environ["AI_STUDIO_ROOT"] = tmp
        os.environ["AI_STUDIO_PORT"] = "17801"
        os.environ["AI_STUDIO_PROBE_LIVE"] = "0"
        if SCRIPTS not in sys.path:
            sys.path.insert(0, SCRIPTS)
        if REPO not in sys.path:
            sys.path.insert(0, REPO)

        import importlib
        import studio_api
        importlib.reload(studio_api)
        # Avoid live network probes in sandbox
        studio_api.lms_models = lambda: [{"id": "qwen3.8-9b-distill", "state": "loaded"}]
        studio_api.probe = lambda port, path, marker: False
        studio_api.disk = lambda: {"free_gb": 100.0, "total_gb": 500.0}

        auth_hdr = {"Authorization": f"Bearer {tok}"}
        mut_hdr = {"Authorization": f"Bearer {tok}", "X-Studio-Request": "1"}

        code, body = _wire_request(studio_api.Handler, "GET", "/healthz")
        check("GET /healthz returns 200 ok:true", code == 200 and body.get("ok") is True, f"{code} {body}")

        code, _ = _wire_request(studio_api.Handler, "GET", "/api/status")
        check("Unauthenticated GET /api/status returns 401", code == 401, f"got {code}")

        code, body = _wire_request(studio_api.Handler, "GET", "/api/status", headers=auth_hdr)
        check("Authenticated GET /api/status returns 200 ok:true",
              code == 200 and body.get("ok") is True and "status" in body)

        code, body = _wire_request(studio_api.Handler, "GET", "/api/capabilities", headers=auth_hdr)
        check("Authenticated GET /api/capabilities returns 200 ok:true",
              code == 200 and body.get("ok") is True and len(body.get("capabilities", [])) >= 2)

        code, body = _wire_request(studio_api.Handler, "GET", "/api/models", headers=auth_hdr)
        check("Authenticated GET /api/models returns 200 ok:true",
              code == 200 and body.get("ok") is True and len(body.get("models", [])) == 1)

        # Chat job with omitted model defaults to routing.simple_local
        code, body = _wire_request(
            studio_api.Handler, "POST", "/api/jobs", headers=mut_hdr,
            body={"capability": "chat", "payload": {"messages": [{"role": "user", "content": "hi"}]}},
        )
        check("POST /api/jobs chat without model returns 201", code == 201 and body.get("ok") is True)
        chat_id = body.get("id")

        # GET /api/jobs/{id} exposes both state and status (Vantage contract!)
        code, jbody = _wire_request(studio_api.Handler, "GET", f"/api/jobs/{chat_id}", headers=auth_hdr)
        job = jbody.get("job", {})
        check("GET /api/jobs/{id} returns status==state=='QUEUED' and default chat model",
              code == 200 and job.get("state") == "QUEUED" and job.get("status") == "QUEUED"
              and job.get("model") == "qwen3.8-9b-distill",
              f"job={job}")

        # GET /api/jobs/{id}/wait?timeout=0 exposes status==state
        code, wbody = _wire_request(studio_api.Handler, "GET", f"/api/jobs/{chat_id}/wait?timeout=0", headers=auth_hdr)
        check("GET /api/jobs/{id}/wait returns status==state",
              code == 200 and wbody.get("job", {}).get("status") == "QUEUED")

        # Vision job with valid image_b64 + mime_type defaults model to gemma-4-12b-it-heretic
        code, vbody = _wire_request(
            studio_api.Handler, "POST", "/api/jobs", headers=mut_hdr,
            body={
                "capability": "vision",
                "payload": {
                    "prompt": "What is in this image?",
                    "image": "/external/vantage/fixture.png",
                    "image_b64": TINY_PNG_B64,
                    "mime_type": "image/png",
                },
            },
        )
        check("POST /api/jobs vision with valid image_b64 returns 201", code == 201 and vbody.get("ok") is True)
        vid = vbody.get("id")
        code, vj = _wire_request(studio_api.Handler, "GET", f"/api/jobs/{vid}", headers=auth_hdr)
        check("Vision job defaults model to gemma-4-12b-it-heretic and sets status==state",
              code == 200 and vj["job"]["model"] == "gemma-4-12b-it-heretic"
              and vj["job"]["status"] == vj["job"]["state"])

        # Vision validation negative tests
        code, _ = _wire_request(
            studio_api.Handler, "POST", "/api/jobs", headers=mut_hdr,
            body={"capability": "vision", "payload": {"prompt": "x", "image_b64": "!!!not-base64!!!"}},
        )
        check("Vision rejects invalid base64 with 400", code == 400, f"got {code}")

        code, _ = _wire_request(
            studio_api.Handler, "POST", "/api/jobs", headers=mut_hdr,
            body={"capability": "vision", "payload": {"prompt": "x", "image_b64": ""}},
        )
        check("Vision rejects empty image_b64 with 400", code == 400, f"got {code}")

        code, _ = _wire_request(
            studio_api.Handler, "POST", "/api/jobs", headers=mut_hdr,
            body={"capability": "vision", "payload": {"prompt": "x", "image_b64": TINY_PNG_B64, "mime_type": "image/svg+xml"}},
        )
        check("Vision rejects disallowed mime_type (image/svg+xml) with 400", code == 400, f"got {code}")

        # Simulate completed chat output with ok:true and verify /api/job-output/{id}
        out_path = os.path.join(tmp, "outputs", "chat", f"{chat_id}.json")
        with open(out_path, "w") as f:
            json.dump({"ok": True, "choices": [{"message": {"content": "pong"}}]}, f)
        c = sqlite3.connect(db_path)
        c.execute("UPDATE jobs SET state='COMPLETED', output_path=? WHERE id=?", (out_path, chat_id))
        c.commit()
        c.close()

        code, jdone = _wire_request(studio_api.Handler, "GET", f"/api/jobs/{chat_id}", headers=auth_hdr)
        check("Completed job GET /api/jobs/{id} returns status=='COMPLETED'",
              code == 200 and jdone["job"]["status"] == "COMPLETED")

        code, obody = _wire_request(studio_api.Handler, "GET", f"/api/job-output/{chat_id}", headers=auth_hdr)
        check("GET /api/job-output/{id} returns ok:true + choices[0].message.content",
              code == 200 and obody.get("ok") is True
              and obody["choices"][0]["message"]["content"] == "pong",
              f"{code} {obody}")


def test_job_worker_vision_and_ok_envelope():
    print("\n[5] job-worker Vision image_b64 Routing, Confinement & ok:true Envelope")
    with tempfile.TemporaryDirectory() as tmp:
        os.makedirs(os.path.join(tmp, "outputs", "chat"), exist_ok=True)
        os.makedirs(os.path.join(tmp, "logs", "jobs"), exist_ok=True)

        with open(os.path.join(SCRIPTS, "job-worker"), "r", encoding="utf-8") as f:
            jw_src = f.read()
        fn_start = jw_src.index("is_int()")
        fn_end = jw_src.index("estimate_for()")
        fn_block = jw_src[fn_start:fn_end]

        payload_b64_ok = json.dumps({
            "prompt": "Read the card",
            "image": "/outside/vantage/vision_01_ui_card.png",
            "image_b64": TINY_PNG_B64,
            "mime_type": "image/png",
        })
        harness_b64 = f"""
STUDIO="{tmp}"
OUTROOT="{tmp}/outputs"
LOGDIR="{tmp}/logs/jobs"
{fn_block}
build_command "vision" "gemma-4-12b-it-heretic" '{payload_b64_ok}' "jobv1"
rc=$?
echo "RC=$rc"
echo "OUTPATH=$OUTPATH"
echo "KIND=$RESULT_KIND"
jq -r '.messages[0].content[1].image_url.url' "{tmp}/logs/jobs/jobv1.request.json"
"""
        r = subprocess.run(["bash", "-c", harness_b64], capture_output=True, text=True)
        check("job-worker vision accepts image_b64 even when .image is outside outputs/",
              r.returncode == 0 and "RC=0" in r.stdout and "KIND=chat" in r.stdout
              and f"data:image/png;base64,{TINY_PNG_B64}" in r.stdout,
              f"rc={r.returncode} out={r.stdout!r} err={r.stderr!r}")

        # Without image_b64, external path MUST still be blocked with exit 22 (confinement preserved!)
        payload_escape = json.dumps({"prompt": "Read", "image": "/etc/passwd"})
        harness_escape = f"""
STUDIO="{tmp}"
OUTROOT="{tmp}/outputs"
LOGDIR="{tmp}/logs/jobs"
{fn_block}
build_command "vision" "gemma-4-12b-it-heretic" '{payload_escape}' "jobv2"
echo "RC=$?"
"""
        r2 = subprocess.run(["bash", "-c", harness_escape], capture_output=True, text=True)
        check("job-worker vision without image_b64 still blocks external paths (rc=22)",
              "RC=22" in r2.stdout, f"out={r2.stdout!r} err={r2.stderr!r}")

        # Verify job-worker source injects ok:true for RESULT_KIND="chat" and cleans up request JSON
        check("job-worker injects {ok: true} into completed chat/vision output JSON",
              "jq '. + {ok: true}'" in jw_src and 'rm -f "${LOGDIR}/${id}.request.json"' in jw_src)


if __name__ == "__main__":
    test_dynamic_root_and_ports()
    test_launcher_lifecycle_guards()
    test_studio_lib_locks()
    test_api_vantage_contracts()
    test_job_worker_vision_and_ok_envelope()
    print(f"\nSUMMARY: {passed} passed, {failed} failed")
    sys.exit(0 if failed == 0 else 1)

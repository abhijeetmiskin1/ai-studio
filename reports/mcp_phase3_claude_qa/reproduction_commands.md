# Phase 3 Independent QA — Reproduction Commands

All commands run from repo root `/Users/abhijeetmiskin/AppData/Ai studio`
unless stated. Read-only; scratch under `/tmp/p3qa*`. Canonical DB safety:
every QA probe used `sqlite3 mode=ro` or an explicit temp `db_path`;
canonical pragmas verified unchanged (v16 / ok / 41) before and after.

## A. Candidate & evidence integrity (§3, §13)

```bash
shasum -a 256 "native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio"
# ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc  (MATCH)
shasum -a 256 "native/AIStudio/build/AI Studio 1.5.35-phase3.app/Contents/MacOS/AIStudio"
# ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5  (MATCH)
file "native/AIStudio/build/AI Studio 1.5.35-phase3.app/Contents/MacOS/AIStudio"   # Mach-O arm64
codesign --verify --deep --strict "native/AIStudio/build/AI Studio 1.5.35-phase3.app"  # rc=0
codesign --verify --deep --strict "native/AIStudio/build/AI Studio 1.5.35.app"         # rc=0
git rev-parse --abbrev-ref HEAD && git rev-parse HEAD && git status --porcelain | wc -l
# main / df112617da5d16e1fc96e7cad2eceb5709fe63aa / 58
(cd reports/mcp_phase3_acceptance && shasum -a 256 -c SHA256SUMS.txt)   # 6/6 OK from inside dir
shasum -a 256 -c reports/mcp_phase3_acceptance/SHA256SUMS.txt           # FAILS from repo root (bare filenames) -> QA3-007
```

## B. Canonical DB state (read-only, expect v16/ok/41; candidate v0/ok/19)

```bash
python3 - <<'PY'
import sqlite3
for p in ["registry/studio.db","candidate/registry/studio.db"]:
    c=sqlite3.connect(f"file:{p}?mode=ro",uri=True)
    print(p, c.execute("PRAGMA user_version").fetchone()[0],
          c.execute("PRAGMA integrity_check").fetchone()[0],
          c.execute("SELECT count(*) FROM sqlite_master WHERE type='table'").fetchone()[0])
PY
```

## C. Isolated stdio discovery + live read-only tool calls (safe)

Uses `MCPHub(db_path=<tmp>)` — never the default/canonical path, never
`nextgen_cli.py mcp-*` (QA3-001). `tools/call` requires approval: the script
requests a token, then redeems it with identical args (read-only tools only).

```bash
cat > /tmp/p3qa/discover.py <<'PY'
import json, sys, tempfile, pathlib
sys.path.insert(0, "/Users/abhijeetmiskin/AppData/Ai studio")
from integrations.mcp.hub import MCPHub
tmp = pathlib.Path(tempfile.mkdtemp(prefix="p3qa_"))
hub = MCPHub(db_path=tmp / "iso.db")
hub.seed_local_servers(approve_all=True)
for sid in ["mcp-local-studio", "mcp-shuttrr"]:
    r = hub.sync_server(sid)
    print(sid, r["ok"], r["protocol_version"], r["tools_count"], r["resources_count"], r["prompts_count"])
PY
/usr/bin/python3 -I /tmp/p3qa/discover.py
# mcp-local-studio True 2026-07-28 17 4 3      <- scoped (report claims 36)
# mcp-shuttrr      True 2025-06-18 20 0 0
```

Live `:17802` read-only calls (expect `get_resource_status` ok,
`local_chat` scope-denied, mutated-args replay → conflict):

```bash
curl -s http://127.0.0.1:17802/healthz        # {"ok": true, ...} HTTP 200
curl -s http://127.0.0.1:8484/                # HTTP 000 (Shuttrr not listening)
# approved_call pattern: see CLAUDE_INDEPENDENT_QA_REPORT.md section 5 results
```

## D. Transport stress (200 KB stderr + mandatory timeout kill)

```bash
# sleeper server: floods stderr 200KB, answers discover/initialize, sleeps 10s on tools/call
python3 -I /tmp/p3qa/stress.py
# SYNC noisy(200KB stderr): ok=True proto=2026-07-28 dur_ms=207
# CALL timeout: status=timeout dur_ms=1510 wall=1.52 configured_timeout_ms=1500
# orphan noisy procs after timeout: (none)
```

## E. Calculator discrepancy (§7) — interpreter selection, not regression

```bash
/usr/bin/python3 -I tests/calc_cases.py
# total 41 passed 32  (9x ModuleNotFoundError: pint/sympy cases)
./environments/math/bin/python -I tests/calc_cases.py
# {"total": 41, "passed": 41, "failures": []}
./environments/math/bin/python -c "import pint, sympy; print(pint.__version__, sympy.__version__)"
# 0.26.2 1.14.0
```

Owner one-liner for the true baseline: `cd "/Users/abhijeetmiskin/AppData/Ai studio" && ./environments/math/bin/python -I tests/calc_cases.py`

## F. Colab classification (§11)

```bash
mkdir -p /tmp/p3qa/colablog
candidate/environments/mcp/colab-mcp/bin/colab-mcp -l /tmp/p3qa/colablog   # binds ws://localhost here; sandbox bind failure is environment-specific
tail /tmp/p3qa/colablog/colab-mcp.*.log   # "server listening on [::1]:...", tool list trace/fail/sleep
# Live pairing (signed-in Chrome Colab tab) NOT performed by QA -> owner step.
```

## G. GUI acceptance — EXECUTED 2026-12-10 (owner-authorized; see addendum 4)

Executed against a separate test bundle
(`native/AIStudio/build/AI Studio 1.5.35-phase3qa.app`, QA-fixed binary,
preserved bundles untouched). Genuine screenshots filed in
`reports/mcp_phase3_claude_qa/gui_evidence/` (11 files). All steps below
passed: initial CONNECTED×3 rows, Disconnect→Connect, Restart (child PID
swap, no duplicates), Add→Approve→Connect ERROR surface (`Error: MCP
call timed out: initialize`), Remove confirmation (Cancel preserves;
confirm removes only the temp server), `Cmd+Q` zero orphans, canonical DB
unchanged (16/ok/41). The steps are preserved below as the reproducible
owner procedure.

Evidence dir (per owner guide): `reports/mcp_phase3_acceptance/owner_ui_evidence/`

1. Apply/verify QA3-001 fix first (CLI must honor `AI_STUDIO_DB`; confirm by
   running section B pragmas before/after `nextgen_cli.py mcp-seed` with a
   temp `AI_STUDIO_DB`).
2. Launch `native/AIStudio/build/AI Studio 1.5.35-phase3.app`.
3. Open **Integrations & MCP**; for each server record pill state
   (CONNECTED/DISCONNECTED/ERROR), protocol version, counts (`X tools · Y res · Z prompts`).
4. Click **Connect** → CONNECTED + counts; **Restart** → clean restart, no
   duplicate processes (`ps aux | grep studio_mcp` count stays 1/server);
   **Disconnect** → DISCONNECTED + child gone.
5. Force an error (e.g. disconnect `:8484` server path) → inline error banner, no freeze.
6. `Cmd+Q` → `pgrep -f studio_mcp` returns nothing (no orphans).
7. Save screenshots/screen recording under the evidence dir above; note
   scoped tool counts (expect 17 local / 12 root-CLI class counts, not 36/31).

## H. Shuttrr live-daemon spot-check (owner, when `:8484` is up)

Start Shuttrr, then via isolated hub (section C pattern) call
`shuttrr_status` and `download_model` with `confirm=false` — expect live
responses, not connection-refused `tool_error`.

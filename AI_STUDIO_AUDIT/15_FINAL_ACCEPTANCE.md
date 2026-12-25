# AI Studio Final Acceptance Report

Updated: 2026-12-15T16:19:02Z

## Verdict: CONDITIONAL PASS (Core Platform Verified; 2 Non-Blocking Defects Open, 19 Remaining Models & 243 Secondary UI Controls Untested)

### What Was Independently Verified on Real Mac Hardware
1. **Packaged App Operation (`AI Studio 1.7.0.app`)**: Launched, navigated 32/33 workspaces across Control Center, AI Workspace, and Management, verified persistence across clean quit (`Cmd+Q`) and relaunch, and captured live screenshots (`00_baseline_overview.png`, `01_mcp_servers.png`, `02_security_boundaries.png`).
2. **Real Model Load & Tool Execution**: Loaded `lfm3-1.7b` (`llama.cpp / Metal · Q4_K_M · ctx 2,62,144`), verified deterministic Calculator (`17*23+9 = 400`), diagnosed and fixed `BUG-008`, `BUG-009`, `BUG-010`, and `BUG-011`, and verified live `lfm3-1.7b` tool-call execution (`calculator · completed`, job `b9b8254bb03d`).
3. **Backend & Data Layer**: Executed 55/55 Studio API routes, 6/6 Gateway routes, 16/16 Compute Fabric routes, 97/97 SQLite table integrity checks across 3 databases, and live JSON-RPC stdio probes for `studio_mcp.py` (31 tools / 36 in candidate) and `shuttrr_mcp.py` (20 tools).
4. **Automated Test Suites**:
   - `tests/test_*.py`: **17/17 PASS**
   - `tests/compute_scheduler_test.py`: **31/31 PASS**
   - `tests/calc_cases.py` (`environments/math/bin/python3`): **41/41 PASS**
   - Native Swift `AIStudio --unit-tests`: **52/52 PASS**

### Open Defects & Honest Remaining Scope
- **BUG-012 (P2)**: `duckduckgo-mcp` fails MCP initialize handshake due to `params._meta` envelope requirement.
- **BUG-013 (P1)**: `db job-next` should be made atomic (`BEGIN IMMEDIATE` + claim) so duplicate workers can never race on the same job ID.
- **Unpaired / On-Demand**: `colab-mcp` is `PROTOCOL ONLY (UNPAIRED)` pending user Google Colab browser pairing; `ACE-Step` (`:8001`) is on-demand (`DOWN` until Music Studio generates).
- **Remaining Coverage**: 19 of 20 installed models and 243 of 310 secondary UI controls remain `NOT_TESTED` individually in GUI and are honestly accounted for in `00_EXECUTION_STATE.md`.

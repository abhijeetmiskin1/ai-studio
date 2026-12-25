# CLAUDE FIX ADDENDUM — PD-QA-009 + PD-QA-002 (Phase D authorized fix cycle)

> Scope: owner authorization **“Fix PD-QA-009 + PD-QA-002”** only. All other
> Phase D findings (PD-QA-001, PD-QA-003…008, P4-10) remain open and are **not**
> fixed by this cycle. No commit, push, install or promotion was performed.
> Frozen bundles and engineering documents were not overwritten.

## PD-QA-009 — FIXED, LIVE VERIFIED (P1, Swift pipe deadlock)

**Root cause (proven in Phase D):** `PluginEcosystemClient.runCLI`
(`PluginModels.swift`) called `proc.waitUntilExit()` **before** reading the
stdout pipe. `plugins-summary` JSON is 69,774 bytes > the 64 KB pipe buffer,
so Python blocked writing while Swift blocked waiting — permanent deadlock.
Result in the UI: “0 plugins”, empty Discover/Installed, and one leaked
`nextgen_cli.py` child per Integrations visit (18 observed).

**Fix:**

- `PluginModels.swift` `runCLI` now drains **both** stdout and stderr to EOF
  on concurrent background queues *before* waiting (DispatchGroup merge, same
  pattern as the already-correct `NextGenClient.runRaw`), then waits and
  returns stdout only on exit status 0.
- Same-class bug fixed in `KaggleClient.run(_:timeout:)`: stdout is now
  drained before `waitUntilExit()`.

**Live evidence (new bundle `AI Studio 1.7.0-phaseD-fix1.app`, PID 98736):**

- Integrations header badge: **`10 plugins · 3 MCP`** (was `0 plugins · 3 MCP`).
- Discover tab populated (Web Reader & Fetch, Web Search, GitHub, Filesystem…,
  each VERIFIED_NATIVE v1.6.0 + RUNTIME READY + Uninstall).
  → `screenshots/FIX1_discover_populated.png`
- Installed tab populated (“Installed Plugins”, v1.6.0 rows, ENABLED).
  → `screenshots/FIX1_installed_populated.png`
- Zero `nextgen_cli.py` processes before, during and after the GUI run
  (the deadlock’s leak signature is gone).
- New native test **SWIFT-11** (200 KB child output drained without deadlock);
  bundle `--unit-tests`: **24/24 PASS**.

## PD-QA-002 — FIXED, LIVE VERIFIED VIA GATEWAY (P1, browser false-success)

**Root cause (proven in Phase D):** `BrowserSessionManager.navigate()` in
`browser_mcp.py` validated the URL (SSRF), then — whenever node/npx merely
*existed* — mutated the tab URL and returned `ok:true` “Dispatching to
configured Playwright MCP backend.” Nothing was ever launched;
`interact()` echoed `ok:true` the same way. The gateway faithfully
propagated the lie.

**Fix:** `navigate()` and `interact()` no longer fake success. They return
`{ok:false, code:"BROWSER_ENGINE_NOT_WIRED", status:"FAILED"}` with the exact
command that really works (`npx -y @playwright/mcp@latest --headless`) and do
**not** mutate tab state. SSRF validation still runs first; the
`BROWSER_RUNTIME_BLOCKED` branch (no node/npx) is unchanged.

**Live evidence (isolated DB copy `/tmp/pdqa/dbfresh/studio.db`, gateway
`execute_tool`, plugin installed + `browser_navigation` = allow_plugin):**

- navigate `https://example.com/` → `ok:false, code:BROWSER_ENGINE_NOT_WIRED`,
  tab URL still `about:blank` (unmutated).
- navigate `http://127.0.0.1/admin` → `ok:false, code:SSRF_BLOCKED_IP`
  (SSRF still enforced before the honest failure).
- ABC suite extended with **A5b** asserting both behaviours: **19/19 PASS**.

**Honesty note:** the real Playwright engine remains the official MCP server
(`playwright-browser-official` via MCPHub), which was verified live in Phase D
Stage A. This fix makes the in-app `studio-browser` manager stop *claiming*
navigation it never performed; it does not attach a live engine to that
manager. (A first probe attempt returned `SESSION_NOT_FOUND` because the probe
imported `browser_mcp` under a second module name — a harness artifact, not an
app defect; re-run through the gateway’s own module instance gave the results
above.)

## New bundle

- `native/AIStudio/build/AI Studio 1.7.0-phaseD-fix1.app`
- Executable SHA-256 `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538`,
  Mach-O arm64, `codesign --verify --deep --strict` rc=0, plist v1.7.0.
- Assembled manually from `swift build -c release --arch arm64` output +
  frozen bundle resources; `Packaging/build_app.sh` was **not** run (its
  `Packaging/Info.plist` still says 1.5.35 and would delete the frozen
  1.5.35 bundle). Launch was path-identified (`open -a <path>`, PID 98736);
  termination was exact-PID `kill -TERM 98736` — never a name-based quit
  (Phase D Stage E incident lesson).
- Bundle `--unit-tests` re-run fresh this cycle: **24/24 PASS** (exit 0).

## Regression sweep (fresh this cycle)

| Suite | Result |
|---|---|
| test_phase_d_security_redteam | 10/10 |
| test_abc_plugin_agent_ecosystem | 19/19 (incl. new A5b) |
| test_mcp_phase3 | 20/20 |
| test_mcp_phase4 | 11/12 — sole failure **P4-10** (known env-hardcoded test, pre-existing) |
| test_mcp_connectivity | 12/12 |
| test_central_platform | 35 passed, 0 failed |
| test_nextgen_integrations | 30/30 |
| test_phase2_platform | 11 OK |
| test_production_recovery | 28 passed, 0 failed |
| test_qa_remediation | 13/13 |
| compute_scheduler_test | 31 checks across 23 tests OK |
| deep_regression_test | 16/16 |
| test_kaggle_gpu_pipeline | 11/11 |
| calc_cases (project python) | **41/41, failures []** |
| Swift `--unit-tests` (bundle) | 24/24 (incl. new SWIFT-11) |

Notes: `tests/calc_cases.py` under system `python3` reports 32/41 with nine
`ModuleNotFoundError` worker crashes — an interpreter mismatch in the harness
(the suite header says “Runs under environments/math”); under
`environments/math/bin/python` it is 41/41. Not a regression from this cycle.
Phase4 11/12 = P4-10 only, identical to the Phase D baseline (282/284 their
set). No other suite regressed.

## Database identity (post-run, read-only pragmas)

- Canonical `registry/studio.db`: `user_version=16`, `quick_check=ok`,
  46 tables WAL-aware, file SHA-256 prefix `9734a3411333…` — logically
  unchanged.
- Candidate `candidate/registry/studio.db`: `user_version=0`,
  `quick_check=ok`, 19 tables — logically unchanged (file hash churns with
  WAL checkpoints; logical identity is the correct check).
- Isolated copy used for all fix verification:
  `/tmp/pdqa/dbfresh/studio.db` (`quick_check=ok`, 46 tables,
  studio_plugins 10 rows / 10 installed / 10 enabled).

## Process state at close

- Fix1 (98736) terminated by exact-PID signal; gone.
- Orphan sweep: `nextgen_cli.py` = 0, `studio_mcp.py` = 0.
- Untouched: studio_api PID 1166 (`:17802`), LM Studio PID 4131 (`:1234`).
- Owner app `/Applications/AI Studio.app` remains **not running** (terminated
  in the Phase D Stage E incident); owner relaunch still pending — no action
  taken here.

## What this cycle did NOT do

- No fix for PD-QA-001/003/004/005/006/007/008 or P4-10.
- No commit, push, install to `/Applications`, or promotion of any bundle.
- No credentials entered or injected (Brave/GitHub remain owner-gated).
- Engineering Phase D documents and frozen bundles untouched; both 1.7.0
  frozen bundles remain byte-identical (`7e120237…`).

## Files changed by this cycle

- `native/AIStudio/Sources/AIStudio/Core/PluginModels.swift` — PD-QA-009 drain fix.
- `native/AIStudio/Sources/AIStudio/Core/KaggleClient.swift` — same-class drain reorder.
- `native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift` — SWIFT-11.
- `integrations/mcp/servers/browser_mcp.py` — PD-QA-002 honest failure.
- `tests/test_abc_plugin_agent_ecosystem.py` — A5b.
- New bundle dir `native/AIStudio/build/AI Studio 1.7.0-phaseD-fix1.app`.
- This addendum + 2 screenshots + `CLAUDE_FIX_SHA256SUMS.txt`.

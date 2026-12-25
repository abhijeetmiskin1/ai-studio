# AI STUDIO 1.7.0 — PHASE D INDEPENDENT QA REPORT (Claude Code Desktop)

Role: **strictly read-only independent reviewer** (Stage I). No application
source modified; no candidate rebuilt/promoted/installed; no commits.
Engineering (Gemini/Neon) Phase D outputs are treated as claims and
independently verified below. QA files are `CLAUDE_*` in
`reports/phase_d_acceptance/`; engineering files untouched.

## 1. Executive verdict

**ACCEPTED WITH CONDITIONS — NOT READY TO PROMOTE AS-IS.**

The platform core is real: native fetch is live with SSRF defenses,
qwen native tool-calling executes end-to-end with citations, the gateway
permission model enforces deny/allow/reapproval correctly, the security
red-team found no end-to-end bypass, and the regression suite is
essentially green (309/311 standalone). But two P1 defects ship in the
frozen candidate, plus a Brave credential blocker:

- **PD-QA-009 (P1)** — Plugins & Integrations UI deadlocks on open
  (`waitUntilExit` before pipe drain); catalogue permanently empty,
  2 leaked processes per visit. Live in both apps; 18 leaked children
  observed on owner's machine.
- **PD-QA-002 (P1)** — in-app `studio-browser` returns success for
  navigation it never performed. The real Playwright engine works when
  driven directly, but the app's browser tool lies.
- **Brave live search BLOCKED** — no credential configured (owner action).

## 2. Baseline (Stage 0)

- Git `main @ df112617da5d16e1fc96e7cad2eceb5709fe63aa`; 82 status entries
  (33 modified, 49 untracked) preserved; nothing committed by QA.
- 6 bundles in `native/AIStudio/build/`; both 1.7.0 executables SHA-256
  `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e`
  (byte-identical), Mach-O arm64, `codesign --verify --deep --strict` rc=0,
  CFBundle 1.7.0. Earlier bundles match engineering freeze values
  (`ae9511c4…`, `ed42a67f…`, `5841c785…`, `93e88a51…`).
- Runtimes: `/usr/bin/python3` 3.9.6 (app-spawned), homebrew python3.15,
  Node v23.9.0 + npm 10.9.2 at `~/Tools/node/…` (present here; engineering
  sandbox had none — environment difference, not a defect).

## 3. Test-total reconciliation (authoritative)

| Claim | QA verdict |
|---|---|
| 251/251 (Phase 4) | **Reproducible**: 232 Python + 19 Swift = 251 exactly |
| 161/161 (Phase A/B/C) | **Not traceable** — appears only in Phase D report; ABC matrix has 27 rows |
| 284/284 (Phase D, their 13 suites) | **282/284** independently measured (2 failures below) |
| Full standalone runnable set | **309/311** (+deep_regression 16, +kaggle 11, both pass) |

Failures: **P4-10** (test-env assumption, P3 test-only) and
**PD-QA-001 (P2)** central-platform audit-after-response race
(`studio_api.py:567-574` logs in `finally` after `send_json` flushes;
immediate follow-up query misses the row 5/6 runs; anti-spoofing itself
verified correct). Detail: `CLAUDE_TEST_RECONCILIATION.md`.

## 4. Database identity (resolved)

- Canonical `registry/studio.db`: SHA `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`,
  `user_version=16`, `integrity_check=ok`, **46 tables WAL-aware / 41 bare
  main-file** (delta = 6 FTS5 shadow tables + `sqlite_sequence` in the
  3.4 MB uncheckpointed `-wal`). Engineering “41” is the bare count; same
  healthy file. Post-run re-verification identical → QA did not mutate it.
- Candidate `candidate/registry/studio.db`: `user_version=0`, `ok`,
  19 tables, **no `studio_plugins` table**. Engineering hashes
  (`f90bce6d…` freeze vs `ca238b16…` their own RT-10) differ by
  checkpoint moment; logical identity stable. File-hash is the wrong tool
  for WAL DBs — use pragmas + row counts.
- `registry/compute.db`: uv0/ok/4. No mutation evidence anywhere
  (P4-11, RT-10 byte-checks passed in QA runs; Stage E post-run pragmas
  unchanged).

## 5. Search (A1) — BLOCKED (credential), honesty VERIFIED

`studio_plugin_credentials` = 0 rows; `BRAVE_API_KEY` unset. Live search
cannot run until owner adds a key via Connected Accounts. No-key path
VERIFIED: `MISSING_API_KEY`, `results:[]`, `isError:true`
(`web_search_mcp.py:106-115`); normalization code-verified (dedupe,
SSRF-filtered result URLs, provenance). **Never claimed as passed.**

## 6. Fetch (A2) — VERIFIED LIVE

`fetch_url("https://example.com/")` → ok, title/canonical/sha256,
content wrapped `<untrusted_external_content … DATA_ONLY…>`.
SSRF battery 10/10 with precise codes (`SSRF_BLOCKED_IP/HOST`,
`FORBIDDEN_SCHEME`, `SSRF_OBFUSCATED_IP`).

## 7. Playwright (A3) — engine VERIFIED, app wrapper FAILED (PD-QA-002, P1)

Official `@playwright/mcp@0.0.86` (pre-existing npx cache, no installs):
init 135 ms, 25 tools, navigate example.com → snapshot URL+title, clean
exit, no orphans. But in-app `studio-browser` (`browser_mcp.py:99-127`)
returns `ok:true` “Dispatching…” whenever node/npx merely exist on PATH —
proven by process-list invariance; SSRF check on navigate does work.
Gateway misattributes it to `playwright-browser-official`.

## 8. Plugin lifecycle (B1/B2) — VERIFIED isolated; GUI path FAILED via PD-QA-009

Isolated live lifecycle: install (all 19 categories default `denied`),
upgrade-with-new-permission → `needs_permission_reapproval` + force-disable,
`set_enabled` blocked (`PERMISSION_REAPPROVAL_REQUIRED`), rollback restores
manifest, uninstall soft-deletes preserving user data/permissions.
24 PASS / 1 FAIL. Manifest battery 9/10 — **PD-QA-004 (P2)**: no path
confinement (`python3 ../../etc/passwd`, absolute paths, arbitrary
executables validate ok; `_resolve_manifest_command` passes args verbatim).
GUI install/uninstall/reapproval: **cannot be exercised** — the catalogue
deadlocks (PD-QA-009), so Stage E GUI lifecycle is FAILED-by-blocker,
not passed.

## 9. Keychain (B3) — model VERIFIED by code; live save BLOCKED (owner secret)

SQLite stores only opaque refs (service `com.aistudio.plugins.credentials`,
account `plugin_id:env_key`); no secret column; cross-plugin denied
(`CROSS_PLUGIN_CREDENTIAL_DENIED`); errors secret-free. GUI Connected
Accounts renders honestly (NOT CONFIGURED ×3) with save form present.
**PD-QA-005 (P3)**: secrets passed as CLI argv to
`security add-generic-password -w` (`keychain.py:63-68`, visible in
same-user `ps`); `delete_credential` ignores CLI rc. Live save→restart→
retrieve NOT tested (requires owner credential — QA must not type secrets).

## 10. Permissions (B4) — enforcement VERIFIED (isolated/gateway)

5 levels × 19 categories enforced at Tool Gateway: denied →
`PERMISSION_DENIED`; `allow_once` without approval →
`APPROVAL_REQUIRED`; approved executes with redacted audit + provenance.
Self-grant blocked: `set_permission(updated_by∈{model,agent,plugin,web_content})`
→ `PRIVILEGE_ESCALATION_BLOCKED`. Disabled/reapproval-pending plugins
cannot execute. **PD-QA-003 (P3)**: `discover_tools` advertises hub tools
as `allow_once/enabled/available` regardless of approval state
(`gateway.py:451-465`) — execution still gated, advertisement misleading.

## 11. Model compatibility (C1/C2)

LM Studio `:1234` live; 12 models, all `not-loaded` (JIT-loads on demand).
`resolve_model_capabilities`: qwen3.8-9b-distill → native/8 ✔;
gemma-4-12b-it-heretic → json_compat/4; lfm3/mist-8b → json_compat/4.
- **Native VERIFIED LIVE**: real runtime+gateway — fetch intent →
  `fetch_url` only → native `tool_calls` → real fetch 185 ms → citation →
  grounded answer (4.25 s). Ordinary chat → zero tools ✔.
- **PD-QA-006 (P2)**: gemma compat FAILED live — model emits native
  `<|tool_call>call:fetch_url{…}<tool_call|>` despite JSON prompt;
  `parse_compat_tool_calls` (JSON-only, `runtime.py:53-82`) parses 0 →
  raw markup returned as answer, `executed:[]`, `citations:[]`.
  Honest failure (nothing fabricated), compat tier non-functional for
  this model.
- **PD-QA-007 (P3)**: unknown families default to json_compat/4 tools
  instead of safe_chat_fallback/0.
- Unavailable models never marked VERIFIED anywhere in QA. UI compat
  indicators: NOT VERIFIED visually (chat/model-picker not driven this
  session — honest gap).

## 12. Routing (C3) — VERIFIED

Ordinary chat → no tools; fetch intent → minimal single tool (no browser
launched for readable page); out-of-scope scripted call →
`TOOL_OUT_OF_SCOPE`, nothing executed.

## 13. Multi-step agent (C4/C5) — PARTIAL

Bounded lifecycle VERIFIED live+scripted: loop prevention (identical
repeat executed once → `loop_prevented`), dedupe by signature,
parallel only when all idempotent, citation provenance
(snippet→full-page upgrade), timeout/cancel covered in RT-09.
C5 workflows: **#1 live fetch+citation DONE**; web-research BLOCKED
(Brave key); workspace jailed-read via gateway covered indirectly
(fs tools in ABC suite + Stage F deny-path), single live jailed-read
workflow not separately driven — PARTIAL, stated honestly.

## 14. Security findings (Stage D + cross-stage)

Red-team (local fixtures only): 16/16 battery pass; **no SSRF bypass,
jail escape, injection breakout, or privilege escalation achieved
end-to-end**. URL validator 26/32 strict at `resolve_dns=False`;
fetch path compensates per-hop with `resolve_dns=True` (all gap forms
blocked, zero leak vs loopback marker secret; DNS-rebinding blocked).
Injection wrapping: close-tag breakout → exactly 1 literal closing tag;
60 KB bounded+truncated (D-SEC-001 effective ✔). FS jail traversal/
symlink escapes → `PATH_OUTSIDE_JAIL` ✔. SQLite DELETE →
`READONLY_SQL_VIOLATION` ✔. Terminal allowlist + metachar rejection ✔.

| ID | Sev | Finding | Status |
|---|---|---|---|
| PD-QA-001 | P2 | Audit-after-response race (activity queries miss fresh rows) | OPEN — fix cycle |
| PD-QA-002 | P1 | `studio-browser` paper-success navigate | OPEN — fix cycle |
| PD-QA-003 | P3 | `discover_tools` over-advertises hub tools | OPEN |
| PD-QA-004 | P2 | Manifest path confinement absent | OPEN |
| PD-QA-005 | P3 | Keychain secret via CLI argv (`ps`-visible) | OPEN |
| PD-QA-006 | P2 | Gemma compat parser mismatch (native format vs JSON-only) | OPEN |
| PD-QA-007 | P3 | Unknown-model default = tools-on instead of safe fallback | OPEN |
| PD-QA-008 | P3 | Validator accepts short-form loopback at `resolve_dns=False` (compensated in fetch) | OPEN |
| PD-QA-009 | P1 | **Plugins UI pipe deadlock** (`waitUntilExit` before drain) + process leaks | OPEN — fix cycle |

Plus: P4-10 test-only env assumption (P3, test) and engineering-report
inaccuracies (41-vs-46 explained by WAL; stale candidate hash; “161”
untraceable; 284 not reproducible as 284). Engineering D-SEC-001/002/003
hardening edits independently verified effective where exercised.

## 15. Performance (Stage F, QA-measured)

Catalogue 7.25 ms median (baseline 4.88), discovery 13.18 ms (8.90 —
different filter), routing 0.003 ms (identical), gateway
validate→authorize→audit 2.88 ms, stdio MCP init 100 ms cold-spawn.
No material regression. Detail: `CLAUDE_STAGE_F_FINDINGS.md`.

## 16. Regression matrix (Stage F)

309/311 standalone (see §3). Live `:17802` security probes 17/18
(1 failure = probe's stale `:17801` Host control; service allowlist
verified correct live: `:17802`→200, `:17801`/evil→421).
Mutating harnesses (`acceptance_api.py`, v3/v4 shells, `bench_suite.py`)
NOT run — owner-service/job-churn safety; honestly BLOCKED-BY-SAFETY,
never counted as passed. Swift `--unit-tests` 23/23 (phaseD bundle).

## 17. Bundle identity / checksums (Stage G)

Both 1.7.0 bundles byte-identical executables `7e120237…`, arm64,
codesign rc=0, v1.7.0 — the `1.7.0-phaseD-acceptance.app` already IS the
separate Stage G candidate; no rebuild performed or needed for identity.
**Not promotable as-is** due to PD-QA-002/009 (fix → rebuild → re-QA).
Earlier 4 bundles preserved untouched. Nothing installed to
`/Applications` by QA. Engineering `SHA256SUMS.txt` (11 entries,
repo-relative) verified OK from repo root; QA adds `CLAUDE_SHA256SUMS.txt`.

## 18. Screenshots / recordings index (Stage E)

`screenshots/`: `E0_launch_settings.png` (v1.7.0 confirmed),
`E1_discover_empty.png` (“No matching plugins…”), `E2_installed_empty.png`
(“No marketplace plugins installed yet”), `E3_mcp_servers.png` (3 servers,
CONNECTED/APPROVED + honest colab PROTOCOL ONLY),
`E4_connected_accounts.png` (NOT CONFIGURED ×3, duplicate Brave row),
`E5_still_connected_accounts.png` (tab-switch capture failure evidence).
No recordings claimed (none captured). Permissions/Activity/Developer
tabs: NOT VERIFIED visually (capture failed ×2; data path deadlocked in
any case) — stated, not papered over.

**QA incident:** candidate-quit `Cmd+Q` misfired onto owner's app
(shared “AIStudio” process name). Owner app 68198 terminated by QA;
its 16 leaked children + MCP servers died with it; `:17802`/LM Studio
unaffected; candidate 83867 left running. Full disclosure in
`CLAUDE_STAGE_E_FINDINGS.md`. Owner app relaunch is an owner action.

## 19. Claude QA verdict

**ACCEPTED WITH CONDITIONS.** Core platform claims that matter
(fetch+SSRF, gateway permissions, native tool-calling, red-team
resistance, test-suite substance) survived independent live testing.
Claims that did not: 284/284, “161”, plugins-UI functionality,
browser-wrapper success, gemma compat tier. Definition-of-Done gaps:
Brave live (owner), Keychain live save (owner), GUI plugin lifecycle
(blocked by PD-QA-009), mutating API harnesses (safety).

## 20. Remaining blockers (exact)

1. PD-QA-009 fix (drain pipe before `waitUntilExit`; coalesce refresh;
   surface load errors) → rebuild → re-verify badge `10 plugins`, zero
   leaked `nextgen_cli` children.
2. PD-QA-002 fix (spawn real Playwright or return honest NOT_IMPLEMENTED)
   → live navigate+screenshot retest.
3. PD-QA-001/004/006 fixes (audit ordering; manifest confinement;
   gemma-format parser) + PD-QA-003/005/007/008 hardening.
4. Owner: Brave API key → Connected Accounts → live search test.
5. Owner: relaunch `/Applications/AI Studio.app` (QA-terminated);
   approve cleanup of any residual hung children (none remain).
6. P4-10 test fix (environment-aware expectation) — test-only.

## 21. Exact owner actions (in order)

1. Relaunch AI Studio (`/Applications/AI Studio.app`) — QA terminated it
   by mistake at Stage E close (see §18). Your chats/session state in
   that window may need reopening; no DB corruption (canonical verified
   `9734a341…` uv16/ok post-incident).
2. Optionally quit the still-running candidate (build-dir 1.7.0,
   PID 83867) from its Dock icon — do NOT Cmd+Q by name while both apps
   run (shared process name caused the incident).
3. Add Brave key: Integrations → Connected Accounts → paste into
   “Save to Keychain” (never into chat/logs). Then ask QA to run live
   search test (incl. invalid-key/429 honesty checks).
4. Authorize fix cycle for PD-QA-009 + PD-QA-002 first (P1s), then
   PD-QA-001/004/006, then P3s. QA will re-run GUI acceptance + full
   regression on the new bundle; do not promote any 1.7.0 bundle until
   re-QA passes.
5. Decide candidate hygiene: keep `1.7.0-phaseD-acceptance.app`
   (byte-identical to reported candidate) as the frozen artefact;
   build fixes into a NEW bundle name.

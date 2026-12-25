# AI Studio 1.7.0 — Phase D Independent QA Handoff (Claude Code Desktop)

**Handoff Role:** Read-only independent QA verification by Claude Code Desktop.  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / Base Commit:** `main` @ `df11261` (uncommitted working tree; zero commits/pushes/installs)  
**Frozen Phase D Candidate:** `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app`  
- Executable SHA-256: `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e`  
- Architecture: `Mach-O 64-bit executable arm64`  
- Signature: Ad-hoc signed (`codesign --verify --deep --strict` valid)

---

## 1. What Changed in Phase D (Audit Focus)

Phase D focused on verification, discrepancy reconciliation, principal-level security red-teaming, and freezing a clean Phase D candidate. Only **3 targeted security hardening edits** were made to production code, plus 1 new red-team test suite:

1. `integrations/plugins/security.py` (**D-SEC-001**): Escaped closing/opening `<untrusted_external_content>` delimiter tags inside untrusted payloads and sanitized `source`/`content_type` attributes against quote/angle-bracket/whitespace injection.
2. `integrations/agent/runtime.py` (**D-SEC-002**): Removed `and selected_tools` from the `TOOL_OUT_OF_SCOPE` check so unsolicited tool calls emitted during ordinary chat (`selected_tools=[]`) are unconditionally blocked.
3. `integrations/plugins/registry.py` (**D-SEC-003**): Added `$`, `\n`, `\r`, `\x00` to `_DISALLOWED_META_CHARS` and blocked dangerous loader/runtime `env_keys` (`DYLD_*`, `LD_*`, `PATH`, `PYTHONPATH`, `PYTHONHOME`, `NODE_OPTIONS`, `HOME`, `SHELL`, `IFS`) in `validate_manifest`.
4. `tests/test_phase_d_security_redteam.py`: Added 10-check Stage D red-team & failure-injection suite (`RT-01..RT-10`).

---

## 2. Read-Only Independent Verification Commands

Run from `/Users/abhijeetmiskin/AppData/Ai studio`:

```bash
# 1. Verify Phase D evidence package integrity
shasum -a 256 -c reports/phase_d_acceptance/SHA256SUMS.txt

# 2. Verify frozen Phase D candidate signature & native Swift unit tests (23/23)
codesign --verify --deep --strict --verbose=2 "native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app"
"native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app/Contents/MacOS/AIStudio" --unit-tests

# 3. Run Phase D red-team suite (10/10) & Phase A+B+C suite (18/18)
/usr/bin/python3 tests/test_phase_d_security_redteam.py
/usr/bin/python3 tests/test_abc_plugin_agent_ecosystem.py

# 4. Run calculator suite with project math venv (41/41)
environments/math/bin/python tests/calc_cases.py

# 5. Verify canonical & candidate DBs untouched
shasum -a 256 registry/studio.db candidate/registry/studio.db
sqlite3 "file:registry/studio.db?mode=ro&immutable=1" "PRAGMA user_version; PRAGMA integrity_check; SELECT count(*) FROM sqlite_master WHERE type='table';"
```

Expected database checksums:
- `registry/studio.db`: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (`16`, `ok`, `41`)
- `candidate/registry/studio.db`: `f90bce6d294053cbc7c5454f6b7b3af712ab4fe7cf3015551095799ab29fd701` (`0`, `ok`, `19`)

---

## 3. Known Honest Blockers (Do Not Treat as Passed Without Live Desktop Run)

- Live Brave Search API (`BRAVE_API_KEY` + public HTTPS)
- Live public Web Fetch (outbound internet socket)
- Live Playwright Chromium (`node`/`npx` not installed in sandbox)
- Live LM Studio `:1234` local model E2E
- Live macOS GUI acceptance screenshots on `AI Studio 1.7.0-phaseD-acceptance.app`

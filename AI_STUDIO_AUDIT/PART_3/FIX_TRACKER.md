# AI Studio Part 3 — Fix Tracker

| ID | Severity | Component | Summary | Status | Regression Test |
|---|---|---|---|---|---|
| BUG-008 | P0 | `scripts/gateway.py` | Sanitize non-negative int JSON Schema constraints + retry without tools on 500 | **FIXED & VERIFIED** | `test_anthropic_compat.py` (`11j`) |
| BUG-009 | P1 | `scripts/gateway.py` | Fix `NameError: info` -> `(opt_info or [])` in `optimized_loaded_model_ids()` | **FIXED & VERIFIED** | `test_anthropic_compat.py` (`11k`) |
| BUG-010 | P0 | `scripts/job-worker` | Invoke `gateway.sanitize_openai_request_schemas()` before LM Studio `:1234` POST | **FIXED & VERIFIED** | Live `lfm3-1.7b` job `b9b8254bb03d` |
| BUG-011 | P1 | `scripts/job-worker` | Fix `jq` outer parentheses for system/developer coalescing + `.tmp` cleanup | **FIXED & VERIFIED** | `test_part3_remediations.py` |
| BUG-012 | P2 | `MCPToolBridge.swift` | Include `io.modelcontextprotocol/clientCapabilities` in 2026-07-28 `_meta` on all requests | **FIXED & VERIFIED** | Native Swift `SWIFT-20` (53/53) |
| BUG-013 | P1 | `scripts/studio_db.py`, `scripts/job-worker` | Atomic `BEGIN IMMEDIATE` `job-next --claim` + `CLAIMING` crash recovery | **FIXED & VERIFIED** | `test_part3_remediations.py` (8-proc race) |
| UX-001 | P3 | `ContentView.swift` | Expand `Help` footer hit target, selection highlight, `⌘?` shortcut | **FIXED & VERIFIED** | Debug + Release arm64 build PASS |
| PERF-001 | P1 | `candidate/registry/studio.db`, `scripts/studio_db.py` | DB compaction (`-81.7%`), `PRAGMA synchronous=NORMAL`, 4 composite indexes + `ANALYZE` | **FIXED & VERIFIED** | Measured BEFORE/AFTER benchmarks |
| PWR-001 | P1 | `scripts/job-worker` | Adaptive idle backoff (`0.2s -> 1.5s`, instant `0.2s` reset on work) | **FIXED & VERIFIED** | Measured `-85.3%` steady-state idle wakeups |

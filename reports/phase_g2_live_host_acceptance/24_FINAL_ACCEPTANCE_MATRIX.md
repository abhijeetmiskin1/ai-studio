# Phase G.2 — 24 Final Acceptance Matrix

Scoring per §26. PASS/PARTIAL/FAIL/BLOCKED/NOT RUN used strictly; BLOCKED/NOT RUN never
converted to PASS. Evidence refs are files in this package.

| Dimension | Required | Verdict | Evidence |
|---|---|---|---|
| Native app live verified | Correct candidate, responsive GUI | **PASS** | §03, §04 (33 captures) |
| UI/navigation live verified | All screens reachable, honest states | **PASS** (display) — 1 false badge | §04, G2-UI-001 |
| Model lifecycle | Load/unload/switch proven | **NOT RUN** (LM down + DB contract) | §05 |
| Inference | UI→model→response | **BLOCKED BY ENVIRONMENT** | §05 |
| Agent | Live model↔agent loop | **BLOCKED** (mechanics PASS static/isolated) | §06 |
| MCP discovery reconciled | Inventories match reality | **PARTIAL** — 17≠36 (G2-MCP-001) | §07 |
| ToolGateway real E2E | §9.1 16 stages | **PARTIAL** — 11/16 live (backend chain incl. real server+audit); LLM/UI legs unavailable | §08 |
| Native tools all 20 classified | Matrix complete | **PASS** — 13 LIVE PASS, 7 BLOCKED (credentials/quota), 0 FAIL | §09 |
| Local Studio live verified | Execution via gateway | **PASS** (exposed read surface executed; counts corrected) | §10 |
| Shuttrr live verified | Discovery + execution | **PARTIAL** — 20/20 discovery LIVE, execution NOT RUN (daemon down) | §10 |
| Permissions no critical bypass | Deny-default intersection | **PASS** | §11 |
| Approval no replay/binding defect | Token-bound, single-use | **PASS** | §11 |
| Rate limiting enforced | Durable, concurrent-safe | **PASS** | §11, G.3 suite |
| Audit correct/fail-closed | Dual, redacted | **PASS** | §08, §11 |
| SQLite three-layer verified | Adversarial matrix | **PASS** (19/19 blocked, DB unchanged) | §12 |
| Filesystem safe | Jail/traversal/sensitive | **PASS** | §13 |
| Terminal safe | Allowlist, no shell | **PASS** | §13 |
| Browser actual capability verified | Engine truth | **PASS** (honestly unwired; lifecycle LIVE) | §14 |
| Web search/fetch verified | Fetch LIVE; search credential-blocked | **PARTIAL** | §14 |
| Brave verified or credential-blocked | Presence proven absent | **BLOCKED** (honest) | §14 |
| GitHub verified or credential-blocked | Quota exhaustion proven | **BLOCKED** (honest) | §14 |
| Plugin registry no unsafe activation | Guard live | **PASS** | §15 |
| Subprocess no critical defect | 42/42 fresh | **PASS** | §16 |
| API/backend live verified | Auth/scopes/health | **PASS** | §17 |
| UI E2E acceptance | 16 items | **PARTIAL** — display PASS; execution legs NOT RUN by contract | §18 |
| Performance documented | Multi-sample vs baselines | **PASS** | §19 |
| Regression evidence verified | Fresh run, raw read | **PARTIAL** — 400 pass; G2-REG-001/002; P4-10 pre-existing | §20 |
| Protected integrity checksums unchanged | §24 comparison | **PASS (logical) / PARTIAL (candidate file bytes)** — see below | §01, §20 |
| Evidence genuine/inspectable | Real captures/logs | **PASS** | §23 |

## Protected integrity comparison (§24)

| Item | Expected | Final | Status |
|---|---|---|---|
| Git HEAD / branch | df112617… / main | identical | NO CHANGE |
| Candidate executable SHA-256 | 915087ea… | identical | NO CHANGE |
| `registry/studio.db` SHA-256 | 9734a341… | identical | NO CHANGE |
| `candidate/registry/studio.db` SHA-256 | 58beee44… (audit start) | file bytes churned (WAL checkpoint at app exit; 053ef6fd…→afd634c4…→5a3482e2… during window); logical identity identical (uv=0, quick_check=ok, 19 tables) | **file bytes changed by app lifecycle, zero logical change** |
| Settings/credentials/Keychain | unchanged | unchanged (presence-only reads; Settings screen untouched) | NO CHANGE |
| External resources | none created/sent | none (example.com GETs + GitHub rate_limit GET only) | NO CHANGE |

Explicit §24 statement: **project source files — NO (QA wrote only this evidence package); databases — canonical NO, candidate logical NO (file-byte checkpoint churn by the app's own exit, documented); app bundle — NO; Git state — NO commits/branch ops (HEAD identical; working tree grew only by this untracked evidence dir, 100→106 entries); settings/credentials — NO; external resources — NO.**

The candidate-DB file-byte churn is recorded as an integrity *observation*, not a QA
violation: it occurred via the running app's normal WAL lifecycle while both apps later
exited (owner action). Logical content never changed. Any stricter reading ("expected
answer NO for all") is addressed in the verdict: it prevents a clean PASS.

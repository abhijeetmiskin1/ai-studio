# Phase K — 16 Final Feature Acceptance Matrix (§16 Phase M)

Columns per §16. Machine-readable: `raw/acceptance_matrix_pk.csv`. Blocked items are never counted as passed.

| Feature | UI present | Source implemented | Backend connected | Live execution | Persistence | Security verified | Test evidence | Verdict (§6) | Defect ID |
|---|---|---|---|---|---|---|---|---|---|
| Native tools (fs/sqlite/terminal/github/fetch) | partial | yes | yes | prior isolated PASS | fixtures | gateway tokens | G/E suites + prior raw | VERIFIED AUTOMATED ONLY | — |
| Brave web/news search | yes | yes | key absent | no | n/a | honest error | prior raw | BLOCKED BY ENVIRONMENT | — |
| Native browser | yes | partial | yes | status PASS, navigate unwired | n/a | honest lifecycle | prior raw | PARTIALLY WORKING | — |
| local-studio legacy reads | yes | yes | yes | PASS (prior + spot 200) | API ledger | token-gated | fresh HTTP | VERIFIED LIVE | — |
| local-studio v1 ×6 | yes | yes | 404 | no | no | n/a | fresh HTTP 404 | BROKEN | PK-CAP-404 |
| local-studio writes ×2 | yes | yes | not attempted (safety) | no | candidate DB | n/a | none | OWNER ACTION REQUIRED | — |
| shuttrr / colab exec | yes | yes | discovery only | no | n/a | n/a | prior + fresh sync | BLOCKED BY ENVIRONMENT | — |
| Parallel search/fetch | no (UI) | yes | backend yes | prior keyless PASS | n/a | n/a | prior raw | PARTIALLY WORKING | — |
| Playwright (25) | no (approved 0) | yes | configured | 2/25 prior PASS | n/a | n/a | prior raw | PARTIALLY WORKING | — |
| DuckDuckGo | plugin only | yes | handshake FAIL | no | no | n/a | fresh `-32022` | BROKEN | PK-MCP-001 |
| Brave-official row | no | registry | no | no | registry | n/a | fresh rows | BROKEN | PK-REG-001 |
| Approval + rate-limit (gateway) | dialog unverified | yes | yes | suite PASS | durable | yes (suite) | G.3 11/11 fresh | VERIFIED AUTOMATED ONLY | — |
| Swift-path audit | yes (primary) | direct dispatch | stdio direct | yes | **in-memory only** | **no** | source + scratch=0 | BROKEN | PK-SEC-001 |
| Chat inference / vision / embeddings | yes | yes | LM OFF | no | job ledger | token-gated | `lms status` OFF | BLOCKED BY ENVIRONMENT | — |
| Model routing | yes | yes | 404 | no | no | n/a | fresh HTTP | BROKEN | PK-CAP-404 |
| Image / Video studios | yes | yes | on-demand claims | not clicked | historical artifacts | n/a | pk_37/39 | PRESENT BUT UNVERIFIED | — |
| TTS / STT / Music | yes | yes | engines off/stopped | not clicked | historical (music) | n/a | pk_25/27/28 | BLOCKED BY ENVIRONMENT | — |
| Audio Editor | yes | yes | binary present | not clicked | unproven | n/a | pk_29 | PRESENT BUT UNVERIFIED | — |
| 3D Studio | yes | yes | remote-GPU only | impossible local | n/a | n/a | pk_38 | BLOCKED BY ENVIRONMENT | — |
| Knowledge/RAG | yes | yes | :1234 OFF | not clicked | docs=1 canon | refusal rules claimed | pk_30 | BLOCKED BY ENVIRONMENT | — |
| Calculator | yes | yes | :17809 UP | prior UI PASS; PK presence only | stateless | token-gated | prior raw + pk_31 | PARTIALLY WORKING | — |
| Jobs UI | yes | yes | yes (list+detail 200) | reads; selection unverified | candidate ledger | token-gated | fresh HTTP + pk_09/10 | PARTIALLY WORKING | PK-UI-001/002 |
| Usage Analytics | yes | yes | yes | 43 proven candidate | usage_events | token-gated | fresh HTTP = screen | VERIFIED LIVE | — |
| Observability | yes | yes | scratch path | reads 0/0/0 | scratch otel | local-only default | env chain | PARTIALLY WORKING | PK-UI-006 |
| Overview / Performance / API Server (read surfaces) | yes | yes | yes | read-only consistent | n/a | n/a | pk_12/14/22 + lsof | VERIFIED LIVE | — |
| Compute / Developer / Eval / Dataset / Training / Experiments / Workflows | yes | yes/claimed | partial/off | not clicked/blocked | none/empty honest | n/a | pk_13/18/19/20/21/23 | PRESENT BUT UNVERIFIED (Developer: BLOCKED BY ENVIRONMENT) | — |
| Library / Downloads / Runtimes / Integrations / Model surfaces | yes | yes | yes (display) | not operated | candidate outputs / cache | n/a | pk_00–03/24/32/33 | PARTIALLY WORKING | PK-UI-003/004/007 |
| Security / Settings screens | yes | yes | display | edits forbidden | untouched | displayed values | pk_34/35 | PRESENT BUT UNVERIFIED | — |
| Recordings | — | — | — | none created | — | — | 0 files | NOT VERIFIED (no claim) | — |
| Help screen | footer | yes | — | not captured | — | — | — | PRESENT BUT UNVERIFIED | — |

## Summary counts (matrix rows, grouped)

- VERIFIED LIVE: 4 groups (local-studio legacy reads; Usage; Overview/Performance/API-Server read surfaces — counted as 3 rows above; plus Jobs backend reads subsumed in PARTIALLY) — row count: **5 rows** (legacy reads, Usage, Overview, Performance, API Server).
- VERIFIED AUTOMATED ONLY: **3 rows** (native tools, approval, rate-limit).
- PARTIALLY WORKING: **9 rows** (browser, Parallel, Playwright, Calculator, Jobs, Observability, Compute-group partially… see CSV for exact per-feature rows: 14 feature rows in CSV).
- PRESENT BUT UNVERIFIED: **9 rows**.
- BROKEN: **4 rows** (v1×6 counted as one feature row in CSV; DDG; Brave orphan; Swift audit) + routing row shares PK-CAP-404.
- BLOCKED BY ENVIRONMENT: **8 rows**.
- OWNER ACTION REQUIRED: **1 row** (local writes; also API restart under PK-CAP-404).
- NOT IMPLEMENTED: **0** (no claimed-but-absent capability found; Help is implemented, merely uncaptured).

Grouped-count prose is approximate by design; the CSV is the exact per-feature record (47 rows). No blocked row is counted as passed anywhere in this package.

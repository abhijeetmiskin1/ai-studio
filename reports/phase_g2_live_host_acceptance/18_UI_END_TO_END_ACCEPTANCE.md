# Phase G.2 — 18 UI End-to-End Acceptance

Classification of the §19 minimum 16-item UI path. The running candidate resolves to the
canonical DB (no env override — `03_HOST_READINESS.md`), so submit/execute steps through
the live UI are forbidden under §2. Backend legs proven on isolated copies are credited
to §08, never double-counted as UI passes.

| # | Item | UI leg | Backend leg | Overall |
|---|---|---|---|---|
| 1 | Open app | PASS — candidate running since Dec 10 21:51:38, responsive all audit | — | PASS |
| 2 | Select model | Display PASS (Chat selector shows ternary-bonsai-2.5-27b; Settings defaults valid IDs) | Runtime selection NOT RUN (LM down) | PARTIAL |
| 3 | Submit basic prompt | NOT RUN (would write canonical DB; no model anyway) | BLOCKED (LM Studio down) | BLOCKED |
| 4 | Receive response | NOT RUN | BLOCKED | BLOCKED |
| 5 | Tool-assisted request | NOT RUN | Gateway chain PASS (§08) | PARTIAL |
| 6 | Execute safe native tool via UI | NOT RUN | LIVE PASS via gateway (§09) | PARTIAL |
| 7 | Execute Local Studio tool via UI | NOT RUN | LIVE PASS via gateway (§08) | PARTIAL |
| 8 | Display tool result | NOT RUN | Result returned + audited | PARTIAL |
| 9 | Permission-required workflow (no execution pre-approval) | NOT RUN | PASS (APPROVAL_REQUIRED, zero dispatch — §11) | PARTIAL |
| 10 | Reject invalid tool call visibly | NOT RUN | PASS (error codes §08) | PARTIAL |
| 11 | Unavailable integration displayed correctly | **PASS** — Music STOPPED, ComfyUI OFFLINE, 3D BLOCKED, honest empty states; **except LM Studio UP falsehood (G2-UI-001)** | — | PARTIAL (one false UP) |
| 12 | Inspect audit record | Display PARTIAL (Security/Usage screens show ledgers; no per-tool audit viewer exercised) | PASS (dual tables verified §08/§11) | PARTIAL |
| 13 | Handle API/server error | NOT INDUCED (no artificial outages, §19) | Honest error codes PASS | NOT RUN (UI) |
| 14 | Cancel operation | NOT RUN (no operation started) | PASS (CANCELLED paths §11/§21) | PARTIAL |
| 15 | Recover from interruption | NOT INDUCED | Crash→PROTOCOL_ERROR + persistent-session recovery code-verified | NOT RUN (UI) |
| 16 | Navigation all screens | **PASS** — 32 sidebar destinations + Settings-last proof (§04) | — | PASS |

**Summary:** UI display/navigation honesty is strong; every execution leg through the
running candidate is NOT RUN by the read-only contract (proven DB-write risk), with the
identical backend chain proven live on isolated copies. No item was upgraded on backend
evidence alone.

Residual risk: if the owner later runs the candidate with `STUDIO_REGISTRY_DB` pointed
at a scratch DB, items 3–10/12–15 become executable and should be re-run before any
PASS-grade verdict.

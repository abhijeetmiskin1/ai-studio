# AI Studio Production API — Independent Owner-Mac Acceptance

- **Evidence dir**: `docs/qa/owner-mac-independent-acceptance-20261210-122011/` (this run; Gemini package `ai-studio-production-recovery-20261210-120000/` untouched)
- **Run window**: 2026-12-10 12:20–12:33 IST (06:50–07:03Z)
- **AI Studio**: `main` @ `df11261` + dirty tree (67 entries at start; Gemini's uncommitted production-recovery fixes present). **Zero source edits by QA.**
- **Vantage**: `main` @ `1e9ac06` + dirty tree (89 at start). **Read-only** throughout.
- **Production endpoint**: `http://127.0.0.1:17801` (candidate `:17802` never substituted)

## Verdicts

- **AI Studio: `PASS — PRODUCTION API INDEPENDENTLY ACCEPTED`** (see caveats in `INDEPENDENT_REVIEW.md`: adapter-chat under memory pressure, below)
- **Vantage Gate 3: `BLOCKED — GATE 3 INCOMPLETE`** (adapter chat could not complete within Vantage's 60s budget while the server queue was memory-bound; vision + discover PASS through the adapter; direct-API chat/vision PASS)
- **Overall Vantage release: `VANTAGE RELEASE QUALIFICATION PENDING`** — original `RELEASE CANDIDATE NOT QUALIFIED` retained; Gate 9 (owner speech) still outstanding, OQA-01…04 unchanged

## Results matrix

| Area | Result | Evidence |
|---|---|---|
| Gemini implementation review (PROD-001…006) | **PASS** | `SOURCE_REVIEW.md`, `ROOT_CAUSE_VERIFICATION.md` |
| Production startup (`./scripts/ai-studio`) | **PASS** | `PRODUCTION_STARTUP.md` — PID 21202 (then 28686/29307/29635/30547 across lifecycle), loopback-only |
| Process identity | **PASS** | `PROCESS_IDENTITY.md` — exactly one `studio_api.py` on `127.0.0.1:17801`; candidate `:17802/:17809/:17810` undisturbed |
| Status/capabilities/models | **PASS** | `API_ACCEPTANCE.md` — unauth 401; auth 200s; `worker:true`; 12 models; chat+vision capabilities |
| Real chat (direct API) | **PASS** | `CHAT_ACCEPTANCE.md` — job `39f1bb143684`, `AI_STUDIO_PRODUCTION_CHAT_OK`, model `qwen3.8-9b-distill`, ~5s |
| Vision fixture 1 (`vision_01_ui_card.png`) | **PASS** | `VISION_ACCEPTANCE.md` — job `4d07c45102ac`, grounded description, hash unchanged |
| Vision fixture 2 (`vision_02_chart.png`) | **PASS** | `VISION_ACCEPTANCE.md` — job `616deac5eb35`, grounded description, hash unchanged |
| Vantage adapter chat | **BLOCKED** | `VANTAGE_GATE3_RESULT.md` — 3 attempts TIMEOUT at Vantage's hard 60s cap while server jobs sat `WAITING_FOR_MEMORY` (admission 2,582MB < 7,237MB+margin); identical direct chat completed earlier at 06:52Z before models loaded |
| Vantage adapter vision (both fixtures) | **PASS** | `VANTAGE_GATE3_RESULT.md` — SUCCEEDED 3.1s / 3.9s, correct model + grounded text |
| Vantage adapter discover | **PASS** | native `/api` protocol negotiated, AVAILABLE, 0.12s |
| Lifecycle (dup-start, restart, stop, stale PID, port conflict) | **PASS** | `LIFECYCLE_ACCEPTANCE.md` |
| Security / data integrity | **PASS** (1 note) | `SECURITY_REVIEW.md` — negatives rejected; loopback-only; no fixture copies; temp request files cleaned; prod/candidate DBs separate |
| Regression tests (independent rerun) | **PASS** | `REGRESSION_TESTS.md` — 28+35+13 = **76/76**, exit 0 (Python 3.15.2) |
| Overall Vantage release | **PENDING** | Gate 9 owner speech + Gate 3 adapter-chat completion still required |

## Key live proof (primary success criterion)

Real inference through `127.0.0.1:17801`: chat job `39f1bb143684` →
`AI_STUDIO_PRODUCTION_CHAT_OK`; vision jobs `4d07c45102ac` / `616deac5eb35` →
semantically grounded descriptions of both original fixtures
(`gemma-4-12b-it-heretic`). Fixture SHA-256 before/after identical
(`d4ddb7da…c6e6`, `71eb1f03…056ab`).

## Defects filed (see `DEFECTS.md`)

- **ASH-01** (P2, AI Studio): chat admission starvation — after vision models load, chat estimates (7,237MB) exceed the shrunken admission window and queue indefinitely with backoff; combined with Vantage's 60s cap this breaks adapter chat under load. Server behaves as designed (memory-safe), but liveness needs owner policy (unload/reserve) or estimate tuning.
- **VQA3-01** (P3, Vantage): auto protocol fallback only triggers on `"HTTP 404"`; the legacy path returns 403 against native-only servers, so `protocol="auto"` chat/vision reject instead of negotiating native. `discover()` negotiates correctly; production should pin/negotiate `studio_api`.
- **VQA3-02** (P3, Vantage): interop budget hard-clamped to 60s (`_base.py:190`) — any queued job >60s surfaces as TIMEOUT/`outcome_unknown` (honest, but brittle for queued local inference).

No P0/P1. No source modified by QA in either repo.

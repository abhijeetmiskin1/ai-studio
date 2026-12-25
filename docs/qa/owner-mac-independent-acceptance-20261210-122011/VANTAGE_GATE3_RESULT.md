# Vantage Gate 3 Result — Through the Real Adapter

Raw: `logs/VANTAGE_CLIENT_RAW.txt`, `logs/VANTAGE_CLIENT_CHAT_VISION.txt`,
`logs/VANTAGE_CLIENT_NATIVE.txt`, `logs/VANTAGE_CLIENT_CHAT_RETRY.txt`,
`logs/VANTAGE_CLIENT_CHAT_FINAL.txt`.

Method: Vantage's own `jarvis.interop.ai_studio.AiStudioClient` against
`http://127.0.0.1:17801` with the production API token (in-harness only),
isolated QA profile (`JARVIS_HOME=/tmp/vantage-gate3-live-qa`,
`VANTAGE_RUNTIME_MODE=qa`). No Vantage source/config changed. No simplified
bypass: chat used `infer()`, vision used `vision()`.

## Discover — PASS
`discover()` → `AvailabilityState.AVAILABLE`, detail *"AI Studio is
reachable (native /api protocol)"*, 0.12s.

## Vision (both fixtures) — PASS (native protocol path)
- `vision_01` → **SUCCEEDED** 3.1s, model `gemma-4-12b-it-heretic`, text
  identical in substance to the direct-API result (approval popup).
- `vision_02` → **SUCCEEDED** 3.9s, model `gemma-4-12b-it-heretic`, text:
  latency bar chart, fast-4b 85ms / mid-9b 240ms / deep-27b 1420ms.
- Path: `AiStudioClient.vision → _vision_studio_api → _studio_post_job`
  (polls `job.status`, requires `ok:true`) — the exact contract PROD-004/005/006 fixed.

## Chat — BLOCKED (memory-bound queue vs 60s budget; not a contract failure)
Three native-protocol attempts (`infer`, budget argument 240s/60s):
all **TIMEOUT at 60.0s**, `outcome_unknown=True`, e.g. job `70b8efaf6613`.

Root cause (server-side, evidence-backed):
- The jobs were accepted and queued server-side, then held in
  `WAITING_FOR_MEMORY` (jobs `5a9cdcd44788`, `4de33d005b6e`, `70b8efaf6613`;
  attempts incrementing, `pid=None`).
- Worker events (direct discriminator job `b2a5ba531e20`): *"needs 7237MB +
  512MB margin; admission 3317MB → 2826MB → 2580MB"* — admission window
  shrank from 15,114MB (first direct chat, 06:52Z, **completed in ~5s with
  exact expected text**) to ~2.6GB after the 12B vision model loaded.
- Direct-API chat submitted at 07:00Z queued identically → not an adapter defect.
- Vantage's interop budget is hard-clamped to 60s (`jarvis/interop/_base.py:190`
  `min(value, 60.0)`) — by design; any queued job >60s surfaces TIMEOUT.
  The client behaved honestly (no retry, no false success, no fallback).

## Auto-protocol wart (VQA3-01)
With `protocol="auto"`, `infer()` first tries legacy `/vantage/v1/inference`;
the native-only server answers **403** ("refused the credential"), and the
fallback condition (`"HTTP 404" in detail`, `ai_studio.py:483`) doesn't fire,
so auto-mode chat REJECTED in 0.08s without trying native. `discover()`
negotiates native correctly, so production wiring that discovers first (or
pins `studio_api`) is unaffected; the auto fallback condition is simply
narrower than the server's refusal vocabulary.

## Gate 3 verdict

**`BLOCKED — GATE 3 INCOMPLETE`** per the mission's rule (PASS requires
actual Vantage compatibility incl. chat). What is proven: endpoint correct
(`17801`, never `17802`), discover PASS, both visions PASS through the
adapter, direct chat PASS, adapter chat contract-identical but
memory-starved at test time. To complete: free memory (unload a resident
LM Studio model or restart LM Studio) and re-run adapter chat once — no
code change needed on either side for that attempt.

## Addendum (Gate 3 only, in original Vantage package)

A dated addendum was appended to
`docs/qa/owner-mac-acceptance-20261210-100836/` as
`ADDENDUM4-20261210-ai-studio-recovery-gate3.md` (original verdict files
untouched). It records AI Studio HEAD `df11261`, Vantage HEAD `1e9ac06`,
process identity (final PID 30547), job IDs `39f1bb143684` /
`4d07c45102ac` / `616deac5eb35`, fixture before/after hashes, and this
BLOCKED status with the memory-admission explanation.

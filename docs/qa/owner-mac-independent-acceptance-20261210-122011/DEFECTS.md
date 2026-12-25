# Defects

## ASH-01 — Chat admission starvation under memory pressure (AI Studio, P2)

- **Component**: `scripts/job-worker` admission (`needs 7237MB + 512MB margin; admission …MB`)
- **Reproduction**: after vision jobs load `gemma-4-12b-it-heretic`, submit chat
  jobs; admission window ≈2.6GB < 7,749MB needed → jobs cycle
  `WAITING_FOR_MEMORY` with backoff (10s/20s/30s…) indefinitely while memory
  stays resident-heavy. Observed on jobs `5a9cdcd44788`, `4de33d005b6e`,
  `70b8efaf6613`, discriminator `b2a5ba531e20` (direct API).
- **Expected**: interactive chat either admitted, or the queue surfaces a
  clear actionable state (which models to unload / reserve freed).
- **Actual**: silent-ish queueing; callers with bounded budgets (Vantage 60s)
  time out as `outcome_unknown`. Safety-wise correct (no overcommit), but
  liveness for the primary chat path depends on manual memory hygiene.
- **Impact**: blocks Vantage Gate 3 adapter-chat completion under current
  machine state; owner-visible as "chat hangs then times out" after vision use.
- **Affected gate**: Vantage Gate 3 (chat leg); AI Studio production acceptance noted as caveat.
- **Recommended fix (Gemini/owner)**: policy, not heroics — e.g. (a) reserve a
  chat-sized admission floor by unloading the largest resident model when a
  chat job would otherwise starve, with an explicit event; or (b) shrink the
  chat `est_mb` to the resident model's true footprint when already loaded;
  or (c) surface `WAITING_FOR_MEMORY` + estimated wait in `/api/status` so
  clients can message the user. Smallest: (c) now, (b) next.
- **Status**: OPEN (documented; no fix attempted — first-pass rule)

## VQA3-01 — Auto-protocol fallback misses native server's 403 refusal (Vantage, P3)

- **Component**: `jarvis/interop/ai_studio.py:483` (`"HTTP 404" in detail`)
- **Reproduction**: `AiStudioClient(protocol="auto").infer(...)` against
  native-only `:17801` → legacy `/vantage/v1/inference` returns 403 →
  detail *"refused the credential (HTTP 403)"* → REJECTED in 0.08s, native
  path never tried. Same shape for `vision()` auto mode.
- **Expected**: on legacy-path refusal where native discovery succeeded,
  fall back to `studio_api` (as `discover()` already negotiates).
- **Impact**: low in production wiring that discovers/pins protocol; breaks
  naive auto-mode callers. Fail-closed (no silent success), hence P3.
- **Suggested fix**: widen fallback condition (403-with-native-available, or
  reuse discover()'s negotiated protocol instead of string-matching).
- **Status**: OPEN (QA-only run; Vantage untouched)

## VQA3-02 — Interop budget hard-clamp 60s vs queued local inference (Vantage, P3)

- **Component**: `jarvis/interop/_base.py:184-190` (`min(value, 60.0)`)
- **Reproduction**: adapter chat against a memory-queued server job →
  TIMEOUT at exactly 60.0s, `outcome_unknown=True` (jobs above).
- **Assessment**: honest semantics (never fabricates success) — the wart is
  product fit: local queued inference routinely exceeds 60s. Options:
  caller-visible larger cap for job-based providers, or surface "queued,
  still running — retry fetch by job id" instead of a dead-end timeout.
- **Status**: OPEN (design decision for Gemini/owner)

## Non-defect notes

- Oversized-image live probe returned the body-cap 400
  (`unsupported capability`) rather than the size guard's 400 — safe
  rejection, earlier pipeline stage; unit suite covers the size guard.
- Port-conflict first attempts invalidated by `TIME_WAIT` + no-reuse bind
  in the QA harness itself (see `LIFECYCLE_ACCEPTANCE.md`); final valid run PASS.
- QA poller v1 misread `job.state` nesting → false timeout; QA bug, fixed
  and re-verified. Production server was correct throughout.
- `studio_api.py` diff contains unclaimed additive surface (legacy handlers,
  asset bridge, audit logging) beyond the six fixes — reconcile in register.

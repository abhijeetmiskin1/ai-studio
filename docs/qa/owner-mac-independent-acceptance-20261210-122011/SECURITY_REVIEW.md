# Security & Data-Integrity Review

Raw: `logs/SECURITY_NEGATIVES.txt`, `logs/DATA_INTEGRITY.txt`.

## Network exposure — PASS
Production API binds `127.0.0.1:17801` only (`lsof`); no external interface.
Candidate (`:17802`) never routed-to or substituted. Unauthenticated
`/api/status` and job submit → **401**.

## Input validation (live negatives, safe small payloads) — PASS

| Case | Result |
|---|---|
| Invalid base64 (`!!!not-base64!!!`) | **400** `invalid base64 in image_b64` |
| Disallowed MIME (`image/svg+xml`) | **400** `unsupported vision mime_type` |
| Empty `image_b64` | **400** `must be non-empty base64 string` |
| Oversized body (>192KiB decoded; ~267KB b64) | **Rejected** — returned `400 unsupported capability` because the request-body cap (`MAX_BODY`) tripped before capability dispatch. Safe rejection; note the size-specific 400 path was not directly exercised live (unit suite covers the 1..196608 guard). Recorded precisely, not inflated. |
| Unauthenticated job submit | **401** `unauthorized` |

Path confinement for file-based vision inputs: code-verified
(`confine … "$OUTROOT"`, rc=22) and covered by the 28-check suite's negative
test (`/etc/passwd` rejected); live inline path never touches the filesystem.

## Process safety — PASS
Identity-verified lifecycle only; port-conflict refusal without killing
(live-proven); duplicate start idempotent; no unrelated process terminated
by QA or by the launcher during this run (only the launcher's own PIDs and
QA's own disposable listener).

## Database & output integrity — PASS
- Prod DB `registry/studio.db` and candidate DB remain separate files
  (1.3M vs 296K, distinct hashes); QA jobs wrote only normal job rows to prod.
- No fixture copies in `outputs/`; per-job `request.json` temp files cleaned
  (only `.log` remains); both fixture SHA-256 unchanged after all tests.
- Vantage production DB (`~/.jarvis-forge/jarvis.db`
  `6c4cbeae…`, Dec 8 20:31) untouched — Vantage was only exercised through an
  isolated QA profile (`/tmp/vantage-gate3-live-qa`).
- Historical evidence in both repos untouched (new timestamped dirs only).

## Provider behavior — PASS (with VQA3-01 note)
No silent fallback observed anywhere: when the adapter chat timed out, it
reported `TIMEOUT` + `outcome_unknown=True` and did not retry or substitute
`:17802`/LM Studio/Gemini. The one wrinkle is negotiation: `protocol="auto"`
chat rejects on the legacy path's 403 instead of falling back to native
(see `DEFECTS.md` VQA3-01) — a fail-closed wart, not a silent-substitution
risk.

# Phase G.2 — 00 Executive Verdict

**VERDICT: PARTIAL — CORE FUNCTIONALITY VERIFIED, ACCEPTANCE INCOMPLETE**
(§27 option 3 of 5)

Candidate: `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` (executable SHA-256
`915087ea…` = expected exactly; arm64; codesign-clean; bundle plist reports 1.5.35 —
explained freeze artefact, G2-BASE-001). Host: owner's unlocked desktop, 2026-12-11.
33 genuine GUI captures; backend chain executed live on isolated copies; nothing fixed.

## Why not PASS (§27 gate analysis)

PASS requires, among other things, simultaneous live proof of: model/inference workflow,
agent workflow, and the full model→gateway→hub→server→UI→audit path through the actual
product UI. Two legs were impossible without breaking the read-only contract or
manufacturing state:

1. **LM Studio was down** (proven: no process/listener) → model/agent live loops BLOCKED.
2. **The running candidate resolves to the canonical DB** (proven: no env override) →
   any UI submit risks protected-state writes → UI execution NOT RUN by contract.

The backend chain that a model *would* traverse was proven live end-to-end
(gateway→permission→hub→real candidate MCP server→real `:17802` result→dual audit,
§08), but §9 explicitly says that is not a substitute for the §9.1 path.
**"Do not approve if the critical ToolGateway E2E cannot be demonstrated"** — the full
16-stage demonstration could not be completed this audit. Hence PARTIAL, honestly.

## Why not FAIL / CONDITIONAL PASS-lite

- Zero fake successes found; zero critical security defects. Deny-default permissions,
  token-bound approvals, atomic rate limits, fail-closed audit, SQLite 3-layer,
  FS jail, terminal allowlist: **all live-proven** (§§11–13).
- 13/20 native tools LIVE PASS; 7 blocked solely by absent Brave key / exhausted
  GitHub anonymous quota (both proven environmental).
- Subprocess hardening re-verified 42/42 fresh on the exact binary (§16).
- Performance meets/beats G.1 baselines with multi-sample live evidence (§19).
- Three Medium defects found (none critical): G2-MCP-001 (36-claim false live;
  17 exposed), G2-UI-001 (LM Studio UP falsehood), G2-REG-001/002 (test-suite live-host
  crash + runner stamp design). Plus G2-SEC-001 review item and lows. Full register §22.

## Blocking items before any future PASS (in order)

1. Owner starts LM Studio (or another resident runtime) **and** runs the candidate with
   `STUDIO_REGISTRY_DB`/`AI_STUDIO_DB` pointed at a scratch DB → execute §19 items 3–10
   (real prompt, real tool call through UI, audit inspection) — closes the §9.1 gate.
2. Fix G2-MCP-001 claims + G.1 suite assert (G2-REG-001); correct catalogue counts.
3. Fix G2-UI-001 endpoint probing.
4. Fix runner stamp (G2-REG-002); decide `custom_handlers` guard (G2-SEC-001).
5. Owner supplies Brave key + GitHub token (Keychain) → retest §14 blocked tools.
6. Rebuild from corrected source plist (1.7.0/build 2) when promotion is authorized;
   frozen F.2 bundle stays untouched.

## Counts

Features/surfaces classified: GUI screens 32 PASS-display (+1 PARTIAL badge row);
native tools 13 PASS / 7 BLOCKED; security controls 6 PASS; API PASS; subprocess PASS;
performance PASS; regression PARTIAL (400 real passes). Critical defects: **0**.
High: G2-REG-001 (evidence trust). Medium: G2-MCP-001, G2-UI-001, G2-REG-002, G2-SEC-001.
Low/Info: G2-CAT-001, G2-MOD-001, G2-AGT-001, G2-BASE-001, P4-10, PD-QA-006/007 (pre-existing).

## Bottom line for Gemini + Neon

The G.1/G.3 engineering is real: the unified gateway works live against real servers,
security holds under adversarial probes, and honesty (no fake success) is systemic.
What remains is (a) live-model/UI-path completion under a safe DB posture, (b) four
Medium fixes, and (c) credential-gated retests. Do not promote on this evidence alone;
do not rebuild the gateway — it works. Details: §§01–24, register §22, matrix §24.

## Evidence-package provenance note

This directory also contains an earlier same-night set (files timestamped 00:29,
numbered 02–15, GUI `BLOCKED BY ENVIRONMENT` with `screencapture_rc=1` — a sandbox
session attempt). The canonical live-host set is 00, 01, 02_ARCHITECTURE_AND_FEATURE_INVENTORY,
03_HOST_READINESS, 04_NATIVE_APP_AND_UI, 05–24 (00:37–01:27, 33 screenshots).
The sandbox set was left untouched (QA does not delete others' evidence); the two
numberings collide on prefixes 02–15, so cite files by full name, not number alone.
`SHA256SUMS.txt` covers the whole directory (72 entries) as found.

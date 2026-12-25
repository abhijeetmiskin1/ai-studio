# Phase D — Independent QA Stage 0 Baseline (Claude Code Desktop)

Timestamp: 2026-12-10 18:11 IST (baseline run). Role: independent reviewer,
read-only per Stage I. Engineering team's Phase D docs already exist in
`docs/integrations/` and `reports/phase_d_acceptance/`; this QA verifies
their claims independently and records defects separately. Nothing here
overwrites engineering evidence.

## Git

- Branch: `main` @ `df112617da5d16e1fc96e7cad2eceb5709fe63aa`
- Status entries: 82 (33 modified tracked, 49 untracked) — working tree
  carries Phases 1–4 + A/B/C + D work uncommitted. Full list:
  `logs/git_status_stage0.txt`. No commits/pushes by QA.

## Bundles (native/AIStudio/build/)

| Bundle | Version | Executable SHA-256 (measured now) |
|---|---|---|
| AI Studio 1.5.35.app | 1.5.35 | ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc |
| AI Studio 1.5.35-phase3.app | 1.5.35 | ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5 |
| AI Studio 1.5.35-phase3qa.app | 1.5.35 | (QA test bundle, 5841c785… recorded earlier) |
| AI Studio 1.5.35-mcp-final.app | 1.5.35 | 93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4 (engineering baseline.txt) |
| AI Studio 1.7.0-agent-ecosystem.app | 1.7.0 | 7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e |
| AI Studio 1.7.0-phaseD-acceptance.app | 1.7.0 | 7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e (byte-identical binary to agent-ecosystem) |

- 1.7.0 executable: Mach-O arm64, codesign `--verify --deep --strict` rc=0.
- `.build/release/AIStudio` SHA-256 `1ffcce0e…` differs from both 1.7.0
  bundles — source tree moved after the 7e120237 freeze (expected;
  Stage G decides a fresh candidate).

## Databases (measured now, copies in /tmp/pdqa/dbcopy)

| Path | SHA-256 (file) | user_version | integrity | tables |
|---|---|---|---|---|
| registry/studio.db | 9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca | 16 | ok | **46** |
| candidate/registry/studio.db | ca238b16a1ff10344f652a477f5ecbe570dbc9d577b4e822c68034adb06dc69a | 0 | ok | 19 |
| registry/compute.db | 86894faca67634ec0b433be7801373b3907e6ceabed79dd6f8a269750fbf1e7d | 0 | ok | 4 |

Discrepancies vs engineering Phase D report (§1 table):
- Report claims canonical **41 tables**; measured **46**. Hash matches
  (`9734a341…`) — so the identical file is being counted differently, or
  the count in the report was taken with a different query (e.g. excluding
  some sqlite internal/autovacuum tables). To resolve in Stage 0.2.
- Report claims candidate DB hash `f90bce6d…`; measured `ca238b16…`
  (same 19 tables, v0, ok). Either the file changed after hashing, or a
  different file (copy vs original, WAL state) was hashed. Candidate DB
  has a 0-byte -wal now; WAL checkpoint state affects file hash. Resolve
  in Stage 0.2 — do NOT restore/replace anything.
- Canonical DB has a 3.4 MB live `-wal` (app services running); file hash
  alone is not a stable identity while WAL is uncheckpointed.

## Runtimes (measured now, real desktop)

- node v23.9.0 / npm 10.9.2 / npx at `~/Tools/node/node-v23.9.0-darwin-arm64/bin`
  (engineering sandbox reported NOT FOUND — environment difference, not a defect).
- `/usr/bin/python3` 3.9.6; `environments/math/bin/python` 3.15.2 (pint/sympy).
- candidate/environments: acestep, colab, kaggle, math, mcp (bin/cache/colab-mcp), nextgen, prism, rag, shuttrr, training.
- Browsers installed: Google Chrome, Brave Browser.
- LM Studio `127.0.0.1:1234` **live**: 12 models listed (holo2-4b,
  inkling-2-mini-uncensored, lfm3-1.7b, ternary-bonsai-2.5-27b,
  gemma-4-12b-it-heretic, qwen3.8-9b-distill, mist-8b,
  qwen3.8-9b-distill-uncensored-heretic, qwen3.8-27b-mlx,
  qwen3.8-27b-darrellbest-heretic-mlx-g64-affine, qwen3.5-9b-heretic,
  text-embedding-nomic-embed-text-v1.5). Loaded vs merely listed TBD (Stage C).
- Studio API `127.0.0.1:17802` **live**: `/healthz` `{"ok": true, "worker": true, "lock": "free"}`.
- BRAVE_API_KEY / GITHUB_TOKEN: presence TBD (Stage A; values never printed).

## Instruction files

Repo root has AGENTS.md, CLAUDE.md, GEMINI.md (Dec 10 12:47, engineering).
`docs/integrations/` holds Phase 3/4, A/B/C, and Phase D docs + matrices.

## Existing Phase D engineering evidence (verified, not modified)

`reports/phase_d_acceptance/`: SHA256SUMS.txt, baseline.txt,
candidate_freeze.txt, logs/git_status_stage0.txt, performance_compare.txt,
redteam_results.txt, test_reconciliation.txt. Note: SHA256SUMS.txt lists
repo-root-relative paths, so `shasum -c` from repo root failed on all 11
entries (QA3-007 pattern recurring) — to re-verify from repo root with
correct cwd. Their baseline.txt confirms the sandbox environment
(node NOT FOUND, LM/API unreachable, BRAVE_API_KEY unset) — hence their
BLOCKED classifications; this desktop can retest live.

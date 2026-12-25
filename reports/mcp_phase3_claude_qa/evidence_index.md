# Phase 3 Independent QA — Evidence Index

Deliverables in `reports/mcp_phase3_claude_qa/` (this directory):

| File | Contents |
|---|---|
| `CLAUDE_INDEPENDENT_QA_REPORT.md` | Full report: verdict ACCEPTED WITH CONDITIONS, §§1–11 (candidates, evidence, transport, DB isolation, protocol, calc, Swift, Colab, findings, conditions) |
| `findings.csv` | QA3-001..QA3-007 with severity, file:line, expected/actual, repro, evidence, root cause, correction, owner-action flag |
| `reproduction_commands.md` | Exact commands for every claim + owner-run GUI/Colab/Shuttrr steps |
| `evidence_index.md` | This file |
| `SHA256SUMS.txt` | Checksums of the four files above (verify from inside this directory) |

## Engineering evidence verified (not modified)

`reports/mcp_phase3_acceptance/` (6 files, `shasum -c` 6/6 OK from inside dir):

| File | QA disposition |
|---|---|
| `SHA256SUMS.txt` | Verifies in-dir; bare filenames fail from repo root (QA3-007) |
| `server_discovery.json` | Counts match inventory; 36/31 are unscoped supersets (QA3-002) |
| `tool_inventory.json` | Schemas present; same scoping caveat |
| `tool_execution_matrix.csv` | Identical to docs matrix; 55/56 PARTIAL; 2 mislabels (QA3-003); cli-ai-studio absent (QA3-002) |
| `mcphub_lifecycle.json` | Consistent with P3-13..P3-17; stress/timeout claims independently reproduced |
| `performance_metrics.json` | shuttrr_sync p95=160.0 contradicts report ≤145 ms (QA3-004) |
| `security_audit.json` | All flags independently confirmed (0600, absolute paths, `-I`, anti-spoof, colab controls) |

Docs reviewed: `docs/integrations/AI_STUDIO_MCP_PHASE3_ACCEPTANCE.md`,
`AI_STUDIO_MCP_PHASE3_TOOL_MATRIX.csv`, `AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`.
Test source reviewed: `tests/test_mcp_phase3.py` (P3-1..P3-20; P3-18 defect in QA3-001).

## Independent execution evidence (this QA, 2026-12-10)

| Probe | Result | Location |
|---|---|---|
| Candidate SHA-256 ×2 + codesign + arch | MATCH / rc0 / arm64 | Report §1 |
| Git HEAD/status | main @ df11261, 58 entries | Report §1 |
| Canonical DB pragmas (ro, before+after) | v16/ok/41 unchanged; candidate v0/ok/19 | Report §4 |
| Isolated discovery (tmp DB) | local 17/4/3, shuttrr 20/0/0, cli 12/4/3 | Report §5 |
| Live `:17802` approved read-only calls | ok; scope-denial; mutation-replay conflict | Report §5 |
| Shuttrr `:8484` | not listening; clean offline tool_errors | Report §5 |
| Transport: 200 KB stderr flood | sync ok 207 ms | Report §3 |
| Transport: sleeper tools/call timeout | 1510 ms @1500 configured, 0 orphans | Report §3 |
| Calc system python | 32/41 (9 ModuleNotFoundError) | Report §6 |
| Calc math venv | 41/41 | Report §6 |
| Colab binary startup | binds ws://localhost here; pairing not done | Report §8 |
| Swift static lifecycle review | isRunning/stopAll correct; connect guard gap QA3-005 | Report §7 |

Scratch scripts (not deliverables): `/tmp/p3qa/discover.py`, `/tmp/p3qa/live.py`,
`/tmp/p3qa/live2.py`, `/tmp/p3qa/stress.py`, `/tmp/p3qa/srv/noisy.py` — recreatable
from `reproduction_commands.md`. **GUI acceptance EXECUTED 2026-12-10**
(owner-authorized, Report addendum 4): genuine screenshots under
`gui_evidence/` (11 files: integrations initial, disconnected,
reconnected, restarted, filled form, added, approved, error-connect,
remove dialog, remove cancelled, removed). Verifies QA3-005 (no duplicate
children on restart) and QA3-006 (Remove confirmation, Cancel preserves)
in the live UI; `Cmd+Q` left zero orphan MCP children; canonical DB
unchanged (16/ok/41).

No credentials, tokens, or private data appear in this package. The
candidate MCP token file was only `stat`-checked (mode 0600), never read.

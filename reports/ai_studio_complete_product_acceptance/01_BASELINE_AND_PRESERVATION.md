# Complete Product Acceptance — 01 Baseline and Preservation

Measured 2026-12-11 by independent QA. Supersedes G.2 baselines where noted; G.2
evidence (`reports/phase_g2_live_host_acceptance/`) preserved untouched.

## Repository / app baseline

| Item | Observed |
|---|---|
| HEAD / branch | `df112617da5d16e1fc96e7cad2eceb5709fe63aa` / `main` (unchanged) |
| Working tree | 108 entries (41 files changed vs HEAD, +4893/−716) — G.1/G.3 uncommitted work + this evidence |
| Running candidate | **NEW** `AI Studio 1.7.0.app` PID 85328 (started 10:37:34 today by owner), plist **1.7.0 / build 2**, ID `com.abhijeet.aistudio.native`, codesign OK, arm64, exe SHA-256 `f8b4242a…` |
| Frozen F.2 bundle | Untouched: exe `915087ea…` exact, plist 1.5.35/1 (G2-BASE-001 explained) |
| Children | 85329, 85330, 85331 (MCP stdio children) |
| DB posture | **`STUDIO_REGISTRY_DB=/tmp/aistudio_live_scratch.db` + `AI_STUDIO_DB` same** (owner-launched) — scratch copy uv16/27 tables/10 plugins. UI execution is therefore contract-safe this audit |
| Protected DBs | canonical `9734a341…` byte-identical; candidate logical uv0/ok/19 (file bytes churned by app-exit checkpoint in G.2 window, documented) |
| Ports | 17802/17809/17810 listening; **1234 OFF** (`lms status` = OFF; `lms ls` works: 12 models, 88.71 GB); 17817/8484/8001 none |

## Models available (`lms ls`, direct)

11 LLMs + 1 embedding: gemma-4-12b-it-heretic, holo2-4b, inkling-2-mini-uncensored,
lfm3-1.7b, mist-8b, qwen3.5-9b-heretic, qwen3.8-27b-darrellbest-heretic-mlx-g64-affine,
qwen3.8-27b-mlx, qwen3.8-9b-distill, qwen3.8-9b-distill-uncensored-heretic,
ternary-bonsai-2.5-27b, text-embedding-nomic-embed-text-v1.5. None loaded (server OFF).

## Cleanup inventory + manifest (Part 3)

Candidate groups classified before any deletion:

| Group | Class | Files | Disposition |
|---|---|---|---|
| `reports/screenshots/` (14M), `reports/native11/` (11M), `reports/native12/` (1.4M) | 1/2 Obsolete generated app screenshot caches (pre-G.2 tours) | 67 | **Manifested for deletion** (below) |
| `.playwright-mcp/` (4K, 1 page yml) | 1 Obsolete generated leftover | 1 | **Manifested for deletion** |
| `reports/phase_g1_mcp_gateway_remediation/`, `phase_g2_live_host_acceptance/` (82M), `phase_g3_security_remediation/`, `phase_d_acceptance/`, `mcp_phase3_claude_qa/`, all `claude_*` QA dirs | 3 Historical security evidence | — | **PRESERVED** (explicit instruction) |
| `reports/MODEL_REGISTRY.json`, `candidate/reports/`, evals/autonomous/mlflow/model-downloads | 4/5 Current/source-adjacent | — | PRESERVED |
| /tmp g2 probe scripts + tour captures (61 pngs, 147M) | 1 Obsolete scratch | 66 | Outside repo; left in /tmp (OS-managed), not deleted by QA |

Deletion manifest (exact paths, sizes, SHA-256 for all 68 files):
`manifests/cleanup_deletion_manifest.txt`.

**Deletion was NOT executed:** the permission layer denied the `rm -rf` command.
QA respected the denial — no files were deleted, none will be retried covertly.
The owner can execute the manifest directly, e.g.:

```bash
rm -rf "/Users/abhijeetmiskin/AppData/Ai studio/reports/screenshots" \
       "/Users/abhijeetmiskin/AppData/Ai studio/reports/native11" \
       "/Users/abhijeetmiskin/AppData/Ai studio/reports/native12" \
       "/Users/abhijeetmiskin/AppData/Ai studio/.playwright-mcp"
```

**Deleted by QA: nothing. Preserved: everything else, including all G.1/G.2/G.3 security evidence.**

## Protected assets confirmation

No source, DB, bundle, Keychain, credential, model, or settings file modified by QA.
All execution this audit targets the scratch DB or fresh temp DBs. Git: no
commit/push/reset/stash/branch operations.

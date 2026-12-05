# AI Studio 1.5 — Operational Compute Consolidation Report

Date: 2026-12-03
Baseline: 1.4.0 (`87812f39…`) → Candidate 1.5.0 build 1 (`65adbc55…`)

Classifications: `PASS_REAL`, `PASS_LOCAL`, `PASS_SIMULATED`, `BLOCKED_EXTERNAL`, `BLOCKED_AUTHORIZATION`, `BLOCKED_POLICY`, `FAIL`, `NOT_RUN`.

## 1. Original defects investigated and fixed

| Defect | Evidence | Class |
|---|---|---|
| Gateway hardwired to production root (streaming 401, usage to prod DB) | `scripts/gateway.py` now derives `AI_STUDIO_ROOT` | PASS_LOCAL |
| Load `parallel` silently dropped | `studio_api.py` honors `body["parallel"]` | PASS_LOCAL |
| Calc port wrong on candidate (17806 vs 17809) | `job-worker` uses `AI_STUDIO_CALC_PORT` | PASS_LOCAL |
| Health reported ready with dead worker | `ServiceManager.apiUp` requires `worker == true` | PASS_LOCAL |
| No Colab browser integration | Pinned official MCP + native client/UI | PASS_LOCAL |
| No typed remote workload engine | `remote_model_runner_v2.py` | PASS_LOCAL |
| Kaggle stale artifact / version / duplicate | Verified v1 history + result binding | PASS_REAL |

## 2. Remaining confirmed defects

| Defect | Class |
|---|---|
| Ten execution targets absent as identifiers; scheduler not wired into fabric | FAIL |
| No cross-provider dry-run endpoint | FAIL |
| Fabric state transitions non-atomic; reservations never expire; no restart recovery | FAIL |
| No Kaggle cancel/stop; remote runtimes not auto-released | FAIL |
| Training has no execution path; estimates are constants | FAIL |
| Video generation missing; music gated on external ACE-Step | FAIL |
| Full native GUI acceptance (Safari focus stealing) | FAIL |
| Colab account not authenticated | BLOCKED_EXTERNAL |
| Colab browser notebook not paired | BLOCKED_EXTERNAL |

## 3. Preserved Kaggle evidence

- CPU: `abhijeetmiskin1/ai-studio-cpu-real` v1, 4 vCPU, SHA-256 `641dc95e…`
- GPU: `abhijeetmiskin1/aistudiogpureal2` v1, COMPLETE, 2× Tesla T4, 15.64 GB each, CC 7.5, PyTorch 2.11.0+cu130, CUDA 13.0, challenge `c8291fe2…`, numerical true, artifact 847 B, SHA-256 `bc111ec0…`
- No resubmission.

## 4. Free Colab browser MCP status

`PASS_LOCAL` install, `BLOCKED_EXTERNAL` pairing.
- Official `googlecolab/colab-mcp`, tag **v1.0.2**, commit `b85ab6ec5206e06fdd289ff4ff3f9c4ee767b422`, installed isolated under `candidate/environments/mcp`.
- Installed package metadata reports `1.0.1` (upstream tag/version skew recorded, not hidden).
- Native `ColabMCPClient` (stdio JSON-RPC, dynamic `tools/list`, 60 s pairing) + “Browser Notebook (MCP)” workflow.
- Pairing token is never read, logged, or shown.

## 5. Colab CLI authentication status

`BLOCKED_EXTERNAL`. No unauthenticated command exists; OAuth code must be entered locally.

## 6. Real Colab computation evidence

`NOT_RUN` — no account, no paired notebook, no runtime.

## 7. Local model execution results

`PASS_LOCAL`. 22/22 self-test; sixteen models preserved; lifecycle audited (load/inference/stream/stop/cancel/unload/resident/usage/recovery implemented; gaps listed in §2).

## 8. Model Runner readiness

`PASS_LOCAL`. `remote_model_runner_v2.py`: runtime/format/quant compatibility, weight + KV-cache + overhead estimates, batch and multi-GPU planning, `PREPARED` manifest, SHA-256 artifact verification, basename-confined file access. No downloads, no execution.

## 9. Scheduler decisions

`FAIL`. Audit found the ten targets do not exist and `compute_scheduler.py` is not imported by `compute_fabric.py`; no reachable dry-run. Recorded, not concealed.

## 10. Training Studio readiness

`FAIL`. Manifest/dataset validation real; `mlx_lm.lora`/`evaluate` never invoked; progress/loss/cancel/checkpoint/adapter/eval/export/history absent.

## 11. Creative Studio readiness

`PASS_LOCAL` for text-to-image, image-to-image, STT, TTS, audio editing (real job-worker paths). `FAIL` for video (absent). Music real but requires external ACE-Step on :8001.

## 12. Native application acceptance

`PASS_LOCAL`. Packaged 1.5.0 launches, self-test 22/22, signed. Full screen-by-screen GUI acceptance `FAIL` (Safari focus stealing).

## 13. Security review

- No credential values read or logged; Colab config `0700`, files `0600`, log 0 secret matches.
- Mimosa blocked two unsafe writes (subprocess list execution, path traversal); both were redesigned, not bypassed.
- Runner uses validated basenames and directory-listed paths.
- MCP token stays inside the server.
- Candidate isolation and production preservation verified.

## 14. Dedicated subsystem tests

- Self-test: **22/22**
- Colab/Kaggle: **24/24**
- 1.5 acceptance (runner, MCP, isolation, release): **21/21**

## 15. Actual concurrent agent evidence

Three independent read-only workers ran concurrently with the lead:
- Local model lifecycle audit — 1,877,278 subagent tokens, 57 tool uses, 184 s
- Training/Creative audit — 475,135 tokens, 18 tool uses, 58 s
- Scheduler/job engine audit — 990,994 tokens, 35 tool uses, 87 s
All three completed before integration; findings are reflected in §1–§2.

## 16. Acceptance matrix

| Group | Gate | Class |
|---|---|---|
| K | Kaggle CPU/GPU evidence, version, history, no duplicate | PASS_REAL |
| C | MCP installed / paired / real compute | PASS_LOCAL / BLOCKED_EXTERNAL / NOT_RUN |
| C | CLI auth, free-only, secure credentials | BLOCKED_EXTERNAL / PASS_LOCAL |
| L | Local inventory, load, inference, stop, unload, admission | PASS_LOCAL |
| M | Runner compatibility, requirements, manifest, verify | PASS_LOCAL |
| T | Dataset validation, runtime, synthetic smoke | PASS_LOCAL (execution FAIL) |
| U | Packaged startup, compute, persistence, themes | PASS_LOCAL (full GUI FAIL) |
| S | Isolation, production, expenditure, integrity, rollback | PASS_LOCAL |

## 17. Source revision

Working tree at `/Users/abhijeetmiskin/AppData/Ai studio` (not a git repo). Changed: `gateway.py`, `studio_api.py`, `job-worker`, `ServiceManager.swift`, `ColabClient.swift`, `ColabComputeView.swift`, `ColabMCPClient.swift`, `ComputeFabricView.swift`, `remote_model_runner_v2.py`, `Info.plist`, tests.

## 18. Candidate version

AI Studio **1.5.0 build 1**.

## 19. Complete package integrity

- Mach-O SHA-256: `65adbc5541f5277c39fd975d4fba26a67b6ebbc575c3518cb61ca4bc75fd155c`
- Release archive `AI Studio 1.5.0.app.tar.gz` SHA-256: `915317e98b0550ec8be6ceebc5b2e91f6b3fe0bb9799481524e6d0efe8401a70`
- Bundle manifest: `candidate/artifacts/1.5.0/manifest.json` (5 files, per-file SHA-256)
- Signature: ad-hoc, `codesign --verify` valid.

## 20. Production preservation

`PASS_REAL`. `~/Applications/AI Studio.app` 1.2.1 build 6, SHA-256 `c79a30bd…`.

## 21. Rollback verification

`PASS_LOCAL`. `AI Studio 1.4.0.rollback.tar.gz` (contains 1.3.3 baseline `6c05b084…`) SHA-256 `da202bab7ea93953d2b330115dc2668f671503b0b0aa626fc7803a4c3e290b0a`.

## 22. Actual resource usage

Paid: **0**. Colab units: 0. Kaggle new jobs: 0. Downloads: 0. Candidate Mach-O: 15.3 MB.

## 23. Paid expenditure

**0**.

## 24. Minimal owner actions

1. Compute → Google Colab → **Connect in Terminal**: approve consent, paste code locally.
2. Compute → Google Colab → **Browser Notebook (MCP)**: Start Bridge, Pair Existing Notebook, Discover Tools, Run CPU Check.
3. Optionally select a free T4 in the notebook UI; the app will not allocate one.

## 25. Launch path

`/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.0.app`

## 26. How to use verified features

- **Chat/Models**: pick an installed model, load, stream; stop or unload from Models.
- **Compute**: Kaggle (CPU/GPU batch), Colab CLI (after auth), Colab Browser MCP (after pairing), Manual Notebook.
- **Artifacts/Usage**: verified results and measured usage only.
- **Training**: dataset validation and manifest today; execution pending.
- **Creative**: image, speech, audio editing via real local runtimes.
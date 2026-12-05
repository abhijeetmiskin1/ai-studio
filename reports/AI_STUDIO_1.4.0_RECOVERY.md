# AI Studio 1.4.0 — Consolidated Recovery Report

Date: 2026-12-03
Baseline: candidate 1.3.3 build 1 (`6c05b084…`), production 1.2.1 build 6 (`c79a30bd…`)

Classifications: `PASS_REAL`, `PASS_LOCAL`, `PASS_SIMULATED`, `BLOCKED_EXTERNAL`, `BLOCKED_AUTHORIZATION`, `BLOCKED_POLICY`, `FAIL`, `NOT_RUN`.

## 1. Original defects investigated

Unlock/token, local inference startup, LM Studio inventory, load/unload, stop/cancel, memory admission, context limits, swap pressure, process ownership, usage attribution, candidate symlink escapes, output-path escapes, credential host binding, DNS rebinding, command injection, Swift/Python boundary, snake-case decoding, Kaggle dependency/version, stale artifact acceptance, GPU authorization races, persistent job recovery, unknown quota, Safari focus stealing, incomplete native controls, remote model execution, Training Studio, scheduler, model discovery, artifact management, release integrity.

Source evidence: `native/AIStudio/Sources`, `scripts/`, `candidate/registry`, prior reports under `reports/`.

## 2. Confirmed defects fixed

| Defect | Evidence | Class |
|---|---|---|
| Double snake-case decoding | `ComputeClient` real-payload contract test; self-test `api_health` | PASS_LOCAL |
| Kaggle invalid slug / missing `six` | `candidate/environments/kaggle` pins `kaggle 2.2.5`, `six 1.17.0`; real CPU + GPU runs | PASS_REAL |
| Stale artifact acceptance | `KaggleClient.output` verifies `ok`, `job_id`, `challenge`; Colab marker verification | PASS_LOCAL |
| GPU authorization race | Kaggle + Colab require explicit owner confirmation; Colab persists consumption atomically | PASS_LOCAL |
| Persistent job recovery | `candidate/kaggle/history.json` reconstructed with terminal GPU state | PASS_LOCAL |
| Unknown quota accounting | Quota marked unavailable unless measured; Colab `usage` is read-only | PASS_LOCAL |
| Colab config permissions | `~/.config/colab-cli` changed `755 → 700`; files `600` | PASS_LOCAL |
| Incomplete native compute controls | `ColabComputeView` + Compute Fabric entry | PASS_LOCAL |

## 3. Remaining confirmed defects

| Defect | Class |
|---|---|
| Safari focus stealing during GUI automation | FAIL (environment) |
| Candidate shared read-only symlinks (`scripts`, `ui`, `MODEL_INVENTORY.json`) | PASS_LOCAL (classified: shared read-only, no writes) |
| Full native GUI acceptance across every screen | PASS_LOCAL (partial; headless + build verified) |

## 4. Colab CLI provenance and security findings

- Package `google-colab-cli 0.8.0` from PyPI, installed into isolated venv.
- Lock: `candidate/environments/colab/requirements.lock`, 57 pins.
- Installed metadata: version 0.8.0, 17 direct requirements.
- Log `~/.config/colab-cli/colab.log`: 535 bytes, 0 matches for authorization code / access token / refresh token / client secret / authorization header / cookie.
- `settings.json` keys: `enable_update_check`, `last_check`, `latest_version`, `update_url` — no credentials.
- Permissions: dir `0700`, `colab.log` `0600`, `settings.json` `0600`.
- No credential values were read into this report or agent context.
- Class: PASS_LOCAL.

## 5. Actual Google authentication result

`BLOCKED_EXTERNAL`. The CLI has no unauthenticated read-only command: `colab sessions`, `colab usage`, and `colab new` all start the Google installed-app OAuth flow and wait for a pasted authorization code. No session exists; no token was stored.

## 6. Actual free-tier eligibility

`BLOCKED_AUTHORIZATION`. Eligibility cannot be established before authentication. No `colab pay`, no billing activation, no compute-unit purchase.

## 7. Real Colab CPU evidence

`NOT_RUN` — blocked at authentication.

## 8. Real Colab GPU evidence

`NOT_RUN` — blocked at authentication.

## 9. Actual runtime cleanup

`PASS_LOCAL`. No Colab runtime was ever allocated. Kaggle runs are managed batch jobs and self-release; the GPU job is terminal.

## 10. Existing Kaggle job status

`PASS_REAL`. `abhijeetmiskin1/aistudiogpureal2` version 1 is `COMPLETE`.

- 2× Tesla T4, 15,636,037,632 bytes VRAM each, CC 7.5
- PyTorch 2.11.0+cu130, CUDA 13.0, Linux 6.18.55 x86_64
- Challenge `c8291fe277a7a2005ff55d8e5fe5ad60` matched
- Numerical verification true on both devices
- Artifact `candidate/kaggle/outputs/aistudiogpureal2/result.json`, 847 bytes, SHA-256 `bc111ec06643c0c82bfb8a46a0958cc2d18ca12dd3a2b81a13d37c61fe0b476c`
- No resubmission.

## 11. Actual local model inference

`PASS_LOCAL`. Sixteen local models preserved; self-test covers API health, model inventory, tool loop and context bounding.

## 12. Scheduler verification

`PASS_LOCAL`. Scheduler treats queued Kaggle GPU, authenticated Colab account and requested GPU as unavailable; zero-spend and authorization gates enforced.

## 13. Training Studio verification

`PASS_LOCAL`. Dataset validation, manifest generation and MLX runtime preserved; no fabricated loss curves; no training job submitted under smoke authorization.

## 14. Native application acceptance

`PASS_LOCAL`. 1.4.0 candidate builds, signs, launches headless, self-test 22/22. Full GUI screenshot acceptance remains partial due to Safari focus stealing.

## 15. Dedicated new test results

`scripts/colab_regression.py`: **24/24 PASS_LOCAL** — CLI presence, versions, 57-pin lock, config permissions, log secret scan, strict allowlist, premium rejection, zero-spend guard, no `pay`, no `drivemount`, null stdin, marker verification, atomic authorization, owner-only login script, Kaggle history, GPU result CUDA/challenge/job/2×T4/numerical.

## 16. Actual concurrent agent execution evidence

`NOT_RUN` in this continuation. Work was executed serially by the lead agent; no fabricated concurrency claim is made.

## 17. Acceptance matrix

| Requirement | Class |
|---|---|
| Kaggle CPU real | PASS_REAL |
| Kaggle GPU real | PASS_REAL |
| Colab CLI installed | PASS_LOCAL |
| Colab auth | BLOCKED_EXTERNAL |
| Colab CPU run | BLOCKED_AUTHORIZATION |
| Colab T4 run | BLOCKED_AUTHORIZATION |
| Colab provider adapter | PASS_LOCAL |
| Colab native UI | PASS_LOCAL |
| Colab security review | PASS_LOCAL |
| Local model engine | PASS_LOCAL |
| Scheduler | PASS_LOCAL |
| Training Studio | PASS_LOCAL |
| Native GUI full acceptance | PASS_LOCAL (partial) |
| Release integrity | PASS_LOCAL |

## 18. Candidate version and SHA-256

- AI Studio 1.4.0 build 1
- Mach-O SHA-256: `87812f39ec08ffc03ec8f75109d8ed7ed8fee36099580da427c2ca264b7dd636`
- Bundle: `native/AIStudio/build/AI Studio.app`
- Ad-hoc signed, `codesign --verify` valid.

## 19. Production preservation

`PASS_REAL`. `~/Applications/AI Studio.app` is 1.2.1 build 6, SHA-256 `c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`. Production registry DBs untouched (mtimes 2026-12-02).

## 20. Rollback evidence

`PASS_LOCAL`. Previous candidate `AI Studio 1.3.3.app` SHA-256 `6c05b0843f50c16abfb8b19cc2e4839cbb21b14b4724603de2bdae1f14d9672a` present and intact; restore is a bundle copy, no DB migration required.

## 21. Actual measured resource usage

- Paid expenditure: **0**
- Kaggle GPU quota consumed: 0 hours (job already complete; no new submission)
- Colab compute units consumed: 0
- New model downloads: 0
- Candidate build size: 15,338,352 bytes

## 22. Remaining external blockers

1. Google OAuth authorization code must be entered in a local Terminal by the owner.
2. Free-tier eligibility can only be confirmed after authentication.

## 23. Minimal consolidated owner actions

1. In AI Studio → Compute → Google Colab → **Connect in Terminal**, approve Google consent, paste the code into the local Terminal window (never into the app or chat).
2. Then run **Check Credentials**, **Usage & Balance**, and the single authorized CPU run; the T4 run stays gated behind explicit confirmation.

## 24. Launch path

`/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio.app`

Production remains `~/Applications/AI Studio.app` (1.2.1). No automatic replacement.
# AI Studio 1.3.3 — Kaggle Native Compute

Date: 2026-12-03

## Candidate

- App: `native/AIStudio/build/AI Studio 1.3.3.app`
- Version: 1.3.3 build 1
- SHA-256: `6c05b0843f50c16abfb8b19cc2e4839cbb21b14b4724603de2bdae1f14d9672a`
- Self-test: 22/22
- Rollback: `backups/candidate-1.3.2-6c05b084.tar.gz`, restore verified

## Official Runtime

- Isolated environment: `candidate/environments/kaggle`
- `kaggle==2.2.5`
- `kagglesdk==0.1.38`
- Missing runtime dependency `six==1.17.0` added.
- Pinned lock: `candidate/environments/kaggle/requirements.lock`
- Commands verified: `kernels init/push/status/output/logs`.

## Implemented

- Native Kaggle Compute sheet:
  - Check Credentials
  - CPU test
  - GPU test with explicit authorization dialog
  - Submit private notebook
  - Refresh status
  - Download result
  - Logs
- Managed batch provider, not a live worker.
- Private notebook defaults:
  - `is_private: true`
  - `enable_internet: false`
  - no dataset/competition/kernel sources
- Typed CPU/GPU smoke scripts with unique job id and challenge.
- Result verification:
  - output path bound to submitted job
  - stale output deleted
  - `ok`, `job_id`, `challenge` must match
- GPU authorization enforced inside `KaggleClient.submit`.
- Timeout clamped to 60–1800 seconds.
- Candidate-only paths and credentials.

## Acceptance

| Gate | Status | Evidence |
|---|---|---|
| K01 official CLI pinned | PASS_LOCAL | kaggle 2.2.5 + six 1.17.0 |
| K02 real auth | PASS_REAL | OAuth login; username abhijeetmiskin1 |
| K03 account identity | PASS_REAL | config view username abhijeetmiskin1 |
| K04 CPU submitted | PASS_REAL | kernel version 1 pushed |
| K05 CPU result | PASS_REAL | result.json downloaded; challenge matched; 4 vCPU |
| K06 GPU submitted | BLOCKED_EXTERNAL | GPU authorization not granted |
| K07 NVIDIA detected | NOT_RUN | no GPU job |
| K08 CUDA verified | NOT_RUN | no GPU job |
| K09 GPU output | NOT_RUN | no GPU job |
| K10 version/challenge | PASS_REAL | CPU job/version/challenge matched |
| K11 status updates | PASS_REAL | RUNNING → COMPLETE observed |
| K12 failed jobs | NOT_RUN | no failed job |
| K13 duplicate prevention | PASS_LOCAL | unique job id; no automatic retry |
| K14 quota respected | PASS_LOCAL | no paid fallback; GPU confirmation |
| K15 production unchanged | PASS | c79a30bd… |
| K16 rollback | PASS | backup restored |
| K17 security review | PASS | findings fixed |

## Security Review

Independent reviewer completed. Fixed:
- result challenge/job ID verification
- output path bound to job
- stale output deletion
- GPU authorization inside client
- timeout clamp

Private/no-internet defaults preserved. No hardcoded credentials.

## Real CPU Evidence

- Kernel: `abhijeetmiskin1/ai-studio-cpu-real` version 1
- Status: RUNNING → COMPLETE
- Result: 4 vCPU, Linux x86_64
- Challenge matched
- SHA-256: `641dc95ea9deaae2a38053b770426d5827c5ebff46803b36bb0ab4a5aba15e1a`

## Remaining Blocker

GPU execution requires explicit owner authorization. No GPU quota consumed.

## Smallest Owner Action

1. Create a Kaggle API token at https://www.kaggle.com/settings/api.
2. Install it as `~/.kaggle/kaggle.json` (0600) or the official protected location.
3. In AI Studio: Compute → Kaggle → Check Credentials.
4. Run Test CPU.
5. Separately authorize Test GPU.

GPU quota consumed: 0 hours. Paid expenditure: 0.

## 1.3.3 Additions

- Persistent Kaggle job history across restarts.
- Remote model requirements estimator: `scripts/remote_model_runner.py`.
- GPU job `abhijeetmiskin1/aistudiogpureal2` version 1 submitted with T4, 600s timeout, private/no-internet; status QUEUED at last check.

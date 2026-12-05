# AI Studio 1.3.1 — Remote Connectivity Campaign

Date: 2026-12-03

## Candidate

- App: `native/AIStudio/build/AI Studio 1.3.1.app`
- Version: 1.3.1 build 1
- SHA-256: `6c05b0843f50c16abfb8b19cc2e4839cbb21b14b4724603de2bdae1f14d9672a`
- Self-test: 22/22
- Rollback: `backups/candidate-1.3.1-6c05b084.tar.gz`, restore verified

## Root Causes

1. No live transport. ModelScope notebook cannot reach Mac `127.0.0.1`; no official authenticated endpoint, relay, SSH, or port-forwarding path was available.
2. Previous “connection” was owner-imported registration, not a live socket.
3. No enrollment/authentication channel for a remote worker. Registration is imported locally and labelled `owner_imported`.
4. No live telemetry source. Resource values are imported snapshots.
5. ModelScope CPU instance was intentionally stopped. GPU was never started.
6. Candidate environments symlink could write shared training data; repaired by moving training venv into the candidate root and symlinking only read-only shared runtimes.
7. Compute workspace decoding failed earlier due double snake-case conversion; already fixed and regression-tested.

## Implemented

- Shared CPU/GPU Connect Remote wizard.
- One generated setup cell with:
  - persistent path detection
  - worker version check `1.3.0`
  - self-update from embedded reviewed worker
  - instance identity hash
  - CPU/GPU capability detection
  - registration JSON generation
- Owner-imported registration endpoint with version, instance id and timestamps.
- Typed job cell generation: dataset, evaluation, resource discovery, GPU smoke.
- Registration persistence across restarts.
- Honest labels: owner-imported, imported snapshot, GPU requested/hardware unverified, hosted service.
- Managed compute lifecycle with health and pid file.
- Remote model inventory endpoint and native view.
- Candidate/production isolation preserved.

## Acceptance Matrix

| ID | Status | Evidence |
|---|---|---|
| R01 production unchanged | PASS | hash c79a30bd… |
| R02 filesystem isolation | PASS | candidate env real; shared math/rag/acestep read-only symlinks |
| R03 one-cell installation | PASS_LOCAL | setup cell self-writes worker |
| R04 setup idempotent | PASS_LOCAL | version marker prevents repeat |
| R05 worker authentication | BLOCKED_EXTERNAL | no live transport/enrollment |
| R06 invalid credentials rejected | PASS_LOCAL | compute API 401 |
| R07 real remote CPU identified | BLOCKED_EXTERNAL | owner-imported only |
| R08 real remote CPU computation | BLOCKED_EXTERNAL | instance stopped |
| R09 real remote GPU detected | NOT_RUN | GPU not started |
| R10 remote CUDA computation | NOT_RUN | GPU not started |
| R11 GPU result received | NOT_RUN | depends R10 |
| R12 live telemetry | BLOCKED_EXTERNAL | snapshots only |
| R13 restart persistence | PASS_LOCAL | node registration persists |
| R14 worker restart/reconnect | BLOCKED_EXTERNAL | manual only |
| R15 changed instance detection | PASS_LOCAL | instance_id recorded |
| R16 stale connection | PASS_LOCAL | imported/stale labels |
| R17 remote cancellation | BLOCKED_EXTERNAL | no live transport |
| R18 duplicate job handling | PASS_LOCAL | transfer duplicate rejection |
| R19 disconnect during execution | NOT_RUN | no live transport |
| R20 version mismatch | PASS_LOCAL | worker version displayed |
| R21 update integrity | PASS_LOCAL | embedded reviewed worker; no remote download |
| R22 credential revocation | PASS_LOCAL | candidate MCP revocation 401 |
| R23 native controls | PASS_LOCAL | GUI screenshots |
| R24 rollback | PASS | backup restored |
| R25 no charges | PASS | 0 hours, 0 spend |
| R26 no model downloads | PASS | none |
| R27 independent review | PASS | reviewer completed; SEC-001/002/003 fixed |

## Security Review

- SEC-001 credential host binding fixed.
- SEC-002 mixed-address SSRF rejection fixed.
- SEC-003 candidate output path fixed.
- SEC-004 GPU size capped and job timeout added.
- SEC-005 prompt moved to 0600 file.
- SEC-006 unique token file.
- SEC-008 candidate-only compute start gate.

## Actual CPU/GPU Results

- CPU registration was imported and verified locally.
- No remote CPU computation was submitted through a live worker.
- No GPU was started or detected.
- No CUDA computation was executed.
- GPU quota consumed: 0 hours.

## Smallest Owner Action

For CPU:
1. Start ModelScope CPU notebook.
2. Compute → Connect Remote → ModelScope CPU.
3. Copy setup cell, run it.
4. Import registration JSON.
5. Copy job cell, run it, import result.

For GPU:
1. Explicitly authorize a GPU session and budget.
2. Start ModelScope GPU.
3. Run the same wizard with ModelScope GPU.
4. Run the generated GPU smoke cell.
5. Import and verify the result.

## Honest Limitation

This candidate is connection-ready but not live-remote-verified. Manual notebook exchange is the supported transport. No public tunnel, SSH workaround, or fabricated live status is used.
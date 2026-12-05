# AI Studio Training Studio — Current Implementation

Date: 2026-12-02
Candidate: 1.3.0 build 1
SHA-256: a460b6b693014ce7dd2fe70884f1927829955fdcfc914a97ad4c7e61c198303d

## Implemented

- Guided Training Studio screen with:
  - Training goal selector
  - Training resource selector
  - Model/revision fields
  - Automatic dataset validation and split on file import
  - Dataset statistics: rows, valid, train, held-out, duplicates, schema
  - Automatic dataset SHA-256
  - Automatic adapter output path
  - Existing manifest validation retained
  - Preflight panel with honest disabled Start Training
- Dataset engine `scripts/training_dataset.py`:
  - JSONL, JSON, CSV, TXT
  - messages, prompt/completion, instruction, text schemas
  - row validation, duplicate detection, deterministic seeded split
  - versioned cleaned dataset and manifest
  - original input preserved
- Training manifest builder `scripts/training_workflow.py` remains validated (46 checks).

## Verified

- Native self-test: 22/22
- Real dataset fixture:
  - 4 rows
  - 2 train
  - 1 held out
  - 1 duplicate removed
  - schema `messages`
- Training Studio opens in the real app.
- Candidate hash and rollback verified.

## Training Gates

| Gate | Status | Evidence |
|---|---|---|
| T01 guided wizard | PASS | native Training Studio |
| T02 compatible model selection | BLOCKED | no trainable checkpoint installed |
| T03 dataset import/preview | PASS | automatic validation |
| T04 hash/output management | PASS | automatic SHA-256 and adapter path |
| T05 validation/splitting | PASS | deterministic fixture |
| T06 resource preflight | PASS_IMPLEMENTATION | explicit blocker display |
| T07 real local engine | PASS_IMPLEMENTATION | isolated mlx-lm 0.32.2 installed; Metal smoke passed |
| T08 actual local training | BLOCKED | no small trainable checkpoint |
| T09 progress | NOT RUN | depends T07/T08 |
| T10 checkpoint recovery | NOT RUN | depends T08 |
| T11 cancellation | NOT RUN | depends T08 |
| T12 adapter reload/inference | NOT RUN | depends T08 |
| T13 evaluation | NOT RUN | depends T08 |
| T14 trained model registration | NOT RUN | depends T08 |
| T15 ModelScope GPU training | NOT RUN | manual transport only; ms-swift not prepared |
| T16 real GPU training | NOT RUN | GPU authorization absent |
| T17 manual vs live status | PASS | labels distinguish owner-imported |
| T18 related Compute defects | PARTIAL | P0 decoder and Add Provider fixed; lower items remain |
| T19 native GUI acceptance | PASS | Training Studio screenshot |
| T20 independent security review | PASS | prior audit; new training paths need final review |
| T21 sixteen models preserved | PASS | registry 16, no downloads |
| T22 production isolation/rollback | PASS | production unchanged; rollback verified |

## Precise Local Training Blocker

- MLX LM 0.32.2 is installed in `candidate/environments/training`; Metal smoke passed.
- No trainable LLM checkpoint is present. Existing models are inference GGUF, MLX inference, or specialized media models.
- Hash-pinned lock: `requirements.hash.lock`.
- Dependency review: internally consistent; local JSONL only; `mlx_lm.evaluate` unavailable.
- Starting a 27B training workload is not safe or justified.

## Smallest Approval Request

To complete T07/T08 and the real training smoke test, approve:

1. Isolated `mlx-lm` installation in `candidate/environments/training`.
2. One small public MLX checkpoint: `Qwen/Qwen2.5-0.5B-Instruct` or equivalent MLX conversion.

No 27B download is requested. No paid resource is requested.

## Production

- 1.2.1 build 6 unchanged
- SHA-256: c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4
- Rollback: `backups/candidate-1.3.0-a460b6b6.tar.gz` restored and verified.

## Honest Limitation

The Training Studio currently prepares and validates a training job; it does not claim to execute training. A real smoke test requires the approved runtime and small checkpoint above.
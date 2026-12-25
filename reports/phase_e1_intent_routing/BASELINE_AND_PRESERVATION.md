# Baseline & Preservation Verification

**Branch:** `main`
**HEAD:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)

## Preserved Artifacts (Byte-for-Byte Unchanged)

| Artifact | SHA-256 | Integrity / Status |
|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | Unchanged (`1,409,024` B, `user_version=16`, 41 tables) |
| `candidate/registry/studio.db` | `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` | Unchanged (`315,392` B, `user_version=0`, 19 tables) |
| `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app/Contents/MacOS/AIStudio` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` | Unchanged (`20,985,952` B, arm64) |
| `native/AIStudio/build/AI Studio 1.7.0-phaseD-fix1.app/Contents/MacOS/AIStudio` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` | Unchanged (byte-identical to Phase E `.app`) |
| `integrations/agent/gateway.py` | `4baaa681f9bf05b438746a07040e4f64405321ebd1c691d4dd58dced0f3f63cb` | Unchanged |
| `tests/calc_cases.py` | `5d03c9869317dd5bce842d5035c379aa281d3aa905a584cd5ab92c2266d03789` | Unchanged (`41/41` JSON output) |
| `reports/phase_e_mcp_architecture/SHA256SUMS.txt` | `d97fc1702dbd6909ffc116bfd04e82e1481e2381a277c820e324a9e98b993439` | `16/16 OK` verified |
| `reports/claude_phaseE_independent_acceptance/SHA256SUMS.txt` | `d91e59f233fae0605d737ddde22534d492a1ef3820b0cb3b7307d11e4969271d` | `17/17 OK` verified |

## Phase E.1 Modified & Added Files

| File | Action | Pre-E.1 SHA-256 | Post-E.1 SHA-256 |
|---|---|---|---|
| `integrations/agent/runtime.py` | Modified (`classify_intent_and_route`) | `83355280ac8380fe5bbe22b79ff7997c046ad40d0949fb2d0d5771568b651071` | `defed10c7de62f4c9d4f0a6fc3cc1e805b8be07adadf5f5bd0246fa344a3ea05` |
| `scripts/run_phase_e_regression.py` | Added (`QA-E-002` runner & parser) | N/A | `a1902878baf3fbda9d5e3642fa117e5a3b25082d36b6507a2e1698c885868bc2` |
| `tests/test_phase_e1_intent_routing.py` | Added (59-check E.1 suite) | N/A | `d80520c8c558e7ba1b42d9b2119c1bf6387d5ae23d52865cb3888711c` |

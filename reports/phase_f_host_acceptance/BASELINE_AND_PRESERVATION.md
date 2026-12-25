# Baseline & Preservation Verification

**Branch:** `main`
**HEAD:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261 Fix 3 UI defects caught in QA screenshot audit (hero blowout, Chat orb overlap, MLX runtime label)`)
**Verification-Only Compliance:** Zero source files, tests, configs, DBs, Keychain items, `/Applications`, `.app` bundles, or prior evidence reports were modified.

## Full SHA-256 Checksums — Databases & Prior Evidence Manifests

| Artifact | Full SHA-256 | Status |
|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | `VERIFIED` (unchanged) |
| `candidate/registry/studio.db` | `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` | `VERIFIED` (unchanged) |
| `reports/phase_e_mcp_architecture/SHA256SUMS.txt` | `16/16 OK` (`shasum -a 256 -c`) | `VERIFIED` |
| `reports/claude_phaseE_independent_acceptance/SHA256SUMS.txt` | `17/17 OK` (`shasum -a 256 -c`) | `VERIFIED` |
| `reports/phase_e1_intent_routing/SHA256SUMS.txt` | `14/14 OK` (`shasum -a 256 -c`) | `VERIFIED` |

## All `.app` Candidates Inventory (`native/AIStudio/build/*.app`)

| Bundle | Executable SHA-256 (`Contents/MacOS/AIStudio`) |
|---|---|
| `AI Studio 1.5.35.app` | `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc` |
| `AI Studio 1.5.35-phase3.app` | `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5` |
| `AI Studio 1.5.35-phase3qa.app` | `5841c785336057fb8e9a6c747677b48b6a14f102879bb270ec5dcd99b3d151e9` |
| `AI Studio 1.5.35-mcp-final.app` | `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4` |
| `AI Studio 1.7.0-agent-ecosystem.app` | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` |
| `AI Studio 1.7.0-phaseD-acceptance.app` | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` |
| `AI Studio 1.7.0-phaseD-fix1.app` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` |
| `AI Studio 1.7.0-phaseE-mcp-verified.app` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` |

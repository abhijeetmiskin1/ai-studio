# Phase F.2 Baseline & Preservation Verification

**Branch:** `main`
**Starting HEAD:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)

## Baseline vs. Post-F.2 Checksums

| Artifact | Pre-F.2 SHA-256 | Post-F.2 SHA-256 | Status |
|---|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | `UNCHANGED` |
| `candidate/registry/studio.db` | `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` | `a33cef215567dbcf1f8250621dc6f80299aebc487bb50136ed6c70a4821e7998` | `MODIFIED BY LEGACY SUITE` (touched during 15-suite regression run; not modified by Phase F.2 Swift code) |
| `AI Studio 1.7.0-phaseE-mcp-verified.app/Contents/MacOS/AIStudio` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` | `PRESERVED` |
| `AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio` | N/A (new candidate) | `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109` | `NEW BUILD` |
| `NextGenClient.swift` | `922ebe5300ac949eed5271ff56d6f1196d95afe9c14db7368f19be4cd9ba23e8` | `44b2f6de591a005a922fcf62d2109eb6e4c96b793584905660445dca643249cc` | `MODIFIED (QA-F1-001)` |
| `RemediationUnitTests.swift` | `f4f95b70d15d9a54509cfb42abcdeace95bd082756a8d1037039841fad014d8e` | `06bb6bb6208b59fddde4fda96be9bbfa71bf12f8ca696c2866dc75b0abdba1f2` | `MODIFIED (+18 tests)` |

## Prior Evidence Manifests Verified Unchanged
- `reports/phase_e_mcp_architecture/SHA256SUMS.txt`: `16/16 OK`
- `reports/claude_phaseE_independent_acceptance/SHA256SUMS.txt`: `17/17 OK`
- `reports/phase_e1_intent_routing/SHA256SUMS.txt`: `14/14 OK`
- `reports/phase_f_host_acceptance/SHA256SUMS.txt`: `17/17 OK`
- `reports/claude_phaseF1_independent_acceptance/SHA256SUMS.txt`: `18/18 OK`

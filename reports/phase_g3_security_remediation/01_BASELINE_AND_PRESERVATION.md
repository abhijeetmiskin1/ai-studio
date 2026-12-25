# 01 — Baseline & Preservation Verification

## Repository Baseline

- **Repository Path:** `/Users/abhijeetmiskin/AppData/Ai studio`
- **Branch:** `main`
- **HEAD Commit:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)
- **Git History Operations Performed:** None (zero `git commit`, `git push`, `git reset`, `git stash`, `git rebase`, `git checkout`, or `git clean`).

## Protected Artifact SHA-256 Verification

Every protected database and existing native application binary was hashed before implementation and re-verified after all 17 regression suites completed:

| Protected Artifact | Pre-Phase G.3 SHA-256 | Post-Phase G.3 SHA-256 | Preserved |
|---|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | YES |
| `candidate/registry/studio.db` | `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` | `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` | YES |
| `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio` | `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109` | `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109` | YES |

## Preservation Guarantees Enforced

- Zero modifications to `/Applications`, macOS Keychain, or user launch agents.
- Zero modifications to prior evidence directories (`reports/phase_e_*`, `reports/phase_e1_*`, `reports/claude_phaseE_*`, `reports/phase_g1_*`, `reports/phase_g2_*`).
- All 17 regression suites executed against isolated temporary SQLite databases via `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB`.
- Existing Phase F.2 `.app` bundle was neither rebuilt nor patched in place.

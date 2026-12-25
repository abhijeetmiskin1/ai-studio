# Phase G.1 — Baseline Snapshot

- **Repository**: `/Users/abhijeetmiskin/AppData/Ai studio`
- **Branch**: `main`
- **HEAD Commit**: `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`) — untouched (no commits, pushes, resets, or stashes performed)
- **Host Platform**: Apple Silicon macOS (`arm64`, macOS 26.3, Build `25D2125`), Python 3
- **Latest Native Candidate**: `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app`
  - Executable SHA-256: `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109` (unchanged)
- **Protected Databases (Pre- & Post-Run Verified Byte-for-Byte Identical)**:
  - `registry/studio.db`: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`
  - `candidate/registry/studio.db`: `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e`
- **Sandbox Constraints (Honest Disclosure)**:
  - Outbound network/DNS and local loopback TCP (`17802`, `17810`, `8484`, `1234`) blocked in sandbox.
  - WindowServer GUI capture unavailable (`screencapture_rc=1`).
  - `node`, `npx`, `uvx`, `BRAVE_API_KEY`, and `GITHUB_TOKEN` not present in sandbox.

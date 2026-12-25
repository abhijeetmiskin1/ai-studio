# Environment & Baseline Verification (Phase G)

## Host & Sandbox Profile
- **Hardware / OS:** Apple Silicon (`arm64`), `macOS 26.3` (`BuildVersion 25D2125`)
- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`
- **Git Branch & HEAD:** `main` @ `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)
- **Execution Context:** Sandboxed shell (`$HOME=/Users/abhijeetmiskin/.gemini/users/user1`, `UID=501`).
- **Confirmed Environment Blockers:**
  - **WindowServer:** `screencapture -x /tmp/phase_g_probe.png` -> `could not create image from display` (`rc=1`). Interactive GUI inspection is **BLOCKED**.
  - **Loopback TCP:** `127.0.0.1:17802` (Studio Candidate API), `127.0.0.1:17810` (Compute Fabric), `127.0.0.1:8484` (Shuttrr), `127.0.0.1:1234` (LM Studio) -> `PermissionError: [Errno 1] Operation not permitted`.
  - **Outbound Network & DNS:** `1.1.1.1:443` (`Errno 1`) and `example.com` (`socket.gaierror: [Errno 8]`).
  - **External Runtimes:** `node`, `npx`, `uvx` are absent from `PATH`.
  - **API Credentials:** `BRAVE_API_KEY` and `GITHUB_TOKEN` are unset.

## Candidate App Identity
- **Bundle Path:** `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app`
- **Executable SHA-256:** `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`
- **Bundle ID / Version:** `com.abhijeet.aistudio.native` / `1.7.0` (`LSMinimumSystemVersion: 14.0`, `arm64`)
- **Signing / Entitlements:** Ad-hoc signed (`CDHash=25c4900a7ebb29eadb413b1dfc85e01f5bb4fbbe`), **zero macOS App Sandbox entitlements**.

## Database & Prior Evidence Preservation
- **Phase F.2 Manifest (`reports/phase_f2_subprocess_hardening/SHA256SUMS.txt`):** `11/11 OK`
- **Baseline & Post-Audit Database SHA-256 Hashes (Zero Mutation Verified):**
  - `registry/studio.db`: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (identical before and after Phase G)
  - `candidate/registry/studio.db`: `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` (identical before and after Phase G)
- **Strict Read-Only Compliance:** Zero modifications to source files, tests, manifests, DBs, Keychain, `/Applications`, `.app` bundles, or prior report directories. All temporary fixtures were created and destroyed inside `tempfile.TemporaryDirectory()`.

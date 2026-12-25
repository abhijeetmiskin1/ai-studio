# 15 — Final Live Host Acceptance Matrix

| Gate | Requirement | Result |
|---|---|---|
| 1 | Candidate `.app` identity & SHA-256 match | `PASS` (with `QA-G2-003` version string note) |
| 2 | Protected DB checksums unchanged (`registry/studio.db`, `candidate/registry/studio.db`) | `PASS` |
| 3 | Real macOS GUI startup, UI inspection & screenshots | `BLOCKED BY ENVIRONMENT` (`screencapture_rc=1`) |
| 4 | Live `127.0.0.1:17802` Studio API + model/agent -> `ToolGateway` -> `mcp-local-studio` E2E | `BLOCKED BY ENVIRONMENT` (`errno=1` loopback blocked; stdio path verified) |
| 5 | Zero critical permission / approval / rate-limit / audit bypasses | `PARTIAL` (0 critical; 2 medium defects `QA-G2-001`, `QA-G2-002` reproduced) |
| 6 | Honest unwired browser capability (`execution_capable: false`) | `PASS` |
| 7 | SQLite 3-layer hardening on disposable DB | `PASS` |
| **Final Verdict** | **Phase G.2 Live Host Acceptance** | **`BLOCKED — HOST ENVIRONMENT UNAVAILABLE`** |

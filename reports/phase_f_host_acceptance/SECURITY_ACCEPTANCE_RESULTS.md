# Phase F-F — Security Acceptance Results

## Security Boundary Classification (Strict Honesty)
- **Application-Level Controls (`VERIFIED`):** `ToolGateway` 19-category x 5-level permissions, out-of-scope blocking (`TOOL_OUT_OF_SCOPE`), audit-failure honesty (`AUD-11`), prompt-injection delimiters (`<untrusted_external_content>`), SSRF/redirect-SSRF guards, filesystem jail (traversal/symlink/dotfile/null-byte), terminal allowlist, SQLite read-only SQL filter, manifest validation, and cross-plugin credential isolation.
- **macOS App Sandbox / Entitlements (`NOT ENABLED`):** `codesign -d --entitlements :-` confirms `AI Studio 1.7.0-phaseE-mcp-verified.app` is **ad-hoc signed** with **zero macOS App Sandbox entitlements**. Security guarantees in this candidate are **application-level**, not macOS kernel App Sandbox enforcement.

## Independently Reproduced Security Suite Results
- **`tests/test_phase_d_security_redteam.py`**: **10/10 PASS** (`138 ms`):
  - `RT-01`: 24 SSRF vectors + 302 redirect-to-metadata + redirect loop cap blocked.
  - `RT-02`: Prompt-injection tag breakout & attribute injection neutralized.
  - `RT-03`: Empty-scope out-of-scope tool call blocked (`TOOL_OUT_OF_SCOPE`).
  - `RT-04`: 16 malicious plugin manifests (including loader env injection) rejected.
  - `RT-05`: 19-category x 5-level matrix + 4-actor privilege-escalation block verified.
  - `RT-06`: Cross-plugin credential isolation + zero DB plaintext + 6-pattern secret redaction.
  - `RT-07`: Filesystem jail blocks traversal, symlink escape, dotfiles, null-byte.
  - `RT-08`: Terminal allowlist + 6 unsafe SQL mutations blocked; `SELECT` allowed.
  - `RT-09`: Malformed model output, provider crash recovery, and cancellation verified.
  - `RT-10`: Canonical (`9734a341...`) & candidate (`a76d6bbb...`) DBs untouched.
- **`tests/test_phase_e_mcp_architecture.py`**: **49/49 PASS** (`1483 ms`) — includes `AUD-01..AUD-11` audit integrity and `CON-06`/`CON-07` browser SSRF & truthful runtime blocking.
- **Low-Severity Process-Handling Note:** `NextGenClient.swift` lines 31–33 reads `outPipe` then `errPipe` sequentially before `waitUntilExit()` (unlike `PluginModels.swift`, which drains both concurrently). Not a security bypass, but recommended for future hardening.

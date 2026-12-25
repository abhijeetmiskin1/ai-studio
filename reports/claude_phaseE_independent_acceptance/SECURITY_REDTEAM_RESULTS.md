# Security Red-Team Independent Verification Results

**Classification:** `VERIFIED` (application-layer controls)  
**Boundary Note:** Permission prompts, gateway authorization, filesystem jails, and Keychain scoping are **application-level controls**, not macOS kernel/OS App Sandbox boundaries (the ad-hoc signed bundle embeds no App Sandbox entitlements).

## 1. Independently Reproduced Security Suites
- `tests/test_phase_d_security_redteam.py`: **`10/10` PASS** (`130 ms`) — SSRF (loopback, RFC1918, metadata, CGNAT, IPv4-mapped IPv6, obfuscated IPs, non-HTTP schemes), redirect-hop SSRF, prompt-injection delimiter breakout (`<untrusted_external_content>`), manifest shell/loader env injection (`DYLD_*`, `LD_*`, `PATH`, `PYTHONPATH`), Keychain isolation, filesystem jail & symlink escape, read-only terminal allowlist, read-only SQLite.
- `tests/test_phase_e_mcp_architecture.py` (`AUD-01..AUD-11`, `CON-06`): **`12/12` PASS** — every rejection path durably audited with secret redaction, `SSRF_BLOCKED_IP` before browser dispatch, deny-by-default preserved on audit DB write failure.
- Native Swift `--unit-tests` (`SWIFT-1a..11`): **`24/24` PASS** — `MCPRegistry` metacharacter block, `0o700`/`0o600` file permissions, default `approved=false`, `AgentSecurityGuard` SSRF guard, `PluginKeychainStore` redaction & cross-plugin denial.

## 2. Independent Security Findings

| ID | Severity | Component | Summary | Release Impact |
|---|---|---|---|---|
| `QA-E-001` | Medium | `integrations/agent/runtime.py` | Over-tightened intent regexes cause false negatives on natural research/workspace prompts (`3/5` Section 4 positive cases). | Functional/UX defect (not a security bypass; fails closed to 0 tools). |
| `QA-E-002` | Low | Phase E regression harness | `calc_cases.py` JSON output (`41/41`) misparsed as `1/1`, under-reporting suite total (`275` vs true `315`). | Reporting accuracy defect. |
| `QA-E-003` | Info | `AI Studio 1.7.0-phaseE-mcp-verified.app` | Ad-hoc signed with no embedded entitlements; byte-identical to `phaseD-fix1.app`. | Clarify in release notes; do not claim OS App Sandbox or newly compiled binary. |

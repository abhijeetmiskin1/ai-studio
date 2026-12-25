# Security & Trust Boundary Audit

## 1. Application-Level Controls vs. OS-Level Enforcement (Critical Distinction)
- **OS-Level macOS Sandbox:** **ABSENT.** `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` is ad-hoc signed (`CDHash=25c4900a7ebb29eadb413b1dfc85e01f5bb4fbbe`) with **zero macOS App Sandbox entitlements**. Security guarantees rely strictly on application-layer Python/Swift enforcement, not kernel-enforced macOS sandboxing.
- **Application-Level Controls (Verified Strong in `test_phase_d_security_redteam.py` — 10/10 PASS):**
  - **SSRF Protection (`integrations/plugins/security.py`):** Blocks non-HTTP(S) schemes (`file://`, `javascript://`), embedded credentials, loopback/RFC1918/CGNAT/link-local/metadata IPs, IPv4-mapped IPv6, obfuscated hex/octal/decimal IPs, DNS rebinding to private IPs, and validates **every redirect hop** in `studio-web-fetch` (`_NoRedirectHandler`).
  - **Filesystem Jail (`validate_jailed_path`):** Resolves `os.path.realpath()` against approved roots, blocks `..` traversal, symlink escapes, null bytes, sensitive dot-dirs (`.ssh`, `.aws`, `.gnupg`, `.kube`, `.env`, etc.), and credential files (`studio_master_token`, `master.token`, `credentials.json`).
  - **SQLite Read-Only Enforcement:** Opens `file:<path>?mode=ro` + `PRAGMA query_only = ON` + regex write/DDL blocker.
  - **Terminal Allowlist:** Strict `shell=False` with 5 fixed zero-argument commands (`READONLY_ALLOWLIST`), jailed `cwd`, and redacted output.
  - **Prompt-Injection Defense:** `wrap_untrusted_content()` strips control/bidi characters, escapes nested `</untrusted_external_content>` breakout tags, and bounds output length.
  - **Secret Redaction:** `redact_secrets()` and `redact_text()` scrub key names (`token`, `api_key`, `secret`, `password`, `authorization`, `cookie`, `bearer`) and token regexes (`sk-`, `ghp_`, `github_pat_`, `BSA`, `AIza`) before audit persistence.
  - **Manifest Hardening (`PluginRegistry.validate_manifest`):** Rejects shell wrappers (`sh`, `bash`, `zsh`), command metacharacters, non-loopback HTTP, plaintext secrets, dangerous loader env vars (`DYLD_*`, `LD_*`, `PATH`, `PYTHONPATH`, `NODE_OPTIONS`), and `auto_approve=true` for non-native plugins.
  - **Privilege Escalation Guard:** `PluginRegistry.set_permission()` rejects `updated_by` in `("model", "agent", "plugin", "web_content")`.
  - **Credential File Permission Check:** `candidate/studio_mcp.py` refuses to read token files with group/world permissions (`mode & 0o077`).

## 2. Security & Policy Architecture Gaps Identified in Phase G
1. **Dual Policy Systems (`MCPHub` vs. `PluginRegistry`/`ToolGateway`):**
   - `MCPHub` enforces `mcp_policies` (`allow`/`prompt`/`deny`) with 60-second `approval_token` bound to `args_sha256` (`hmac.compare_digest`) and logs to `mcp_audit_log`.
   - `ToolGateway` enforces `studio_plugin_permissions` (19 categories x 5 levels) and logs to `agent_tool_executions`.
   - **Risk:** When `ToolGateway.discover_tools()` surfaces `MCPHub` tools, it hardcodes `permission_level: "allow_once"`, `enabled: True`, `available: True`, ignoring `MCPHub`'s actual `approved`/`enabled`/`deny` state! When the `mcp__*` dispatch gap is eventually fixed, failing to unify these two policy engines could cause policy bypasses.
2. **Stale Catalogue Policy on `local-ai-studio`:** `catalogue.json` sets `default_policy: "allow"` on `local-ai-studio` while declaring only 2 capabilities (`studio_status`, `studio_models`), even though `studio_mcp.py` exposes 31 tools including state-changing `load_model`, `unload_model`, `switch_model`, `export_artifact`, and `cancel_job` (relying entirely on backend token scopes).
3. **`mcp-fetch-reference` in Catalogue:** Explicitly tagged `reference_unhardened` — should be removed so users cannot accidentally install an SSRF-vulnerable fetcher alongside `studio-web-fetch`.
4. **No Rate Limiting Enforced in `MCPHub` or `ToolGateway`:** `mcp_policies` stores a `max_calls_per_min` column (default `30`), but `MCPHub.call_tool()` never enforces it.

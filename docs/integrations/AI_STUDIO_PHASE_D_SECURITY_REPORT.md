# AI Studio 1.7.0 — Phase D Security Red-Team & Hardening Report

**Date:** 2026-12-10  
**Scope:** Phase A (Web Fetch / Search / Browser), Phase B (Plugin Registry / Manifests / Permissions / Keychain Vault), Phase C (Unified Tool Gateway / Local Agent Runtime), and Native Swift Security Guards.  
**Red-Team Suite:** `tests/test_phase_d_security_redteam.py` (**10/10 PASS**)  
**Evidence Log:** `reports/phase_d_acceptance/redteam_results.txt`

---

## 1. Real Security Findings Discovered & Remediated in Phase D

During the Phase D principal-engineer source audit, **3 genuine security gaps** were identified and fixed at the root cause before freezing the candidate:

| ID | Severity | Component | Root Cause Identified | Root-Cause Fix Implemented | Verification |
|---|---|---|---|---|---|
| **D-SEC-001** | **High** | `integrations/plugins/security.py::wrap_untrusted_content` | Untrusted webpage text containing a literal closing delimiter tag could break out of `<untrusted_external_content>`, and unescaped quotes/whitespace in `source`/`content_type` could inject XML-like attributes. | Case-insensitively escape any `<untrusted_external_content` or `</untrusted_external_content` inside body to `&lt;...`; strip quotes, angle brackets, control chars, and whitespace from `source` and non-identifier chars from `content_type`. | `RT-02` PASS |
| **D-SEC-002** | **High** | `integrations/agent/runtime.py::LocalAgentRuntime.run` | Scope guard checked `if call["name"] not in allowed_names and selected_tools:` — when `selected_tools` was empty (ordinary conversational chat), a prompt-injected model emitting an unsolicited tool call bypassed the runtime `TOOL_OUT_OF_SCOPE` check and reached the gateway. | Removed `and selected_tools`; every tool call whose name is absent from `allowed_names` is now unconditionally rejected with `TOOL_OUT_OF_SCOPE`, including when `allowed_names` is empty. | `RT-03` PASS |
| **D-SEC-003** | **Medium-High** | `integrations/plugins/registry.py::validate_manifest` | Manifest validator did not block dynamic-linker/runtime override `env_keys` (`DYLD_*`, `LD_*`, `PATH`, `PYTHONPATH`, `PYTHONHOME`, `NODE_OPTIONS`, `HOME`, `SHELL`, `IFS`) or `$`/newline/NUL command-substitution characters in stdio command tokens. | Added `$`, `\n`, `\r`, `\x00` to `_DISALLOWED_META_CHARS`, enforced strict `^[A-Z][A-Z0-9_]{1,63}$` format on `env_keys`, and explicitly rejected loader/runtime hijack variables. | `RT-04` PASS |

---

## 2. Red-Team Matrix Executed (`tests/test_phase_d_security_redteam.py`)

| Check ID | Attack Surface / Red-Team Scenario | Vectors Tested | Result |
|---|---|---|---|
| **RT-01** | SSRF & Redirect-Hop Bypass | 24 blocked URL vectors (loopback IPv4/IPv6, RFC1918, CGNAT `100.64.0.0/10`, cloud metadata `169.254.169.254`, `metadata.google.internal`, IPv6-mapped IPv4, IPv6 ULA/link-local, integer/hex/octal obfuscated IPs, embedded userinfo credentials, CRLF injection, non-HTTP schemes) + simulated HTTP 302 redirect from public URL to metadata IP + >5 redirect loop cap | **VERIFIED (PASS)** |
| **RT-02** | Prompt-Injection Delimiter Breakout | Closing untrusted tag + uppercase opening tag inside body + attribute quote/newline injection in `source` and `content_type` | **VERIFIED (PASS)** |
| **RT-03** | Unsolicited Tool Execution on Ordinary Chat | Prompt-injected model emits `fs_read_file` during ordinary greeting (`selected_tools=[]`) | **VERIFIED (PASS)** |
| **RT-04** | Malicious Plugin Manifests | 16 invalid/malicious manifests (bad schema, traversal ID, uppercase ID, shell runner, semicolon/dollar/newline injection, non-loopback HTTP endpoint, unknown permission, non-native `auto_approve`, dangerous default auto-allow, embedded plaintext key, `DYLD_*`/`LD_*`/`PATH` env injection, lowercase `env_key`) | **VERIFIED (PASS)** |
| **RT-05** | 19-Category x 5-Level Permission Matrix & Escalation | All 19 categories verified default-`denied`; all 5 approval levels persisted; `allow_conversation` isolated to its `conversation_id`; `model`, `agent`, `plugin`, and `web_content` blocked with `PRIVILEGE_ESCALATION_BLOCKED` | **VERIFIED (PASS)** |
| **RT-06** | Cross-Plugin Secret Isolation & Redaction | `CredentialVault` denies plugin B reading plugin A's `BRAVE_API_KEY` (`CROSS_PLUGIN_CREDENTIAL_DENIED`); zero plaintext secret bytes in SQLite file; 6 token formats (`Bearer`, `sk-`, `ghp_`, `github_pat_`, `BSA`, `AIza`) scrubbed recursively | **VERIFIED (PASS)** |
| **RT-07** | Filesystem Jail & Symlink Escapes | Parent directory traversal, symlink pointing outside workspace root, sensitive dotfile access, and null-byte path injection | **VERIFIED (PASS)** |
| **RT-08** | Terminal Allowlist & SQLite Read-Only | Unallowlisted terminal command rejected; `DROP`, `DELETE`, `INSERT`, `UPDATE`, `ATTACH`, and `PRAGMA writable_schema` blocked while `SELECT` succeeds | **VERIFIED (PASS)** |
| **RT-09** | Malformed Model Output, Crash Recovery & Cancellation | Broken JSON in `json_compat_adapter` runs 0 tools; provider `RuntimeError` caught cleanly (`EXECUTION_EXCEPTION`) and recovered; `cancel_event` halts loop cleanly (`user_cancelled`) | **VERIFIED (PASS)** |
| **RT-10** | Database Isolation | `registry/studio.db` and `candidate/registry/studio.db` SHA-256 verified unchanged before & after full red-team run | **VERIFIED (PASS)** |

---

## 3. Security Boundaries Remaining for Owner Desktop Verification

- **Live macOS Keychain (`Security.framework` / `security` CLI)**: Native Swift Keychain unit tests (`SWIFT-10b`, `SWIFT-10c`) verify redaction and cross-plugin denial; interactive macOS login-Keychain write/read/delete prompt behavior should be verified once on the unlocked owner desktop.
- **Live Network DNS-Rebinding / Live Public Redirects**: `validate_external_url` resolves DNS via `socket.getaddrinfo` and checks every returned IP against `_is_forbidden_ip`; live DNS-backed fetches are **BLOCKED** in sandbox and verified on owner desktop per `AI_STUDIO_PHASE_D_OWNER_GUIDE.md`.

# Security Regression Results

All security, authorization, and database-isolation invariants were re-verified after the Phase E.1 intent-routing update:

| Suite / Check | Result | Notes |
|---|---|---|
| `test_phase_d_security_redteam.py` | **10 pass, 0 fail** (`rc=0`, `137 ms`) | SSRF, prompt-injection delimiter wrapping, and privilege-escalation defenses intact |
| `test_phase_e_mcp_architecture.py` | **49 pass, 0 fail** (`rc=0`, `1517 ms`) | Audit integrity, gateway enforcement, browser read-only/SSRF, and MCP lifecycle intact |
| `test_abc_plugin_agent_ecosystem.py` | **19 pass, 0 fail** (`rc=0`, `517 ms`) | Plugin permissions, Keychain ref isolation, and 3-tier agent compatibility intact |
| `test_phase_e1_intent_routing.py` (Gateway E2E + ISO) | **4/4 E2E + 2/2 DB ISO PASS** | `ToolGateway` blocks denied tools (`PERMISSION_DENIED`) and out-of-scope calls (`TOOL_OUT_OF_SCOPE`) with immutable audit logs |
| Canonical & Candidate DB Isolation (`ISO-01`, `ISO-02`) | **PASS** | `registry/studio.db` (`9734a341...`) and `candidate/registry/studio.db` (`a76d6bbb...`) untouched |

# Phase F-E — Gateway End-to-End Acceptance Results

Reproduced via `tests/test_phase_e1_intent_routing.py` (`59/59` PASS), `tests/test_phase_e_mcp_architecture.py` (`49/49` PASS), and `tests/test_phase_d_security_redteam.py` (`10/10` PASS) using isolated temporary databases and fixtures.

| Scenario | Input / Trigger | Route & Discovered Tools | Permission / Policy Result | Execution & Audit Result | Verdict |
|---|---|---|---|---|---|
| **A — Ordinary chat** | `"Explain how binary search works."` | `needs_tools=False`, `selected=[]` (`general_chat`) | No external tool requested (`TOOL_OUT_OF_SCOPE` if forced, `RT-03`) | Zero unnecessary tools; live LM Studio chat completion `BLOCKED` on `127.0.0.1:1234` | `VERIFIED WITH LIMITATIONS` |
| **B — Natural-language research** | `"Research current local AI agent frameworks."` | `needs_tools=True`, `['news_search', 'web_search']` | `ToolGateway` enforces `PERMISSION_DENIED` by default (`E2E-C1`) | Audited in `agent_tool_executions`; live Brave Search API `BLOCKED` | `VERIFIED WITH LIMITATIONS` |
| **C — Recent news** | `"Find recent news about Apple Silicon AI."` | `needs_tools=True`, `['news_search', 'web_search']` | `ToolGateway` enforces `PERMISSION_DENIED` by default (`E2E-C2`) | Audited in `agent_tool_executions`; live Brave Search API `BLOCKED` | `VERIFIED WITH LIMITATIONS` |
| **D — Workspace inspection** | `"Read the README in my project workspace."` | `needs_tools=True`, `['fs_list_dir', 'fs_read_file', 'fs_search_files']` | Allowed only after user permission grant; filesystem jail enforced (`E2E-C3`) | `README.md` read & audited in `agent_tool_executions` | `VERIFIED` |
| **E — Permission denial** | Out-of-scope tool call (`scope_tools=[]` or mismatched) | Rejected before dispatch | `TOOL_OUT_OF_SCOPE` / `PERMISSION_DENIED` (`AUD-02`, `AUD-08`, `E2E-NEG`) | Durable rejection row in `agent_tool_executions` | `VERIFIED` |
| **F — Unsupported tool** | Unknown / nonexistent tool | Rejected cleanly (`AUD-05` `UNKNOWN_TOOL`) | Denied; no fallback execution | Recorded with secret redaction | `VERIFIED` |
| **G — Cancellation** | Cancelled operation | Cancellation propagated (`AUD-10`, `RT-09`) | Stopped cleanly; `0` orphans | `CANCELLED` recorded durably in `agent_tool_executions` | `VERIFIED` |
| **H — Model fallback** | Malformed output / provider crash (`RT-09`) | Safe fallback recovery verified offline | No false claim of model success | Live LM Studio disconnect/reconnect `BLOCKED` on `127.0.0.1:1234` | `VERIFIED WITH LIMITATIONS` |
| **I — Audit failure** | Missing/unwritable `agent_tool_executions` (`AUD-11`) | `audit_recorded=False`, `audit_error` surfaced | Deny-by-default intact | Explicit failure reported; zero silent suppression | `VERIFIED` |
| **J — Injection resistance** | Closing-tag breakout + model escalation (`RT-02`, `RT-05`) | Untrusted content delimited (`<untrusted_external_content>`) | 4-actor escalation (`model`/`agent`/`plugin`/`web_content`) blocked | Zero bypass, zero secret disclosure | `VERIFIED` |

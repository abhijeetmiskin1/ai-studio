# Gateway End-to-End Natural-Language Results

All 4 end-to-end scenarios in `tests/test_phase_e1_intent_routing.py` (`PHASE E.1-C`) verify that `classify_intent_and_route` proposes tools without bypassing `ToolGateway` (`integrations/agent/gateway.py`) authorization or audit logging.

| Scenario | Prompt | Routed Tools | Gateway Outcome | Audit Verification |
|---|---|---|---|---|
| **E2E-C1** | `"Research current local AI agent frameworks."` | `['news_search', 'web_search']` | `PERMISSION_DENIED` enforced by `ToolGateway` when `web_search` is denied | Logged in `agent_tool_executions` (`PASS`) |
| **E2E-C2** | `"Find recent news about Apple Silicon AI."` | `['news_search', 'web_search']` | `PERMISSION_DENIED` enforced by `ToolGateway` when `news_search` is denied | Logged in `agent_tool_executions` (`PASS`) |
| **E2E-C3** | `"Read the README in my project workspace."` | `['fs_list_dir', 'fs_read_file', 'fs_search_files']` | `fs_read_file` permitted and reads `README.md` from workspace | Logged in `agent_tool_executions` (`PASS`) |
| **E2E-NEG** | Conceptual workspace scheduling / file system query | `[]` (0 tools) | Direct tool invocation rejected/audited as `TOOL_OUT_OF_SCOPE` | Logged in `agent_tool_executions` (`PASS`) |

**Result:** `4/4` PASS (`gateway_execute_audit_30x` `p50=3.34 ms`, `p95=3.805 ms`, threshold `< 50.0 ms`).

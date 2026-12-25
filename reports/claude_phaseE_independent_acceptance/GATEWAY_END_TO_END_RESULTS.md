# Unified Agent Gateway End-to-End Acceptance Results

**Pipeline Verified:** `DISCOVER -> NORMALIZE -> VALIDATE -> AUTHORIZE -> EXECUTE -> VERIFY -> RECORD -> RETURN`  
**Environment:** Isolated `/tmp` SQLite databases (canonical DB untouched)

| Scenario | Description | Status | Observed Result |
|---|---|---|---|
| **A** | Ordinary conceptual chat (`"Explain what a binary search tree is."`) | `VERIFIED` | `selected=[]`, `calls=0`, `audit_rows=0`, `status=completed`. |
| **B** | Live web research (search + fetch + citations) | `BLOCKED` | `BRAVE_API_KEY` unset; outbound HTTPS/DNS blocked (`Errno 8`) in sandbox. |
| **C** | Local workspace question | `PARTIAL` | Natural phrasing `"Read the README in my project workspace."` suffered false negative (`selected=[]`, `QA-E-001`). Explicit phrasing `"Read file README.md in my local workspace directory."` succeeded (`fs_read_file`, `ok=True`, `1` audit row). |
| **D** | Multi-step execution (`fs_list_dir` + `terminal_run_readonly`) | `VERIFIED` | Both distinct read-only tools executed in order (`2` calls `ok=True`, `2` audit rows, `status=completed`). |
| **E** | Unsupported model (`tinyllama-1.1b`) | `VERIFIED` | `compat_mode=safe_chat_fallback`, `selected=[]`, `calls=0`. |
| **F** | Authorization denial (`fetch_url` without grant) | `VERIFIED` | `ok=False`, `code=PERMISSION_DENIED`, `audit_recorded=True`. |
| **G** | Out-of-scope tool call (`terminal_run_readonly` during conceptual query) | `VERIFIED` | `ok=False`, `code=TOOL_OUT_OF_SCOPE`, persisted in `agent_tool_executions` (`status=denied`). |
| **H** | Cancellation (`cancel_event` triggered before dispatch) | `VERIFIED` | `status=cancelled`, `stop_reason=user_cancelled`, persisted (`error_code=CANCELLED`, `status=cancelled`). |
| **I** | Simulated audit DB persistence failure (`DROP TABLE agent_tool_executions`) | `VERIFIED` | `ok=False`, `code=PERMISSION_DENIED` (deny-by-default preserved), `audit_recorded=False`, `audit_error="no such table: agent_tool_executions"`. |

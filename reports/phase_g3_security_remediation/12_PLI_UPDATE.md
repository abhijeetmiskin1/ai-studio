# 12 — Project Learning Intelligence (PLI) Update Record

**Updated File:** `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md`
**Section Appended:** `## 6. Phase G.3 — Security Remediation, Atomic Rate-Limiting & Version Source of Truth`

## Topics Documented

1. **6.1 Token-Bound MCP Approval Lifecycle (`QA-G2-001`)**: Why `approved_once=True` cannot substitute for a cryptographic token bound to `(approval_id, approval_token, server_id, tool_name, args_sha256, expires_at)`, atomic single-use consumption under `BEGIN IMMEDIATE` + `_approval_lock`, pre-cancel token preservation, and backward compatibility.
2. **6.2 Atomic Rate-Limit Reservation vs. Check-Then-Record (`QA-G2-002`)**: Anatomy of the TOCTOU race, atomic `BEGIN IMMEDIATE` reservation inserting `status='executing'`, fail-closed `AUDIT_WRITE_FAILURE`, and synchronized `threading.Barrier` concurrency proofs.
3. **6.3 Reservation Lifecycle & Audit Consistency**: In-place audit row finalization (`ok`/`error`/`timeout`/`cancelled`), native `timeout_s` isolation via `ThreadPoolExecutor`, and `CANCELLED_IN_FLIGHT` vs. pre-cancel quota semantics.
4. **6.4 Single Version Source of Truth (`QA-G2-003`)**: Why manual post-build plist patching regressed in Phase F.2 and how `Packaging/Info.plist` + dynamic `Bundle.main` lookups keep UI, MCP `clientInfo`, and OTLP telemetry aligned.
5. **6.5 Reproduction & Diagnosis Commands**: Exact commands for focused Phase G.3 tests, 17-suite isolated regression, and `swiftc -parse` validation.

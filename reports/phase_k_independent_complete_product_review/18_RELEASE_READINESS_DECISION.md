# Phase K — 18 Release Readiness Decision (§19 Phase O)

## Decision: PARTIAL — CORE FUNCTIONALITY EXISTS, ACCEPTANCE INCOMPLETE

Exactly one verdict per §19. Reasoning against the §19 gates:

- **PASS forbidden** because: (1) known P1 security issue PK-SEC-001 remains unresolved (Swift UI path bypasses gateway controls — release-critical per §9C, proven by source trace + zero durable audit rows); (2) essential workflow (live inference E2E through the running app) not demonstrated — LM Studio OFF and §2 forbids starting it or sending chat; (3) CAP-404 (P1) leaves six MCP tools + routing broken on the running API.
- **CONDITIONAL PASS rejected** for the same P1-security reason: §19 explicitly forbids a release PASS (including conditional) while a critical security boundary remains unverified/unresolved. PK-SEC-001 is not a limitation to disclose-and-ship; it is an unaudited execution surface on the primary UI path.
- **FAIL rejected**: zero P0 defects; the gateway security core is genuinely implemented (G.3 fresh 11/11, runner 416/1 with single test-defect, Swift 42/42); live API reads, Usage/Jobs ledgers, and all 31 GUI surfaces verified fresh; no fake successes found anywhere. FAIL would misstate a substantially working core.
- **BLOCKED rejected**: the host permitted extensive verification (unlocked screen, running candidate, live APIs with read credentials). Environment blocked only the inference-execution leg, not the audit.

## Release blockers (must clear before any PASS)

1. **PK-SEC-001** — Swift path must gain gateway-equivalent token/rate-limit/durable-audit controls (or route through ToolGateway), with regression proof of durable rows from a UI-originated call.
2. **PK-CAP-404** — API restart on current source + `/api/v1/providers` path fix; re-execute six tools live.
3. **Inference E2E** — owner starts LM Studio; QA (under fresh authorization) demonstrates Chat → model → tool → result → audit live. Until then acceptance stays incomplete.

## Non-blocking before release (fix or explicitly accept)

PK-MCP-001 (DDG), PK-UI-001..007 (labels/counts/selection), PK-REG-001 (registry orphans/dup), PK-TST-001 (P4-10), PK-OBS-001..003.

**Do not promote/ship 1.7.0 as "independently accepted" from this evidence.** A successful audit is not a successful product (§19).

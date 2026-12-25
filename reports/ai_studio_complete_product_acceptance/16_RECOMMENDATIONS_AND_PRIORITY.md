# Complete Product Acceptance — 16 Defects & Recommendations (prioritized)

Priorities per assignment Part 16. No fixes implemented (read-only audit); recommendations only.

| ID | Pri | Defect | Evidence | Recommended correction | Release-blocking? |
|---|---|---|---|---|---|
| L6-CAP404 | P1 | `/api/v1/*` 404 cluster (6 local-studio tools) | 04, phaseC6 | Restart API on current code (owner) + fix candidate path `/api/v1/providers`→`/api/v1/models/providers`; then re-execute the 6 tools | Yes for model-routing claims |
| L6-SEC-001 | P1 | Swift UI path bypasses gateway durable audit/rate-limit/approvals | 10, 13 | Route UI tool calls through ToolGateway (or persist bridge audit to same durable tables + enforce tokens) | Yes for audit claims |
| L6-EXP-001 | P2 | No working web-search exposed to in-app agent (Parallel catalogue-only; Brave keyless-blocked; DDG broken) | 08, 11-B | Install+approve Parallel in product registry (owner act) or fix DDG negotiation; expose search tool to Chat toolset | No (backend works) |
| L6-DDG-001 | P2 | Hub↔duckduckgo protocol 2026-07-28 vs 2025-11-25 handshake fail | 03, Phase I | Negotiate: offer server's supported version / pin compatible duckduckgo-mcp version | No |
| L6-REG-001 | P2 | Stale "36 tools" claims (docs + catalogue lists 7; live exposed 17) — G2-MCP-001 persists | 05, 15 | Correct docs/catalogue to scoped-exposure truth; state scope-filter rule | No |
| L6-ORPHAN-001 | P3 | brave-search-official orphan row, not in catalogue, uninstallable | 03/05 | Remove row or add catalogue entry; add registry/catalogue reconciliation check | No |
| L6-TEST-P4-10 | P3 | test_mcp_phase4 P4-10 sandbox assumption fails on live host | 12 | Assert execution-level honesty instead of sync-failure | No |
| L6-SSRF-001 | P3 | Native fetch SSRF_DNS_PRIVATE blocks icc-cricket.com (likely CDN/private-range DNS) | 08 | Review resolver classification for public hosts; keep guard for true private targets | No |
| L6-RUNNER-001 | P3 | Regression runner Swift row tests frozen F.2 binary, not current 1.7.0 (G2-REG-002 persists by design) | 12 | Parameterize binary; report both | No |
| L6-UI-001resid | P3 | G2-UI-001 LM badge successor unverifiable (locked) | 10 | Re-run GUI tour unlocked; check badge vs `lms status` | No |

## What is genuinely strong (protect it)
Gateway security core (approvals/rate-limit/audit/redaction), honest error taxonomy, native toolset (15/20 live PASS incl. GitHub 5/5), Swift subprocess hardening 42/42 on the new binary, G.3 suite 11/11 + runner 416/417 with DBs preserved. Do not rebuild these.

## Recommended next sequence (owner-authorized fix cycle)
1. Restart API (owner) + fix providers path → re-execute CAP-404 six.
2. Decide Swift-path audit unification (L6-SEC-001) — design choice, owner call.
3. Install/approve Parallel in product registry; fix DDG negotiation or drop entry.
4. Correct 36-claims; remove orphan; fix P4-10.
5. Owner: start LM Studio + unlock screen → GUI tour + 12 recordings + model workloads (small model only) to close NOT VERIFIED legs.

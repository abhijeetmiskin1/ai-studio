# Universal Compute Fabric Acceptance Matrix

Date: 2026-12-02
Candidate: 1.3.0 build 1
SHA-256: a460b6b693014ce7dd2fe70884f1927829955fdcfc914a97ad4c7e61c198303d

| Gate | Status | Evidence |
|---|---|---|
| A01 native Compute opens | PASS | actual GUI screenshot, no decoding error |
| A02 providers render | PASS | 7 providers rendered |
| A03 local node renders | PASS | 5 nodes; M5 Pro local node |
| A04 ModelScope wizard opens | PASS | actual GUI screenshot |
| A05 provider/node selection | PASS | populated selectors in GUI |
| A06 Add Provider wizard | PASS | actual GUI screenshot |
| A07 provider persists | PASS | Add Provider record survived compute restart |
| A08 contract tests use real payload | PASS | 22/22, compute_provider_contract decodes live payload |
| A09 unknown resources honest | PASS | Headroom unknown displayed |
| A10 service recovery | PASS | managed stop/start and health check |
| A11 isolation | PASS | separate roots/DBs/tokens/ports |
| A12 generic SSH fixture | BLOCKED | security hook rejected command-injection-risk adapter; no authorized fixture |
| A13 generic hosted fixture | BLOCKED_EXTERNAL | no authorized isolated public fixture; SSRF boundary preserved |
| A14 notebook export/run/import | PASS | transfer manifests, duplicate/tamper rejection |
| A15 ModelScope hosted live | BLOCKED_EXTERNAL | token absent; adapter preflight no token |
| A16 CPU notebook live | BLOCKED_EXTERNAL | instance not started |
| A17 GPU live | NOT RUN | authorization absent |
| A18 remote inference/model mgmt | NOT RUN | depends A16/A17 |
| A19 independent security review | PASS | blockers fixed; residual notes tracked |
| A20 scoped MCP | PASS | least-privilege compute tools, revocation 401 |
| A21 job ownership/cancel | PASS | owner-scoped jobs; unauthorized 404/denied |
| A22 quota enforcement | PASS | scheduler budget gates and quota warnings |
| A23 local model preservation | PASS | 16 registry entries; no downloads |
| A24 native GUI evidence | PASS | reports/screenshots/compute-workspace-final.png, add-provider-wizard.png, modelscope-connection-wizard.png |
| A25 release rollback | PASS | candidate-1.3.0-a460b6b6.tar.gz restored and verified |

## Production

- 1.2.1 build 6, SHA-256 c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4
- Unchanged.

## Blockers

- ModelScope token, CPU instance, GPU authorization, authorized SSH/hosted fixture, production install approval.
- SSH adapter was rejected by the command-injection security hook; this was not bypassed.
- Paid expenditure: 0. GPU quota consumed: 0 hours.
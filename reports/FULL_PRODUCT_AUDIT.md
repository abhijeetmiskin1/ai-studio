# AI Studio Full Product Audit — Current State

Date: 2026-12-02
Candidate: 1.3.0 build 1
SHA-256: a460b6b693014ce7dd2fe70884f1927829955fdcfc914a97ad4c7e61c198303d

## Critical Defect Fixed

RAG ingestion could read the studio master token and database because the deny-list was incomplete and case-sensitive.

Fix:
- Resolve real paths and case-fold them.
- Deny studio `config`, `registry`, `logs`, `backups`, `candidate`, `scripts`, `native`, `integrations`, `environments`, `ui`.
- Deny `.ssh`, `.aws`, `.gnupg`, `.netrc`, keychains, cookies, Messages, Safari, Chrome.
- Deny `api_token`, `compute_token`, `mcp_client_token`, `.env*`.

Verified: master token, studio DB and `.SSH/known_hosts` are all rejected.

## Other Defects Fixed

- Native media/attachments/outputs now point at candidate outputs, not production.
- `/api/outputs` now includes `music` and `video`.
- `audio_tools.sh` honors `AI_STUDIO_ROOT`.
- Calculator `stats`/`solve` structured results decode through `JSONValue`.
- Calculator matrix UI now sends `a`/`b` arrays.
- Developer result panel reparses when output arrives, not only on state change.
- Unload-all uses a valid model path.
- Candidate MCP starts through `ai-studio-candidate mcp serve`.
- Compute ownership no longer trusts a client-supplied header.
- Result submission refuses terminal jobs and keeps the original owner; trust is tracked separately.
- Security page decodes int/bool facts via `JSONValue`.

## Verified

- Candidate self-test: 22/22
- Candidate MCP: 11 tools, compute tools visible
- Calculator API real responses:
  - stats → `{mean: 2.5}`
  - solve → `["2"]`
- RAG sensitive paths rejected
- Local chat smoke passed earlier; latest run correctly waited under real memory pressure (`admission 2334 MB`, need `6556 MB`) and was cancelled, not treated as success.

## Still Open

- ModelScope token absent; live hosted inference blocked.
- CPU/GPU notebooks not started; remote execution blocked.
- SSH adapter blocked by command-injection security hook.
- Authorized hosted/SSH fixture absent.
- Some lower-severity audit items remain: tool-loop context growth, broad intent keywords, gateway SSE content type, RAG batching/ACL, live performance chart refresh, candidate capability registry.
- Training/creative workflows not executed live.

## Production

- 1.2.1 build 6 unchanged
- SHA-256 c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4
- Sixteen local models preserved.

## Rollback

`backups/candidate-1.3.0-a460b6b6.tar.gz`, restored and signature/hash verified.
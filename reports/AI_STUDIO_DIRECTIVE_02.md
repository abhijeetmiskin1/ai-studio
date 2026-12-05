# AI Studio Directive 02 — Real ModelScope Connection

Date: 2026-12-02

## Candidate

- App: `native/AIStudio/build/AI Studio 1.3.app`
- Version: 1.3.0 build 1
- Executable SHA-256: `f3b2d577f2e2718c2f1315605dfc267d6a9dffc7f1313369a7d0c68cfc40a324`
- Candidate API: `127.0.0.1:17802`
- Candidate compute: `127.0.0.1:17810`
- Candidate root: `candidate/`
- Candidate DB: `candidate/registry/studio.db`
- Candidate compute DB: `candidate/registry/compute.db`
- Candidate self-test: 21/21

## Production Preservation

- Installed app: `~/Applications/AI Studio.app`
- Production version: 1.2.1 build 6
- Production executable SHA-256: `c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`
- Production API: PID 525, `127.0.0.1:17801`
- Production root: `~/AI-Studio` (symlink to `~/AppData/Ai studio`)
- Production DB: `registry/studio.db`
- Production MCP: 19 tools, no compute tools
- Candidate MCP: separate file/registration, least-privilege client, 10 tools including four compute tools
- Credential separation: production `config/api_token`, candidate `candidate/config/api_token`, candidate compute `candidate/config/compute_token`

## Implemented

- Reviewed ModelScope adapter with fixed base URL, SSRF/redirect guard, 0600 token file or environment token, no shell, no paid fallback.
- Keychain-backed token store and native connection wizard.
- Candidate-only backend, database, tokens, API port 17802 and calculator port 17809.
- Notebook package with environment/CPU/RAM/persistent/CUDA discovery, typed worker, artifact manifest and cleanup.
- Transfer envelopes with schema, nonce, input hash, capability, limits, worker execution, result manifest and checksums; duplicate/tamper rejection.
- Provider states and imported resource snapshots; no fabricated telemetry.
- Least-privilege MCP compute tools and cancellation rejection.
- Candidate credential revocation verified: revoked client receives HTTP 401.
- Transfer fixtures verified: duplicate nonce rejected and tampered input hash rejected.
- Security review blockers fixed: no redirects, owner-scoped jobs, imported results excluded from verified state, candidate compute root/port isolated, token file 0600 and removed after use.

## Gate Report

- Gate A candidate isolation and secure configuration: PASS
- Gate B one genuine hosted ModelScope inference: BLOCKED (owner token and request approval required)
- Gate C one actual ModelScope CPU workload: BLOCKED (notebook start and owner import required)
- Gate D one actual authorized GPU tensor workload: NOT RUN (no GPU-session authorization)
- Gate E one real remote inference workload: NOT RUN (depends on D)
- Gate F least-privilege MCP and cancellation/reconciliation acceptance: PASS (candidate MCP; Claude Code request not run)

## Owner Action Checklist

1. Open https://modelscope.ai/my/myaccesstoken and create a token.
2. In the candidate app, open Compute > ModelScope Hosted Inference > Configure.
3. Paste the token, save it to Keychain, select a model, preview, then Connect and Test.
4. For CPU: open https://modelscope.ai/my/mynotebook, start CPU, upload `remote/notebook/`, run the setup notebook, and import the result manifest.
5. For GPU: provide separate GPU-session authorization; do not start it from this candidate yet.

## Remaining Blockers

- No ModelScope token or owner-approved external request.
- No started CPU/GPU notebook.
- No paid resource consumed.
- No remote GPU execution claimed.
- Claude Code compute request not run.

## Recommendation

Install into production only after Gates B, C and F are accepted with real evidence. Keep 1.2.1 installed until then.
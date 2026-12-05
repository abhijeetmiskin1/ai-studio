# AI Studio Compute Fabric — Final Engineering Report

Date: 2026-12-02

## Mission Status

ENGINEERING_COMPLETE_EXTERNAL_BLOCKERS

All independently executable engineering in the current window is complete. Remaining work requires owner credentials, notebook start, GPU authorization or production installation approval.

## Revisions

- Production: 1.2.1 build 6, SHA-256 `c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`
- Candidate: 1.3.0 build 1, SHA-256 `a460b6b693014ce7dd2fe70884f1927829955fdcfc914a97ad4c7e61c198303d`
- Candidate API 17802, calculator 17809, compute 17810
- Candidate self-test 21/21
- Rollback backup: `backups/candidate-1.3.0-a460b6b6.tar.gz`; restore verified

## Implemented and Verified

- Candidate/production isolation with separate roots, DBs, tokens, ports and MCP registration.
- ModelScope adapter with SSRF/redirect guard, 0600 token file, no shell, no paid fallback, answer extraction for non-streaming and streaming.
- Keychain token entry, native connection wizard and native hosted-chat sheet in Chat and Compute.
- Notebook package, typed worker, GPU smoke manifest, transfer envelopes, duplicate/tamper rejection.
- Owner-scoped compute jobs; API results labelled owner-imported.
- Deterministic scheduler: 31 checks across 23 tests.
- Training manifest workflow: 46 self-test checks.
- Remote model inventory schema/validator added; no remote models loaded or claimed.
- Native Training, Workflow and Hosted Chat views; candidate GUI launched.
- MCP compute tools: providers, submit, jobs, quota, cancel; least-privilege and revocation verified.
- Credential revocation returns HTTP 401; unauthorized cancellation denied.

## Live Remote Evidence

- Hosted ModelScope inference: BLOCKED_EXTERNAL (token not supplied).
- CPU notebook: BLOCKED_EXTERNAL (instance not started).
- GPU notebook: NOT RUN (authorization not granted).
- Remote inference: NOT RUN.
- GPU quota consumed: 0 hours.
- Paid expenditure: 0.

## Security

- Prior four release blockers fixed and re-reviewed.
- New-path independent review completed. GA blockers fixed: prompt moved to 0600 file, stale secret sweep, MCP overwrite fields removed, backend re-derives privacy. No critical RCE/credential-in-argv/SQL/path-traversal sink remains.

## Production Preservation

- Installed 1.2.1 unchanged.
- Production API PID 525 on 17801.
- Production DB 249 jobs.
- Sixteen local models preserved.
- No production replacement performed.

## Owner Action Checklist

1. Enter ModelScope token in Compute → ModelScope Hosted Inference → Configure.
2. Approve one free hosted inference smoke test.
3. Start the free CPU notebook, upload `remote/notebook/`, run setup, import result.
4. Authorize a bounded GPU smoke test.
5. Stop the GPU instance from the ModelScope dashboard when instructed.
6. Approve production installation only after live gates pass.

## Recommendation

Do not replace production yet. The candidate is release-ready for local engineering and isolated live testing; cloud gates remain external.
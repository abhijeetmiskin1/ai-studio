# AI Studio 1.3 — Compute Fabric Candidate

Date: 2026-12-02

## Status

Candidate only. The installed AI Studio 1.2.1 build 6 production app was not replaced or modified.

- Candidate app: `native/AIStudio/build/AI Studio 1.3.app`
- Version: 1.3.0 build 1
- Bundle identifier: `com.abhijeet.aistudio.native`
- Signature: ad-hoc
- Binary SHA-256: `1d580d17f0d45b51c30dbd6aeed60c76423bb4e0091c7679d80a489144c90f9a`
- Info.plist SHA-256: `c84287f30767d375bd3b4702091efddeb24acf127eea9d5a2b2fdc1acdff5499`

## Implemented

- Provider registry with local Mac, ModelScope hosted API, ModelScope GPU/CPU notebook placeholders, generic SSH, and generic OpenAI-compatible providers.
- Loopback Compute Fabric service on `127.0.0.1:17808` with bearer-token authentication.
- SQLite job, node-reservation, quota, and usage tables under `registry/compute.db`.
- Typed local execution for `dataset`, `evaluation`, and `resource_discovery`.
- Hosted API approval gate: jobs without `privacy="external-approved"` remain in `WAITING_FOR_EXTERNAL_APPROVAL`.
- Cancellation, job-package export, quota read/write, and usage reads.
- Native Compute workspace and typed `ComputeClient`.
- Consolidated MCP compute tools: `compute_providers`, `compute_submit`, `compute_jobs`, `compute_cancel`.
- Portable remote worker package with read-only doctor, typed stdin worker, example job, bootstrap, cleanup, and notebook setup.

## Verified

- `swift build -c release --arch arm64` completed successfully.
- Candidate app assembled and signed separately; `codesign --verify` passed.
- Native candidate self-test: 21/21 checks passed.
- Compute provider list returned all 6 registered providers.
- Local provider test returned `available`.
- Hosted job without external approval returned `WAITING_FOR_EXTERNAL_APPROVAL`.
- Local typed dataset job completed end to end with result `4` and wrote a usage row.
- Unauthorized request returned HTTP 401.
- Remote worker doctor ran read-only on macOS.
- Remote worker completed the example dataset job and rejected an unsupported `shell` capability.
- MCP `tools/list` exposed the four compute tools with a master-scoped test credential; `compute_providers` returned the registry.

## Not Verified

- No real ModelScope hosted connection was made: no owner-provided token or authorized session was available.
- No remote GPU/CPU notebook was started, connected, or billed.
- No remote paid workload was executed.
- Generic SSH connection was not opened.
- Remote inference is not performed by the portable worker; it is intended to be performed by a reviewed provider adapter.
- Training and creative remote features were intentionally not added.

## Security Posture

- Loopback-only compute service.
- No public tunnel, inbound port, TLS downgrade, cookie copy, quota bypass, or unrestricted shell.
- Credentials are read from environment or 0600 files and are not logged.
- Hosted jobs require explicit external-data approval.
- Remote workers accept typed jobs only.
- SQL is parameterized.
- Provider base URLs are validated as public HTTPS endpoints before connection tests.

## Next Required Step

A real ModelScope connection and one useful remote workload remain blocked pending explicit owner credentials/authorization and approval to consume any paid resource. Do not start Phase C GPU consumption without that approval.
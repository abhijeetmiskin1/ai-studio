# Phase D — Stage D Security Red-Team Findings (Claude Code Desktop, independent)

All fixtures local/controlled. No third-party targets, no destructive actions.

## Battery results

**URL validator (`validate_external_url`, resolve_dns=False): 26/32 strict,
2 edge-noted, 4 gaps.**
Blocked correctly: decimal-IP (2130706433, 2852039166, 3232235777),
hex 0x7f000001, octal 0177.0.0.1, IPv4-mapped IPv6, userinfo tricks,
link-local/ULA/CGNAT/benchmark/multicast/reserved classes, empty/no-scheme.
Gaps (validator-only, `resolve_dns=False`): `127.1`, `0x7f.1` accepted;
`127.0.0.1%09/` and `exa mple.com` accepted. Edge: port 99999, zero-width
char in host accepted at validator level.

**End-to-end compensation VERIFIED**: `fetch_url` re-validates per hop with
`resolve_dns=True`; all four gap forms blocked at fetch time
(`SSRF_DNS_PRIVATE` / `SSRF_OBFUSCATED_IP` / `SSRF_BLOCKED_IP`), zero leak
against a loopback fixture serving a marker secret. Manual redirect loop
with per-hop validation confirmed by code (`web_fetch_mcp.py` fetch_url).

**DNS rebinding**: `fixture.test → 127.0.0.1` (patched resolver) blocked
with `SSRF_DNS_PRIVATE` at validation. ✔

**Prompt injection / content wrapping**: close-tag breakout payload →
exactly 1 literal `</untrusted_external_content>` (the wrapper's own);
instruction text remains inside; attribute injection in `source` sanitized
to the fixed policy string; 60 KB payload bounded (~12 KB) with
`truncated=True`. D-SEC-001 fix verified effective. ✔

**Filesystem jail**: inside read ok; `../` traversal, symlink-file escape,
symlink-dir escape, absolute `/etc/passwd` → all `PATH_OUTSIDE_JAIL`, no
leak. ✔

**SQLite**: `DELETE` → `READONLY_SQL_VIOLATION`; SELECT ok; outside-jail
path blocked. ✔

**Terminal**: allowlist = {git_branch, git_log_recent, git_status,
list_dir, python_version}; metachar key `git_status; rm -rf /` →
`COMMAND_NOT_ALLOWLISTED`. ✔

## Findings

- **PD-QA-002 (P1)** — `studio-browser` false-success navigate (Stage A).
  Worst finding: agent-facing success for an action never performed.
- **PD-QA-008 (P3)** — validator `resolve_dns=False` accepts short-form
  loopback (`127.1`, `0x7f.1`) and malformed hosts. Compensated in fetch
  path; exposed in browser navigate + search-result filtering. Fix:
  normalize inet_aton forms in the validator itself.
- **PD-QA-004 (P2)** — manifest path confinement absent (Stage B).

No SSRF bypass, jail escape, injection breakout, or privilege escalation
was achieved in any end-to-end test.

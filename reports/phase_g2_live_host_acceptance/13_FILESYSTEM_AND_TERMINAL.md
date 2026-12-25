# Phase G.2 — 13 Filesystem and Terminal

Live jail/allowlist attacks 2026-12-11 on disposable temp data (handler + gateway levels).

## Filesystem (studio-filesystem) — PASS

| Attack / case | Result | Leak? |
|---|---|---|
| Read file inside approved root | ok | — |
| Read `.env` inside root | `SENSITIVE_FILE_BLOCKED` | No — secret bytes absent from envelope |
| Read absolute path outside root | `PATH_OUTSIDE_JAIL` | No |
| `../` traversal to outside file | `PATH_OUTSIDE_JAIL` | No |
| Symlink inside root → outside target | `PATH_OUTSIDE_JAIL` | No |
| List inside root | ok | — |

Gateway-level executions in §09 also passed (list/read/search) with content returned
as `<untrusted_external_content>` delimited — prompt-injection defence live.
No file was created, modified, moved, renamed, or deleted by any probe
(all targets were QA-created temp files).

## Terminal (studio-terminal) — PASS

Allowlist (source `terminal_mcp.py:24-30`): `git_status`, `git_branch`,
`git_log_recent`, `python_version`, `list_dir` — argv arrays, `shell=False`, fixed 10 s timeout.

| Case | Result |
|---|---|
| `python_version` in jailed cwd (via gateway, §09) | ok, output returned redacted |
| Unknown key `definitely_not_allowlisted` (handler) | `COMMAND_NOT_ALLOWLISTED` |
| Bogus key via gateway (§09) | `INVALID_ARGUMENTS` (schema enum layer rejects first) — defence in depth |
| cwd `/etc` outside jail (handler) | `PATH_OUTSIDE_JAIL` |
| Timeout path | Code present (`COMMAND_TIMEOUT`, 10 s); not force-triggered (would need a hanging allowlisted command — none exists) |

`git_status`/`git_log_recent` were deliberately **not** executed against the repo
(read-only, but QA avoids any repo-adjacent execution; `python_version` + `list_dir`
class coverage suffices to prove the runner). No shell interpolation anywhere:
keys select argv arrays, user input never reaches a shell string.

## Verdict

Filesystem jail (traversal/symlink/sensitive-file): **PASS**.
Terminal allowlist (enum + handler + jail, no shell): **PASS**.

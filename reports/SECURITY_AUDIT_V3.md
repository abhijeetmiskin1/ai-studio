# Security Audit V3

Independent-style verification of the implementation, not the previous reports.
Probe results: `reports/SECURITY_PROBES.json` (18/18 pass).

## 1. Automated probes

| Probe | Expectation | Result |
|---|---|---|
| status without token | 401 | PASS |
| wrong bearer token | 401 | PASS |
| mutation without `X-Studio-Request` | 403 | PASS |
| `Host: evil.example:17801` | 421 | PASS |
| `Origin: http://evil.example` | 403 | PASS |
| valid Host control | 200 | PASS |
| `/api/outputs/../../etc/passwd` | 400 | PASS |
| encoded `%2e%2e%2f` traversal | 400 | PASS |
| symlink in outputs → `/etc/passwd` | 404 (`O_NOFOLLOW`) | PASS |
| model id `x' OR 1=1--` | 400 | PASS |
| model id `../../etc/passwd` | 400 | PASS |
| capability `shell` | 400 | PASS |
| missing job output | 404 | PASS |
| unknown API path | 404 | PASS |
| 300 KB body | 400/413 | PASS |
| image width 99999 | job FAILED by validation | PASS |
| 8 concurrent submissions | all COMPLETED, consistent queue | PASS |

## 2. Manual verification

| Item | Result |
|---|---|
| Token file permissions | `-rw-------` (0600) |
| Secret patterns in `logs/` | 0 hits |
| MCP tool surface | no shell/exec/subprocess tool (single match is a comment) |
| Output confinement | `O_NOFOLLOW` + `dir_fd` for `/api/outputs` and `/api/job-output` |
| Path confinement (RAG) | realpath under `$HOME`, deny-list (`.ssh`, `.aws`, `.gnupg`, Keychains, `.env*`), 40 MB cap |
| SQL safety | every statement is a literal with bound parameters; no dynamic column names |
| Command execution | worker uses fixed argv arrays and validated values; no `eval`, no shell interpolation of payloads |
| Cancellation | SIGTERM then SIGKILL to the owned child only; lock and lease released |
| Stale locks | pid/age check, reclaim event |
| Worker crash | `RUNNING` → `INTERRUPTED` on restart; leases expire by TTL |
| Rollback | archive verified to contain `config/studio.json` (check 1015) |
| Launcher | AppleScript calls `ai-studio start`; token is never in argv, URL or logs |

## 3. Host header and DNS rebinding

V3 adds an explicit `Host` allowlist (`127.0.0.1:17801`, `localhost:17801`,
`[::1]:17801`) and an `Origin` allowlist for mutations. A page on another origin
cannot issue authenticated mutations even if it reaches loopback: it lacks the
session cookie (SameSite=Strict) and the `X-Studio-Request` header, and a foreign
`Host` is rejected with 421.

## 4. Residual risks (unchanged or newly stated)

1. **Port 1234 bypass** — any local process can use LM Studio directly. The
   studio cannot enforce scheduling there. Documented in RESOURCE_MANAGER_V3.
2. **Application firewall disabled** — pre-existing; System Settings → Network →
   Firewall. Not changed by the studio.
3. **Bearer token in a file** — 0600 but readable by your user session. Keychain
   would be stronger; not implemented.
4. **Model licences** — most existing LM Studio models remain `UNVERIFIED`; no
   licence was assumed.
5. **Prompt injection** — RAG wraps context as untrusted data and instructs the
   model to ignore embedded instructions, but this is mitigation, not a
   guarantee. No tool-execution loop exists for local model output.
6. **MCP write tools** — they only enqueue jobs; they cannot unload, delete or
   execute. A compromised client could still queue expensive work.

## 5. Corrections to earlier audits

- V1's "nothing outside `~/AI-Studio` changed" was wrong: the mlx-audio venv was
  modified for Kokoro (+53 packages, torch). Freeze snapshots exist in
  `logs/mlx_audio_freeze_before.txt` and `_after.txt`; Qwen3-TTS re-verified after.
- V2's structured-JSON retry masked a real race; V3 fixes it with leases.

## 6. Not performed

- No fuzzing of the HTTP parser.
- No third-party penetration test.
- No TLS (loopback only, plain HTTP by design).

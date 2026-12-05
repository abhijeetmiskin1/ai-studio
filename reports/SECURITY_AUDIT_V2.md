# Security Audit V2

Date: 2026-11-28. Machine: macOS 26.3, M5 Pro, 24 GB.

## 1. Verified controls

| Control | Result | Method |
|---|---|---|
| API bound to loopback | PASS | `lsof` shows `127.0.0.1:17801` |
| Dashboard bound to loopback | PASS | `127.0.0.1:17800` (legacy static), UI served by API on 17801 |
| LM Studio bound to loopback | PASS | started with `--bind 127.0.0.1`, no CORS |
| Authentication required | PASS | `GET /api/status` → 401 without token |
| CSRF protection | PASS | mutation without `X-Studio-Request` → 403 |
| Session cookie flags | PASS | `HttpOnly; SameSite=Strict; Path=/` |
| Token file permissions | PASS | `config/api_token` is `-rw-------` (0600) |
| No shell endpoint | PASS | API has no subprocess; worker uses fixed argv lists |
| Path confinement (outputs) | PASS | `O_NOFOLLOW` + `dir_fd`, name regex, realpath check |
| Path confinement (RAG) | PASS | realpath under `$HOME`, deny-list, 40 MB cap |
| Secret leakage in logs | PASS | pattern scan of `logs/` → 0 hits |
| Cancellation | PASS | SIGTERM/SIGKILL to owned child only |
| Crash recovery | PASS | RUNNING → INTERRUPTED; stale lock reclaimed by pid/age |
| Rollback | PASS | `ai-studio backup` archive + `rollback` |
| No startup services | PASS | no LaunchAgent |

## 2. macOS protections (observed, not modified)

| Control | State |
|---|---|
| SIP | enabled |
| FileVault | On |
| Application firewall | **disabled (State = 0)** |

The application firewall is pre-existing and was not changed (requires admin).
**Official location:** System Settings → Network → Firewall → switch on.
Alternative supervised procedure: `sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on`
— do not run this without your own approval.

## 3. Correction to the previous audit log

The V1 report stated that nothing outside `~/AI-Studio` and
`~/.local/bin/ai-studio` was modified. That was inaccurate: installing the Kokoro
dependencies modified the **existing MLX-Audio uv tool environment**
(`~/.local/share/uv/tools/mlx-audio`), adding 53 packages including torch (599 MB)
and spaCy. The transaction log now records this explicitly, and freeze snapshots
exist (`logs/mlx_audio_freeze_before.txt` / `_after.txt`). Qwen3-TTS was re-tested
afterwards and still works. Reverting to the previous environment is possible by
reinstalling that tool from the saved freeze file.

No other out-of-tree change has been identified.

## 4. Supply chain

| Item | Source | Size | Note |
|---|---|---|---|
| whisper-large-v3-turbo-asr-fp16 | mlx-community | 1.3 GB | downloaded this session |
| Kokoro-82M-bf16 | mlx-community | 743 MB | downloaded this session |
| flux2-klein-4b-mflux-q4 | mflux-community | 4.62 GB | Apache-2.0 per repo metadata; downloaded this session |
| pypdf | PyPI | ~3 MB | in `environments/rag` |
| misaki[en] + en_core_web_sm | PyPI / spaCy | ~600 MB incl torch | added to mlx-audio venv |

All downloads are under the 10 GB approval threshold. No `trust_remote_code`.
No cracked or commercial software. Licences for the pre-existing LM Studio models
remain `UNVERIFIED` and are recorded as such — no licence was assumed.

## 5. Prompt-injection surface

- Model output never becomes a command. No tool-execution loop exists between a
  local model and the shell.
- MCP tools are typed; generative calls only enqueue jobs.
- RAG text is retrieved as data, not instructions; the UI renders it as text.
- Documents and web content are treated as untrusted input by policy.

## 6. Residual risk

1. Application firewall disabled (user action).
2. LM Studio has no authentication of its own; loopback-only mitigates, but any
   local process can use it. CORS stays off.
3. The API token is a bearer secret in a file; anyone with your user session can
   read it. Keychain would be stronger and is a future improvement.
4. Static estimates can be wrong; admission is advisory to the OS.
5. `peak_memory_mb` under-reports engine memory for chat jobs.
6. Reduced-refusal models are available but are not wired to tools or files.

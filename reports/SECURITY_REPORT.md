# Security Report

Scope: the local AI studio set up on 2026-11-28. This documents controls, what was checked, what failed, and residual risk. It does not claim the machine is malware-free.

## 1. macOS protections (observed)

| Control | State | Method |
|---|---|---|
| System Integrity Protection | **enabled** | `csrutil status` |
| FileVault | **On** | `fdesetup status` |
| Application firewall | **disabled (State = 0)** | `/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate` |
| Gatekeeper / XProtect | not modified | no changes made |

The application firewall being off is a pre-existing condition. It was **not** changed by this work (changing it needs administrator rights and is a user decision). Recommendation: enable it in System Settings → Network → Firewall. Because all studio services bind to loopback, the lack of the app firewall does not expose them to the LAN, but it does remove a defence-in-depth layer for other apps.

## 2. Network exposure

| Service | Bind | Verified |
|---|---|---|
| LM Studio server | 127.0.0.1:1234 | `lsof` shows loopback only |
| Studio dashboard | 127.0.0.1:17800 | `lsof` shows loopback only |

- LM Studio was started with explicit `--bind 127.0.0.1`, and no `--cors` (cross-origin access stays off).
- The dashboard server binds the literal `127.0.0.1` and performs no writes or inference.
- No tunnels, no LAN sharing, no `0.0.0.0` bindings were introduced.
- Pre-existing listeners on this machine (AirPlay 5000/7000, cc-switch 15721, Docker 8080/8081/3000, Android emulator 5554/5555) were left untouched.

## 3. Secrets

- A pattern scan of `~/AI-Studio/{logs,registry,benchmarks}` for `sk-…`, `hf_…`, `ghp_…`, `AKIA…` found **no matches**.
- No API keys or tokens were written into prompts, logs, reports or registry entries.
- LM Studio holds an `hfDownloadToken` in its own settings file; its value was never read, printed or copied.
- No new secrets were created, so no Keychain entries were needed. Future adapters must use Keychain.

## 4. Supply chain

| Component | Source | Version | Action |
|---|---|---|---|
| LM Studio | lmstudio.ai (existing install) | app + CLI | reused, not upgraded |
| llama.cpp Metal | bundled with LM Studio | 2.83.0 (2.67.0 also present) | left as selected |
| MLX NAX runtime | bundled with LM Studio | 1.14.0 | available, not forced |
| MFlux | uv tool | 0.24.0 | reused |
| MLX-Audio | uv tool | mlx 0.32.5 | reused |
| Hugging Face CLI | Homebrew | 2.4.0 | reused |
| Z-Image Turbo Q4 | huggingface.co/mflux-community | rev f427e257… | reused; 11 files checksum-verified |
| Qwen3-TTS | huggingface.co/mlx-community | cached | reused |
| Whisper turbo | huggingface.co/mlx-community | downloaded | new, ~1.3 GB |
| Kokoro 82M | huggingface.co/mlx-community | downloading | new, in progress |

Notes:
- `trust_remote_code` was never enabled. No remote model code was executed.
- The `Tongyi-MAI/Z-Image-Turbo` partial download was **not** resumed (32.8 GB original), per instruction.
- **Licences were not verified for the existing models.** The registry records `license: UNVERIFIED` deliberately rather than guessing. Before any redistribution or commercial use, verify each model card.

## 5. Agent / execution safety

- The dashboard never executes commands; it renders a status file written by the CLI.
- The CLI acts only on services it owns (dashboard, refresher, LM Studio server it started). `ai-studio stop` explicitly refuses to touch an LM Studio server unless `--unload-external` is passed.
- No unrelated process was killed. The emulator, Docker, Java, browsers and the user's own apps were left running even though they are the main memory consumers.
- Model-generated code was written to `quarantine/` and **inspected by a human-readable review** before execution; the test harness was authored separately from the model output.
- Two security hooks blocked early drafts of scripts (SSRF via dynamic URLs; subprocess/command-injection patterns). Both were legitimate: the final scripts use fixed loopback hosts, fixed path allowlists, and no dynamic command construction.

## 6. Residual risk

1. Application firewall disabled (pre-existing; user action required).
2. Model licences unverified for 7 of 8 LM Studio models.
3. The LM Studio server has no authentication. Loopback-only mitigates this, but any local process or browser page with local network access can reach it. Keep CORS off.
4. The Heretic/uncensored models reduce refusals; they must not be granted tool or filesystem autonomy. None are wired to tools in this setup.
5. `~/AI-Studio` is plain files under the user's home, protected by normal POSIX permissions and FileVault, not by an additional sandbox.

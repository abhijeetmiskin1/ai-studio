# AI Studio Remote Access Security Architecture

## 1. Defense-in-Depth Controls
| Control | Implementation | Verification |
|---|---|---|
| Loopback-by-default | `HOST = "127.0.0.1"`, `REMOTE_ENABLED = False` unless `AI_STUDIO_REMOTE_ENABLED=1` | Verified in `studio_api.py` & `gateway.py` |
| Host & Origin allowlist | Strict `ALLOWED_HOSTS` (`421`) & `ALLOWED_ORIGINS` (`403`) + `X-Studio-Request: 1` CSRF guard | Verified in `studio_api.py` |
| Token storage | SHA-256 hash only in `api_clients.token_sha256`; raw token shown once | Verified in `device_auth.py` & `test_central_platform.py` |
| Anti-spoofing | `X-Studio-Client` strictly ignored for scoped tokens; identity bound to DB `client_id` | Verified in `test_central_platform.py` |
| Credential rotation & revocation | Instant `POST /api/v1/devices/{id}/rotate` & `/api/clients/{id}/revoke` -> old token `401` | Verified in `test_central_platform.py` |
| Rate limiting | Per-client sliding-window RPM (`429` + `Retry-After`) | Verified in `test_central_platform.py` (3 ok, 4th `429`) |
| Upload safety | 100 MB cap, sanitized filename, MIME + magic-byte check, `O_NOFOLLOW`, per-client folder | Verified in `test_central_platform.py` (spoof -> `400`) |
| Metadata-only audit | `request_logs` records IDs, endpoints, timing, status — never prompts or bearer tokens | Verified in `device_auth.py` |

## 2. Recommended Remote Transport
Never expose raw HTTP `:17802` to the public internet. Bind to a private Tailscale/WireGuard interface (`AI_STUDIO_BIND_HOST=100.x.y.z`) or terminate TLS via Tailscale Serve / Caddy in front of `127.0.0.1:17802`.

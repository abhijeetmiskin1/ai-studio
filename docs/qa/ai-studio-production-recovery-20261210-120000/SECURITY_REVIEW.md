# Security Review

**Scope:** Part A changes in `scripts/ai-studio`, `scripts/studio-lib.sh`, `scripts/studio_api.py`, and `scripts/job-worker`.

## Security Invariants Verified

1. **Loopback-Only Binding Preserved**: `studio_api.py` continues to bind `127.0.0.1:17801` by default (`AI_STUDIO_REMOTE_ENABLED=0`). `Host` and `Origin` allowlists remain strictly enforced.
2. **Authentication & CSRF Protection Preserved**: Unauthenticated requests to `/api/*` return `401`; all mutating endpoints still require `X-Studio-Request: 1` plus a valid Bearer token or HttpOnly `SameSite=Strict` session cookie.
3. **Strict Path Confinement Preserved**: When `vision` receives a filesystem path (without `image_b64`), `job-worker` still enforces `confine "$vimg" "$OUTROOT"` (verified by negative test rejecting `/etc/passwd` with exit code `22`).
4. **Validated Inline Vision Input (`image_b64`)**: `studio_api.py` enforces strict base64 decoding (`validate=True`), decoded size bounds (`1..196608` bytes, within `MAX_BODY = 262144`), and a strict MIME allowlist (`image/png`, `image/jpeg`, `image/webp`, `image/gif`; rejects `image/svg+xml` with `400`).
5. **No Persistent Temp Fixture Leakage**: Inline `image_b64` is never written to `outputs/`, and temporary request JSONs under `logs/jobs/{id}.request.json` are deleted immediately after job execution.
6. **Zero Unrelated Process Termination**: Both `cmd_api_start` (port conflict) and `cmd_api_stop` (stale/recycled PID) verify process identity (`studio_api.py`) before acting, refusing to kill unrelated processes.
7. **Zero Secret Exposure**: No token file contents were viewed, logged, or embedded in any code, test, or QA document.

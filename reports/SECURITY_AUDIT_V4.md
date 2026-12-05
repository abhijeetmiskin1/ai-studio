# Security Audit V4

Scope: the V4 additions (calculator service, managed gateway, sandboxed code
execution, vision, music service) plus a full regression of V3 controls.

## 1. New surfaces and their controls

| Surface | Port | Auth | Notes |
|---|---|---|---|
| Calc service | 127.0.0.1:17806 | bearer + `X-Studio-Request` | single-threaded, 3 s alarm, 32 KB body |
| Gateway | 127.0.0.1:17807 | bearer | heavy lock, admission, lease |
| ACE-Step server | 127.0.0.1:8001 | none | local music runtime; only accepts loopback |
| Code sandbox | n/a | n/a | `sandbox-exec`, no network, no home reads |

All bind loopback. `lsof` confirms `127.0.0.1` only for 17806 and 17807; 8001 was
started with `--host 127.0.0.1`.

## 2. Calculator safety (verified)

Rejected by the parser and by tests:

| Input | Result |
|---|---|
| `__import__('os').system('id')` | `function not allowed` |
| `open('/etc/passwd').read()` | `function not allowed` |
| `(1).__class__` | `disallowed expression element: Attribute` |
| `2**999999` | `exponent out of bounds` |
| `(lambda: 1)()` | rejected |
| `[x for x in range(3)]` | rejected |
| `'a'*3` | rejected (string literal) |
| `1/0` | `division by zero` |

No `eval`, `exec`, `sympify` or `parse_expr`. Bounds: 512 chars, 200 nodes,
depth 40, exponent 10 000, 4096-bit integers, 3 s CPU.

## 3. Code execution isolation (verified)

Profile: `allow default`, `deny network*`, `deny file-write*` with a single
writable subpath, `deny file-read* (subpath "/Users/abhijeetmiskin")`.

Probe results inside the sandbox:

- read API token → **blocked**
- read Keychain → **blocked**
- open TCP socket → **blocked**
- write outside the work dir → **blocked**
- write/read inside the work dir → allowed
- `/etc/hosts` readable (noted limitation)

The work dir is `/private/tmp/ai-studio-cv*`, and generated code is deleted after
the run. This is hardening, not a formal sandbox; `sandbox-exec` is deprecated.

## 4. Gateway controls

- Unauthenticated request → **401** (verified).
- While the lock is held, a request returns **429** with `Retry-After` after a
  5 s bounded wait (verified).
- Every request inserts a job row, takes a lease and releases it in `finally`.
- Model ids validated (`..`, charset); body capped at 256 KB.
- It is opt-in: `:1234` remains untouched.

## 5. Regression of V3 controls

`reports/SECURITY_PROBES.json` re-run: **18/18 pass** — auth, CSRF, Host,
Origin, plain/encoded/symlink traversal, SQL-shaped model ids, oversize bodies,
invalid parameters, concurrent submissions.

Additional V4 checks in `ACCEPTANCE_RESULTS_V4.json`: calc rejects code
execution (2003), gateway auth (2009), gateway lock contention (2010), calc
service loopback-only (2016), codegen static rejects dangerous imports (2007).

## 6. Supply chain

| Component | Source | Size | Licence |
|---|---|---|---|
| ACE-Step 1.5 runtime | github.com/ace-step/ACE-Step-1.5 @ v1.5.0 | repo | MIT |
| turbo DiT | mlx-community (reused) + ACE-Step config | 4.79 GB | MIT (repo) |
| VAE | ACE-Step/Ace-Step1.5 | 337 MB | MIT (repo) |
| Qwen3-Embedding-0.6B | ACE-Step/Ace-Step1.5 | 1.19 GB | UNVERIFIED |
| torch/torchaudio/torchvision | PyPI | ~1.5 GB venv | BSD-style |

No CUDA packages were installed (the repo's cu128 pins were filtered out); no
`trust_remote_code` was enabled by us for arbitrary models — the ACE-Step loader
uses it for its own bundled code, which we reviewed only at the level of the
loader call.

## 7. Token handling

- Studio token remains a 0600 file, never passed in argv or URLs.
- The launcher uses `ai-studio start`; no token on the command line.
- Calculator service requires the same bearer token.
- No secret appeared in logs (pattern scan: 0 hits).
- The user was **not** asked to paste any token into chat for Stable Audio; the
  instructions say to run `hf auth login` locally.

## 8. Residual risks

1. ACE-Step server on 8001 has **no authentication**. It binds loopback only,
   but any local process can submit generation tasks. Start it only when needed
   (`ai-studio music start`) and stop it afterwards.
2. `/etc` and other system files remain readable inside the code sandbox; only
   the home directory is denied.
3. The gateway is opt-in and not a replacement for `:1234`; clients that bypass
   it are not scheduled (documented).
4. Model licences for most pre-existing LM Studio models remain UNVERIFIED.
5. `sandbox-exec` is deprecated by Apple; a future macOS may remove it.

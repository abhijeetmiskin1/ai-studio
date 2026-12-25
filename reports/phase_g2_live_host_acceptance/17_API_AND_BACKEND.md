# Phase G.2 — 17 API and Backend

Live probes 2026-12-11 against `127.0.0.1:17802` (Studio API PID 1166, running since
2026-12-08). Token values never printed; the candidate's own token files were used
as bearer credentials only.

## Listener map (direct `lsof`, this audit)

| Port | Service | Listener |
|---|---|---|
| 17802 | Studio API | PID 1166 Python (LISTEN) |
| 17809 | Calculator | 1 listener |
| 17810 | Compute Fabric | 1 listener |
| 17817 | Managed gateway | **none** — UI DOWN claim correct |
| 8484 | Shuttrr daemon | **none** — daemon absent (MCP child process ≠ daemon) |
| 8001 | ACE-Step | none — UI DOWN correct |
| 8188 | ComfyUI | none — UI OFFLINE correct |
| 1234 | LM Studio | **none** — UI UP claim **FALSE** (G2-UI-001) |

## Endpoint behaviour

| Request | Result |
|---|---|
| `GET /` (no token) | 200 |
| `GET /healthz` (token) | 200 `{"ok":true,"worker":true,"lock":"free"}` |
| `GET /api/v1/health` (token) | 404 `unknown path` (route is `/healthz`; UI Phase-0 probe naming noted, not a defect) |
| `GET /api/capabilities` (token) | 200, 7,431 B capabilities document |
| `GET /api/whoami` (master token) | 200 — client `local`, scopes `["*"]`, `master:true` |
| `GET /api/whoami` (mcp_client_token) | 200 — client `candidate-compute`, scopes `compute:execute, compute:read, jobs:read, status:read` (drives §07's 17-tool list) |
| `GET /api/jobs` (token) | 200, 38,681 B job ledger |
| No token on `/api/capabilities`, `/api/v1/models` | 401 |
| Bad token on health route | 401 |

Auth is enforced in both directions (missing and invalid bearer both rejected);
scoped tokens exist and are honoured server-side (the 17-tool filter is the API's
own scope decision flowing into the MCP server — end-to-end consistent).

The running API belongs to this project (PID 1166 `scripts/studio_api.py` lineage,
token files under `candidate/config/` authenticate successfully). No duplicate
service was started; no config changed.

## Verdict

API/backend: **PASS** — loopback-only, token auth + scopes enforced, worker healthy.
One UI-side falsehood (LM Studio UP) is a display defect (G2-UI-001), not an API defect.

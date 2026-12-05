# AI Studio Native 1.1.0 — Release Report

Released 29 November 2026 · MacBook Pro M5 Pro, 24 GB · macOS 26.3 arm64

## Release

| Item | Value |
|---|---|
| Installed app | `~/Applications/AI Studio.app` |
| Version | **1.1.0** (build 2) |
| Binary | arm64, ad-hoc signed, 7.8 MB bundle |
| Backend | existing V4 services on 127.0.0.1 (17801 API, 17806 calc, 17807 gateway, 8001 music) |
| Models | 14 preserved; none downloaded, replaced or retrained |
| Self-test | **13/13** from the installed bundle |

Not notarised and not Developer ID signed. No clocks, memory limits, SIP, Gatekeeper, FileVault, XProtect or networking settings were changed.

## What shipped

**Live Models** — resident state from the LM Studio runtime plus registry-only creative runtimes, so all 14 installed models are visible. One-click load, one-click lease-aware per-model unload, request cancel, stop generation, lease expiry, queued/waiting jobs, memory headroom. Unload refuses while a lease is held and never stops a running generation.

**Usage analytics** — persistent SQLite ledger (`usage_events`) with range presets (today, yesterday, 7/30/90 days, this/last month, lifetime, custom), hour/day/week/month buckets, comparisons against the prior equal period, Swift Charts for requests, tokens, latency and by-model, per-model and per-capability tables, request inspector and CSV/JSON export.

**Model detail** — five tabs: Overview, Live, Usage, Performance, Configuration. The Usage tab resolves registry IDs to the runtime identifiers actually present in the ledger (e.g. `mflux-community/z-image-turbo-mflux-q4` → `z-image-turbo`).

**Attribution** — named API clients with 256-bit tokens stored only as SHA-256 digests, one-time token reveal, last-used timestamps, revocation. Studio API and managed gateway requests carry the client name; direct port 1234 calls are explicitly documented as unattributable. Master token appears as “AI Studio (master)”.

**Interface** — three themes (Classic Gold default, Silver Professional, RGB Intelligence) with persistence, sidebar reorganisation (Control Center / AI Workspace / System) with remembered collapse state, global quick-model toolbar menu, 24 pt status bar (connection, loaded, leases, running/waiting, gateway, music, theme, version), expanded menu-bar item with today's usage and per-model unload, and adaptive 2/6/20 s polling.

**Backend fixes** — per-model unload endpoint and worker path; operational `model_load`/`model_unload` jobs excluded from usage accounting (removed 22 historical rows: 119 → 97 events, token totals unchanged).

## Verification evidence

| Check | Result |
|---|---|
| Installed self-test | 13/13 (token, health, mode, models, registry, calculator, jobs, outputs, bundle ID, ledger, coverage, clients, themes) |
| Ledger persistence | survived API and worker restarts |
| Bucket consistency | day/week/month each total 97 requests |
| Exact token match | job `282f0c59043f`: ledger 20 total / 3 output = runtime 17 prompt + 3 completion |
| Named client attribution | “Test Agent”: 1 request, 20 tokens, 5 s inference |
| Revocation | named token 200 before revoke, **401 after** |
| Gateway identity | named token GET `/v1/models` 200, `last_used_at` written; gateway stopped after test |
| Per-model unload | job `ae88448f689e` COMPLETED with payload `{"model":"z-image-turbo"}` |
| Model detail | OCR confirms all five tabs; z-image Usage shows 32 requests, 20 completed, p95 14 s |
| Themes | three palettes; OCR/pixel sampling shows distinct warm, neutral and blue-tinted surfaces |
| Idle footprint | 131 MB RSS, 0.0% CPU after 26 s |
| Screenshots | 8 genuine window captures at 2360×1536, OCR-verified |

Screenshots (real windows, not mockups):

- [01-live-models-gold.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/01-live-models-gold.png)
- [02-usage-gold.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/02-usage-gold.png)
- [03-live-models-silver.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/03-live-models-silver.png)
- [04-usage-rgb.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/04-usage-rgb.png)
- [05-model-library-gold.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/05-model-library-gold.png)
- [06-api-server-gold.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/06-api-server-gold.png)
- [07-model-detail-usage.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/07-model-detail-usage.png)
- [08-installed-overview.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/08-installed-overview.png)

## Usage coverage and accuracy

- **Tracking starts:** 2026-11-28T14:27:41Z (ledger creation); history before that was not recoverable.
- **Events:** 97. **Exact runtime token events:** 23. **Total tokens:** 2,248 (1,138 input, 1,110 output, 0 reasoning).
- **Latency:** p50 4.0 s, p95 13.0 s (inference only).
- Backfilled events are marked `source=backfill` and `measurement=partial`; tokens are never estimated. Duration-only records carry no token count.
- Load/unload control jobs are not usage and are excluded.
- Direct calls to LM Studio on port 1234 bypass the Studio scheduler and are not counted or attributed.

## Cold smoke investigation (165 s)

Job `c911279fa707`:

```
14:35:04 created
14:35:07 defer 1  admission 6,266 MB < 7,182 MB   retry 10 s
14:35:17 defer 2  admission 6,758 MB              retry 20 s
14:35:39 defer 3  admission 6,758 MB              retry 30 s
14:36:10 defer 4  admission 6,512 MB              retry 40 s
14:36:51 defer 5  admission 7,004 MB              retry 50 s
14:37:41 admitted est=6,670 MB headroom=7,741 MB
14:37:41 started
14:37:48 completed
```

**157 s of the 164 s was admission backoff; inference was 7 s.** The earlier 12-minute smoke was the macOS Keychain consent hang, fixed by making the token file authoritative with Keychain as mirror.

## Install, rollback and schema

The install was staged, signature-verified, then swapped; the previous bundle was retained. Schema changes are additive (`jobs.client`, `usage_events`, `api_clients`, indexes). The database snapshot was taken **before app install but after the additive migration**, so it already contains the new tables and the 1.1 usage history at that moment.

Rollback:

1. App only: copy `backups/AI Studio.app.1.0.0.20261129_215340` back to `~/Applications/AI Studio.app`.
2. Database: restore `backups/studio.db.pre-1.1.0.20261129_215340` only if you accept losing usage changes made after 21:53; it is not a pre-migration schema.
3. Config: `backups/studio-config_20261129_215340.tar.gz`.

Backend scripts (`studio_api.py`, `job-worker`, `gateway.py`, `studio_db.py`, schema) are outside the app bundle; reverting the app does not revert the schema. The V1.0 app remains compatible with the additive schema.

## Limitations (stated, not hidden)

- No live 1.1 chat smoke: the 9B model required 7,182 MB admission while 4,792 MB was available. Chat call paths were verified in 1.0 and remain unchanged.
- Gateway usage-event insertion was not exercised with a resident model; gateway identity/auth was verified. No fake inference was used to fill the chart.
- CSV/JSON export uses `NSSavePanel`; encoding was reviewed but the save panel was not driven headlessly.
- Screenshots were captured and OCR-verified. I could not perform a human-style aesthetic judgement because this model has no image input; no claim of visual perfection is made.
- Ad-hoc signature only. Gatekeeper may require explicit approval on another Mac; no notarisation is claimed.

## Stopped

No new models, downloads, training, video, 3D, engine replacement or public exposure. Development stops at 1.1.0.

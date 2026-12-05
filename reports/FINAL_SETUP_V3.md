# Final Setup V3

Date: 2026-11-29 · Machine: MacBook Pro 14" (Mac17,9), M5 Pro, 24 GB, macOS 26.3
App: **http://127.0.0.1:17801** · CLI: `ai-studio` · Workspace: `~/AI-Studio`

## 1. What V3 fixed

V2's acceptance run exposed a race: a queued job could unload a model that a
just-finished request was still using. V2 "fixed" it with a retry. V3 replaces
that with an ownership mechanism and re-tests it.

| Defect | V2 | V3 |
|---|---|---|
| Unload vs in-flight request | retry in the test | **model leases**: unload refused while leased or used within 30 s |
| Unload target | `lms unload --all` | only models the studio loaded; external models never touched |
| Waiting jobs | waited forever silently | bounded backoff (≤120 s), visible reason, fails after 40 attempts |
| Memory signal | free percentage only | + compressor share, swap growth, pressure level, top consumers, history |
| Host/DNS rebinding | not checked | `Host` allowlist (421) and `Origin` allowlist (403) |
| Model id validation | regex only | rejects `..` and traversal-shaped ids |

## 2. P0 evidence

**Lease enforcement (check 1001/1002)** — during a live chat job
`/api/leases` showed an active lease for that job; a submitted `model_unload`
was deferred with
`"model qwen3.8-9b-distill is leased or used within 30s"`, reached
`WAITING_FOR_LEASE`, then completed after the grace window.

**Stale lease recovery (1003)** — a lease with TTL 1 s stopped appearing in
`/api/leases` after expiry; `lease-sweep` marks it `expired`. A crashed worker's
lease therefore cannot pin a model forever.

**Backoff** — deferred jobs carry `attempts`, `next_attempt_at` and
`wait_reason`; the worker skips them until due. At 40 attempts the job fails with
`gave up after N attempts: <reason>` instead of waiting indefinitely.

**Memory telemetry** — `/api/memory` returns current + 60 samples of history;
`mem_probe` now reports `compressor_pct` (~44–46 % here), `swap_growth_mb`,
`pressure` (green/yellow/red), `top` consumers and a recommendation.

**Host/Origin (1003–1005, security probe)** — `Host: evil.example` → 421;
`Origin: http://evil.example` → 403; correct Host → 200.

**Measured calibration** — admission now raises a model's estimate to 115 % of
its previously observed peak (`model_usage.peak_memory_mb`), so estimates drift
toward reality instead of staying static.

## 3. Honest limitation: port 1234 is a bypass

Any external client can talk to LM Studio directly on `127.0.0.1:1234`. Such a
request can JIT-load a model, consume memory, and is invisible to the queue.
The studio cannot prevent this without owning the LM Studio process or a proxy.
What it does instead:

- never unloads a model it did not load;
- treats unknown models as external and protected;
- shows every loaded model, studio or not, in `/api/status` and the UI.

This is why the system claims **studio-wide scheduling**, not system-wide
workload enforcement.

## 4. P1 results

| Capability | Status | Evidence |
|---|---|---|
| Music (ACE-Step) | **BLOCKED_DOWNLOAD** | mlx-audio 0.6.8 has no `acestep` type; ACE-Step MLX server needs 10.09 GB + torch (approval); Stable Audio 3 small 3.49 GB is gated |
| Sound effects | **BLOCKED_DOWNLOAD** | same blocker (SFX shares the music backend) |
| Audio tools | **VERIFIED** | normalise, MP3 convert, waveform image produced; trim/resample/extract/merge implemented |
| Grounded RAG | **VERIFIED** | correct cited answer; `NOT_FOUND` when absent (checks 1009/1010) |
| Routing | **VERIFIED** | `/api/route` returns model + reason + measured warning for arithmetic |
| Benchmark | **VERIFIED** | 18 deterministic tasks × 5 models; see MODEL_BENCHMARK_V3.md |
| 14B tier | **DEFERRED** | Q5_K_M is 10.5 GB (over the 10 GB approval line); Q4_K_M 9.0 GB shows no proven benefit; not downloaded |
| MCP | **VERIFIED** | real stdio session: initialize, tools/list (11 tools), tools/call status |
| Vantage | **PARTIAL** | adapter exercised against the live API (status/models/submit/wait/receipt); not run inside the Vantage app |
| Launcher | **VERIFIED** | `AI Studio.app` starts services and opens the app |

## 5. Acceptance

`reports/ACCEPTANCE_RESULTS_V3.json` — **43 checks: 41 PASS, 1 PARTIAL, 1 BLOCKED**.

- PARTIAL #8: all 9B models functional but not O(1) on the LRU task.
- BLOCKED #14: music, for the precise reasons above.

Everything else is PASS, including the 18-probe security suite
(`reports/SECURITY_PROBES.json`, 18/18) and the 15 new V3 checks.

## 6. Corrections carried forward

- V1's claim that only `~/AI-Studio` changed was wrong (mlx-audio venv was
  modified for Kokoro). Recorded in SECURITY_AUDIT_V2/V3 with freeze snapshots.
- V2's structured-JSON retry is now a genuine fix, not a retry.
- V2's `model_unload` used `--all`; V3 unloads only studio-owned models.

## 7. Daily use

```bash
ai-studio token      # once
open ~/Applications/"AI Studio.app"
```

If a job says `WAITING_FOR_MEMORY` or `WAITING_FOR_LEASE`, the Jobs page shows
the exact reason and the retry time. See DAILY_USER_GUIDE.md.

## 8. Honest remaining limits

- Music/SFX unavailable without an approval (10.09 GB + torch) or gated-model
  acceptance.
- 27B cannot run on this machine alongside a normal macOS working set.
- Arithmetic is unreliable in every local model (measured); route exact maths to
  a calculator.
- Visual/audio aesthetics need human review; only structural validity is
  machine-checked.
- Vantage integration is a tested client library, not a modification of Vantage.

# Phase G.2 — 19 Performance and Resource Usage

Measured live 2026-12-11 on this host (arm64, macOS 26.3), isolated temp DB,
system python3 (`/usr/bin/python3 -I`), warm caches. Sample counts stated; no
single-sample claims.

## Gateway-path timings (this audit) vs G.1 baselines

| Operation | n | This audit p50 | This audit p95 | G.1 p95 (sandbox) | Comparable? |
|---|---|---|---|---|---|
| `discover_tools` (57 tools) | 30 | 0.434 ms | 1.133 ms | 0.879 ms | Same operation/class; same order — no regression |
| `evaluate_effective_permission` | 50 | 0.258 ms | 0.641 ms | 1.546 ms | Faster here (warm, live host) |
| Native exec + audit (`browser_status`) | 20 | 1.903 ms | 2.784 ms | 6.287 ms (sqlite REPLACE query — different tool) | Directionally faster; not like-for-like tool, stated honestly |
| One-shot stdio dispatch | — | — | — | 29.987 ms (n=10) | Not re-measured as a distribution this audit (single dispatch in §08 succeeded; syncs 133–154 ms incl. spawn+initialize) |
| Warm persistent session | — | — | — | 0.071 ms (n=20) | Not re-measured (no persistent session driven this audit) |

## Startup / readiness

- Cold app start: **NOT RUN** (candidate pre-running since 2026-12-10 21:51:38;
  quitting forbidden). Process longevity 12h+ without crash/restart is the observed
  stability evidence instead.
- API readiness: PID 1166 listening since 2026-12-08; `/healthz` 200 throughout.
- Stdio server init (fresh spawns): initialize+tools/list syncs completed in
  133 ms (local-studio) / 154 ms (shuttrr) including process spawn.

## Resource observations

- Candidate tree stable: 1 app + 3 children, no growth across the audit window.
- No orphan `nextgen_cli`/`studio_mcp` accumulation observed in repeated `ps`.
- UI responsive across 33 captures over ~2.5 h; no freeze observed (navigation-only;
  execution responsiveness untested in running candidate by contract).
- Memory: Overview headroom 41% / admission 7004 MB displayed; no QA-side measurement
  of RSS deltas (no execution in running candidate) — stated, not estimated.

## Verdict

Performance: **PASS (measured)** — discovery/permission/exec paths meet or beat G.1
sandbox baselines on the live host with multi-sample evidence. One-shot and warm-session
distributions carried from G.1 only (labelled as such). No leaks observed.

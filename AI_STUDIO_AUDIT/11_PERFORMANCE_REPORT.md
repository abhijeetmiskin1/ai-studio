# AI Studio Performance & Optimization Report

Updated: 2026-12-15T16:19:02Z

## Hardware Baseline
- **Machine:** Mac17,9 — Apple M5 Pro (18 cores), 24.0 GB unified memory
- **OS:** macOS 26.3 (Build 25D2125)
- **Disk:** 1.8 TiB APFS (`1382.9 GB` free)

## Measured SQLite Optimization (`candidate/registry/studio.db`)

| Metric | BEFORE | AFTER | IMPROVEMENT |
| --- | ---: | ---: | ---: |
| `studio.db` File Size | 26.34 MB | 4.81 MB | **-81.7%** |
| `request_logs` Row Count | 57,689 | 1,128 | **-98.0%** |
| `GROUP BY endpoint` Query p50 | 7.615 ms | 0.103 ms | **73.9× faster** |
| SQLite Integrity & WAL Mode | Audited | `integrity_check = ok`, `WAL`, `synchronous = NORMAL`, `busy_timeout = 15000` | Production-hardened |

# Phase K — 13 Reliability, Performance & Code Quality (§13 Phase J)

Static + isolated evidence only; no load tests against live services (§13 forbids).

| Area | Observation | Evidence / severity |
|---|---|---|
| App runtime health | PID 14997 stable over 2.5 h+ (etime 02:35:27, CPU 18.4%, RSS 180,688 KB at last sample); no crash observed during 41 captures | fresh `ps` (`raw/proofs_pk_final.txt`) — informational |
| Startup/shutdown | owner-launched; QA performed neither (forbidden). No orphan sweep performed by QA (no QA-spawned processes leaked: all probes exited; DDG/colab sync children terminated by hub teardown in temp DBs) | process table fresh |
| Subprocess lifecycle | duplicate `calc_service` processes (PID 1102 candidate :17809 + PID 28667 main-tree, no checked LISTEN) — hygiene observation | PK-OBS-003 (P4) |
| Timeouts/cancellation | Swift stdio 60 s throw-without-kill; HTTP 30 s + cancel; stdio Task-cancel not interruptible (file 09). Hub-side timeouts suite-covered | source |
| SQLite contention | candidate WAL byte-churn under runner suites with identical logical snapshot (`DB_PRESERVED: True`) — pre-existing checkpoint behaviour, honestly reported by runner | fresh runner |
| Version consistency | API skew Dec-8 process vs Dec-10 source (PK-CAP-404); UI "32 Workspaces" vs 31+Help (PK-UI-005); catalogue DDG protos stale (PK-MCP-001); model counts ×4 surfaces (PK-UI-004) | fresh |
| Build reproducibility | bundle rebuilt by owner 11:37 (exe hash changed vs Layer-6 PID 85328 capture, same version/build); frozen F.2 untouched + reverified | SHA-256 fresh |
| Test quality | runner isolation strong (per-suite temp DB + SHA guards); P4-10 environment-assumption defect (PK-TST-001); Swift F.2 row tests frozen binary by design (G2-REG-002) | file 14 |
| Dead/disconnected | dead `jobs(limit:80)` param; MFlux/MLX-Audio "UP" = on-demand posture not execution; GPU quota 36.0h honestly labelled hardcoded (pk_13) — disclosure good, capability absent | P4 observations |
| Hardcoded-as-live | Observability "canonical studio.db" label (PK-UI-006); Library subtitle vs all-Text list (PK-UI-007); Video READY claim display-only (pk_37) | P3/P4 |
| Positive honesty | 3D RUNTIME BLOCKED; Music STOPPED; Training no-checkpoint; Workflows "Not executed"; Downloads no-pause microcopy; Security boundaries incl. direct-:1234 disclosure; Usage ledger-scope microcopy | pk_18/21/28/32/34, UsageView:405 — recorded as strengths |

No performance claim is made beyond measured samples above. Memory/admission figures (44% free, 7741 MB) are UI-reported host values consistent across Overview/Performance screens, not QA-measured benchmarks.

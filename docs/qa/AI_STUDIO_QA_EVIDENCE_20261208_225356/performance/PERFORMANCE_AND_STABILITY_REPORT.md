# Performance & Stability Report — AI Studio v1.5.35 (FINAL)

- **App:** AI Studio v1.5.35 (build 1), bundle com.abhijeet.aistudio.native, adhoc arm64
- **Commit:** 738b4c2022148ca92fd1e40c22c08185bf328cf9 (main)
- **Rule:** measured values only; probe overhead itemized; no estimates presented as measurements.

## Measured (this QA)
- **Navigation heading-change probes (harness-inclusive):** Jobs 14221ms, API Server 14178ms, Chat 14160ms, Music Studio 14130ms, Calculator 14167ms, Settings 14213ms, Library 14152ms (7/7 completed; /tmp/qa_perfnav.py). **Interpretation (BUG-0018):** flat ~14.2s across unrelated screens = dominated by harness overhead (front_ai = 8 hide osascript calls + activate + frontmost + capture + Vision OCR per poll). True app navigation latency is **UNMEASURED**; do not quote 14s as app latency.
- **Launch latency:** UNMEASURED (app was already running; relaunching/killing the owner's app is prohibited in read-only QA). PID changed 690→12125 at ~02:36 IST during the long lock period (no crash report; cause unasserted).
- **Lifecycle (launch→navigate→close→relaunch→state):** PARTIAL — navigation across all 32 destinations executed repeatedly without crash; close/relaunch not executed (would disturb owner state).
- **RESOURCE SAMPLES (measured):** footprint 269.5MB (peak 349.9MB) at 23:29 IST pre-lock sample; CPU 4.8–6.3% in idle samples; 42–48 min cumulative CPU over the multi-hour session (mostly occluder-heavy automation, not app work). Headroom telemetry in screenshots: 72%→79% free, admission 14622MB, swap 1964MB, compressor 11%.
- **Stability:** no crash observed across ~35 stills captures + 7 video tours + 129 automated checks. The one hang (AX enumeration on Usage, BUG-0009) is narrow: main thread idle in run loop, coordinate UI responsive throughout.
- **Recording sizes:** REC-001 316.6MB/180.9s, REC-010 264.2MB/129.6s, REC-011 110.8MB, REC-002 98.9MB, REC-008 92.6MB, REC-013 73.1MB, REC-005 50.0MB (h264 @240fps capture; large by construction — noted for evidence-package handling).

## Automated-suite performance evidence (from executed suites)
- test_nextgen_integrations ComfyUI offline probe: 13.3ms response (in-test measure).
- calc conformance 41/41; scheduler 31 checks/23 tests OK; deep regression 16/16; kaggle pipeline 11/11; nextgen 30/30 — all exit 0 in ~2s total wall time (23:11:58–23:12:00 IST) on temp DBs. Total 129/129.
- Eval artifacts are all mock-generated with 0.0ms latency (runner.py:244-247) — no live-inference latency data exists; none fabricated here.

## Not measured
Cold launch, first-frame render, sustained inference throughput under load, memory growth over long sessions, battery/thermal. Each would require app relaunch, model loads, or long soak — outside read-only scope; listed as owner/Gemini follow-ups with the measurement method (BUG-0018).

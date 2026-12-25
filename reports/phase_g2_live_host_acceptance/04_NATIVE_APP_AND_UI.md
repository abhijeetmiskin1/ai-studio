# Phase G.2 — 04 Native App and UI Acceptance

Live GUI acceptance of the exact Phase F.2 candidate (PID 72436, already running since
2026-12-10 21:51:38; not relaunched — see `03_HOST_READINESS.md`). Method: PID-targeted
fronting (unix id 72436, verified before every capture/click), owner app hidden/restored
reversibly, sidebar row-Y clicks with fresh OCR measurement, double-capture with single
read of the second capture, filed by **observed content** (filenames proved unreliable;
one-screen lag occurred twice and was corrected by re-capture). No content-pane action
button, input, Load, Submit, Generate, Start, Refresh, Run-audit, Install, Uninstall,
tab, or settings control was pressed — the running candidate resolves to the canonical
DB, so execution through it is forbidden under §2 (see 03). Verdicts below judge
**display, navigation, and honesty of state**, not execution.

## Screen inventory

| # | Screen (observed) | Entry | Observed (key facts) | Verdict (display/nav) | Evidence |
|---|---|---|---|---|---|
| 00 | Overview | Sidebar top (default) | Attribution-proven (owner hidden). v1.5.35 badge, "Engine Online · Loopback Verified", Headroom 41%, Local MLX/GGUF 0 Loaded :1234 grey, header "No model" | PASS (display) | `screenshots/00_candidate_overview_attribution_proven.png` |
| 01 | Live Models | Sidebar row | "0 resident", 19 available, Load buttons present (none clicked), honest "No chat, vision or embedding model is resident" | PASS (display) | `01_live_models.png` |
| 02 | Jobs & Scheduler Queue | Sidebar row | "50 jobs", dual lanes 0 active, ledger rows incl. COMPLETED/FAILED history | PASS (display) | `02_jobs_queue.png` |
| 03 | Performance & Telemetry | Sidebar row | GREEN, FREE 41%, ADMISSION 7004 MB, SWAP 5210 MB, COMPRESSOR 12%, history charts | PASS (display) | `03_performance_telemetry.png` |
| 04 | Compute Fabric | Sidebar row | 6 providers (1 verified), nodes 4, GPU QUOTA 36.0 h labelled hardcoded default (unverified — honest label) | PASS (display) | `04_compute_fabric.png` |
| 05 | Dataset Lab | Sidebar row | "0 datasets", honest empty state, HF inspect not run | PASS (display) | `05_dataset_lab.png` |
| 06 | Experiments & Comfy | Sidebar row | 3 COMPLETED runs with IDs/dates; ComfyUI OFFLINE (OPTIONAL) honest | PASS (display) | `06_experiments_unsloth_comfyui.png` |
| 07 | Training Studio | Sidebar row | "MLX LM 0.32.2 runtime installed. No trainable checkpoint is present." honest | PASS (display) | `07_training_studio.png` |
| 08 | Workflow Studio | Sidebar row | 5-stage graph; every card badged "Not executed" — no false success | PASS (display) | `08_workflows.png` |
| 09 | Usage Analytics | Sidebar row | 34 requests, 20 completed / 6 failed / 8 cancelled, P50 13.00 s, P95 18.7 min | PASS (display) | `09_usage_analytics.png` |
| 10 | Observability Lab | Sidebar row | Local Only, 0 traces/spans/exported, honest empty state | PASS (display) | `10_observability_lab.png` |
| 11 | Evaluation Lab | Sidebar row | Registry 16, LIVE LOCAL MODELS 0 (consistent with LM Studio down), honest empty history | PASS (display) — notable for contradicting API Server UP claim | `11_evaluation_lab.png` |
| 12 | API Server & Scoped Clients | Sidebar row | Studio API :17802 UP, Calculator :17809 UP, Managed gateway :17817 DOWN, ACE-Step :8001 DOWN; **LM Studio :1234 claimed UP** (contradicts Phase 0 direct probes) | PARTIAL — endpoint list credible except LM Studio UP claim unresolved | `12_api_server.png` |
| 13 | Chat | Sidebar row | 10 conversations (historical), composer untouched, footer "0 loaded", "Gateway off — replies run as queued jobs" | PASS (display); inference NOT RUN (see 05) | `13_chat.png` |
| 14 | Developer & Verified Codegen | Sidebar row | Generate→AST→Sandbox→Repair loop described, prefilled prompt/test path untouched, Run not clicked | PASS (display) | `14_developer.png` |
| 15 | Video Studio | Sidebar row | FastMetal 5B READY badge, prefilled prompt untouched, Generate not clicked | PASS (display) | `15_video_studio.png` |
| 16 | Image Studio | Sidebar row | Create tab, empty prompt untouched, Generate not clicked, gallery thumbnails present | PASS (display) | `16_image_studio.png` |
| 17 | 3D Studio | Sidebar row | Both models badged RUNTIME BLOCKED (CUDA-only / macOS unsupported) — honest, no false READY | PASS (display) | `17_3d_studio.png` |
| 18 | Library | Sidebar row | "521 assets", list rows with byte sizes/dates, honest "Nothing selected" pane | PASS (display) | `18_library.png` |
| 19 | Voice Studio | Sidebar row | Qwen3-TTS READY·SERENA, prefilled text untouched, Generate not clicked, "No audio yet" | PASS (display) | `19_voice_studio.png` |
| 20 | Audio Editor | Sidebar row (lag-captured) | FFmpeg NORMALIZE, no input selected, Run/Import untouched | PASS (display) | `20_audio_editor.png` |
| 21 | Transcription Studio | Sidebar row | Whisper V3 Turbo, no file selected, Import/Transcribe untouched, English-only caveat shown | PASS (display) | `21_transcription.png` |
| 22 | Music Studio | Sidebar row | ACE-Step STANDBY, engine STOPPED honestly, Start/Generate untouched | PASS (display) | `22_music_studio.png` |
| 23 | Knowledge & Local RAG | Sidebar row | Collection "studio", no file selected, Index/Ask untouched, credentials-refused note | PASS (display) | `23_knowledge_rag.png` |
| 24 | Deterministic Calculator | Sidebar row | eval op, prefilled example `17*23+9` untouched, Compute not pressed, empty result area | PASS (display) | `24_calculator.png` |
| 25 | Model Library | Sidebar row | "19 models", visible rows all Idle, none selected, no Load clicked | PASS (display) | `25_model_library.png` |
| 26 | Downloads & Storage | Sidebar row | 11 cached: 10 COMPLETE + Tongyi-MAI/Z-Image-Turbo INCOMPLETE (honest); "Pause, resume and cancel are not exposed… intentionally absent rather than simulated" | PASS (display) | `26_downloads_storage.png` |
| 27 | Runtimes & Services | Sidebar row | "7/10 active"; Studio API/Dual-lane/Calculator/Compute UP; Managed gateway + ACE-Step DOWN + Start (not clicked); **LM Studio :1234 claimed UP** (same unresolved contradiction) | PARTIAL — same LM Studio UP claim | `27_runtimes_services.png` |
| 28 | Plugins & Integrations (Discover) | Sidebar row | Pill `10 plugins · 3 MCP` (PD-QA-009 successor behaviour visible at UI level); Web Reader v1.6.0, Web Search, GitHub **5 tools**, Filesystem **3 tools** — UI confirms code/G.1 counts; tab strip labels visible | PASS (display) | `28_plugins_integrations_discover.png` |
| 29 | Security & Boundaries | Sidebar row | Api Bind 127.0.0.1:17802, Filevault on, SIP enabled, Token Permissions -rw-------, Loopback Only true, Secret Pattern Hits 0, Lmstudio Bind 127.0.0.1:1234 (configured bind, not liveness); Run audit not clicked | PASS (display) | `29_security_boundaries.png` |
| 30 | Settings & Themes | Sidebar row (last row — proven) | Classic Gold selected, Light forced; model defaults displayed (qwen3.8-9b-distill ×2, gemma-4-12b-it-heretic, z-image-turbo); nothing changed | PASS (display) | `30_settings.png` |
| 31 | Plugins & Integrations (Discover, scrolled) | Content scroll | Terminal 1-tool + SQLite 3-tool cards (3-layer description) now visible; Install/Uninstall untouched | PASS (display) | `31_plugins_integrations_discover_scrolled.png` |
| 32 | Plugins & Integrations (Discover, continued) | Content scroll | Core Platform MCP (Canonical) card: description claims **36 tools** but meta line says **7 tools** — internal inconsistency flagged for catalogue reconciliation (15). Browser Session card honestly: "No Chromium engine is wired here" corroborating `engine_wired:false`. Brave OFFICIAL_EXTERNAL v2.0.0 | PARTIAL — catalogue count inconsistency (see 15) | `32_plugins_integrations_discover_continued.png` |

## Navigation completeness

- **Sidebar enumeration COMPLETE:** all rows visited and filed — CONTROL CENTER
  (Overview, Live Models, Usage, Observability Lab, Evaluation Lab, Compute, Training,
  Experiments & Comfy, Dataset Lab, Workflows, Performance, Jobs, API Server),
  AI WORKSPACE (Chat, Developer, Image Studio, Video Studio, 3D Studio, Library,
  Voice Studio, Transcription, Music Studio, Audio Editor, Knowledge, Calculator),
  MANAGEMENT (Model Library, Downloads, Runtimes, Integrations, Security, Settings).
  Settings proven last: Down-arrow (key 125) from Settings + fresh labels showed no new rows.
- **Integrations internal tabs NOT visually inspected:** Installed, MCP Servers,
  Connected Accounts, Permissions, Activity, Developer. Tab-strip labels were seen in
  capture 28 only. Attempts to reach the tab strip failed honestly: AX-wheel scroll-up
  had no effect (SwiftUI limitation, proven by identical capture); heading-click +
  PageUp scrolled further down. Attempts stopped per §30 (do not loop indefinitely);
  these tabs are covered by backend/catalogue probes in steps 6–9 instead and classified
  **NOT RUN (visual)** — never converted to PASS.
- Row-Y sidebar clicks with fresh OCR measurement + double-capture were reliable;
  Up-arrow (126) proven ineffective for sidebar selection (Down 125 works). Two
  one-screen lags occurred and were caught by single-read verification before filing.

## Findings from this phase

| ID | Severity | Finding |
|---|---|---|
| G2-BASE-001 (from 01) | Minor | Candidate plist/UI version string is 1.5.35 while bundle folder is named 1.7.0-phaseF2. UI and plist agree with each other; identity mismatch vs assignment expectation. Executable hash matches expected exactly, so testing continued without normalizing. |
| G2-UI-001 | Medium (unresolved) | API Server (12) and Runtimes (27) screens claim LM Studio `127.0.0.1:1234` **UP**, contradicting Phase 0 direct probes (no process/listener) and the app's own Evaluation/Live Models/Overview state (0 resident/loaded). Security screen's `Lmstudio Bind` is a configured-bind field, not liveness. Direct re-probe queued in step 10; UI claim NOT accepted as backend fact. Possible stale/cached endpoint status — a false-success-class defect if probe confirms down. |
| G2-UI-002 | Low | Core Platform catalog card (32) internally inconsistent: description "36 tools" vs meta "7 tools". To be reconciled against live `tools/list` in step 7. |
| G2-UI-003 | Info (positive) | Honest-state behaviour is consistently good: Workflows "Not executed", 3D "RUNTIME BLOCKED", Music STOPPED, ComfyUI OFFLINE, Downloads INCOMPLETE item, no-checkpoint training notice, empty states everywhere say so. No false success observed in any display state. Browser card honestly states no Chromium engine is wired (32). |

## Not assessed in this phase (by contract)

- Cold-start latency / launch timing (candidate pre-running; quitting forbidden) — NOT RUN.
- Resize behaviour, keyboard-only flows beyond arrow navigation, VoiceOver audit —
  NOT RUN (coordinate/AX methods only captured what they captured; not claimed).
- Backend-disconnect error state — NOT induced (no artificial outages, §19).
- Any submit/execute workflow through the running candidate — forbidden (canonical DB);
  backend chain proven on isolated copies in steps 6–8, UI leg classified NOT RUN.

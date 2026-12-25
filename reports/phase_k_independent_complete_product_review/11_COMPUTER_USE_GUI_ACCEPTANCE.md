# Phase K — 11 Computer Use / GUI Acceptance (§11 Phase H)

**Capture identity (all 41):** PID 14997, bundle `AI Studio 1.7.0.app` build 2, exe `710f2322…`, driver `/tmp/g2_gui.py` region `-R86,30,1180,763` (2360×1526 Retina), acceptance = rc0 + fresh mtime + >50K + frontmost==14997 after unlink. Screen UNLOCKED. **Navigation-only**: no mutating control operated (Compute/Send/Run/Generate/Load/Start/Run Suite/Export/Index/Ask/theme edits all NOT clicked). Every file below was **content-verified by sequential single Read** — intent filenames that mismatched content are recorded by verified content. Manifest times/sizes: `raw/proofs_pk_final.txt`.

## Manifest (filename → verified content)

| File | Time (IST) | Verified screen | Notes |
|---|---|---|---|
| pk_00_current.png | 13:29 | Live Models | "0 resident", "19/19" card vs "Available 12" list |
| pk_01_scrolled.png | 13:32 | Live Models (dup posture) | Load/Details visible, not clicked |
| pk_02_integrations.png | 13:35 | Integrations | badge text source-dependent (PK-UI-003) |
| pk_03_model_library.png | 13:35 | Model Library | "19 models / 19 of 19" |
| pk_04_chat.png | 13:34 | Chat | pre-existing honest failure "empty assistant response"; Send NOT clicked |
| pk_05_evaluation.png | 13:34 | Evaluation Lab | "REGISTRY MODELS 16", "LIVE 0", "0 runs" |
| pk_06_sidebar_scrolled.png | 13:34 | Evaluation Lab (dup) | Run Suite not clicked |
| pk_07_collapsed_control.png | 13:34 | Evaluation Lab, **CONTROL CENTER collapsed** | genuine collapsed-state proof (13 hidden) |
| pk_08_restored.png | 13:35 | Model Library, sidebar expanded | restored-state capture |
| pk_09_jobs.png | 13:42 | Jobs | badge "50 jobs" (=LIMIT 50, file 10); rows match candidate top IDs |
| pk_10_jobs_rowclick.png | 13:43 | Jobs (identical) | row-click `pt 600 500` → still "Select a job" (coordinate-caveated) |
| pk_11_current.png | 13:45 | Jobs (dup of pk_09) | — |
| pk_12_overview.png | 13:48 | Overview | card claims "**32 Workspaces**" (PK-UI-005); topology honest |
| pk_13_compute.png | 13:46 | Compute Fabric | 6 providers; GPU quota "36.0h hardcoded default, unverified" honest label |
| pk_14_api_server.png | 13:48 | API Server | UP/DOWN exactly matches fresh lsof |
| pk_15_usage.png | 13:48 | **Evaluation Lab** (misnamed-by-intent) | dup of pk_05; do not cite as Usage |
| pk_16_usage.png | 13:51 | Usage Analytics | 43 requests — proven candidate ledger (file 10) |
| pk_17_observability.png | 13:51 | Observability Lab | Local Only 0/0/0; "canonical studio.db" label false-under-scratch (PK-UI-006) |
| pk_18_training.png | 13:51 | Training Studio | "MLX LM 0.32.2 … No trainable checkpoint is present" honest |
| pk_19_experiments.png | 13:51 | Experiments & Comfy | VALIDATED pill **pre-existing** (QA clicked nothing); Comfy OFFLINE honest |
| pk_20_dataset.png | 13:51 | Dataset Lab | "0 datasets", honest empty state |
| pk_21_workflows.png | 13:52 | Workflow Studio | 5 stages, all "Not executed" honest |
| pk_22_performance.png | 13:52 | Performance & Telemetry | GREEN; 44%/7741MB/7515MB/32% consistent w/ Overview |
| pk_23_developer.png | 13:52 | Developer & Codegen | loop claims; Run not clicked; LM-off blocks Generate |
| pk_24_library.png | 13:52 | Central Media Library | "541 assets" all-Text candidate JSON (PK-UI-007) |
| pk_25_voice.png | 13:52 | Voice Studio | Generate not clicked; honest EN-only microcopy |
| pk_26_collapsed.png | 13:52 | **Voice Studio (dup of pk_25)** | intent≠content; NOT collapse proof |
| pk_27_transcription.png | 13:52 | Transcription Studio | Transcribe not clicked |
| pk_28_music.png | 13:55 | Music Studio | engine STOPPED honest; Start/Generate not clicked |
| pk_29_audio.png | 13:53 | Audio Editor | normalize, no input; Run not clicked |
| pk_30_knowledge.png | 13:53 | Knowledge & Local RAG | Index/Ask not clicked |
| pk_31_calculator.png | 13:53 | Deterministic Calculator | `17*23+9` prefilled; Compute NOT clicked (§2) |
| pk_32_downloads.png | 13:54 | Downloads & Storage | "11 cached" HF inventory; honest no-pause microcopy |
| pk_33_runtimes.png | 13:54 | Runtimes & Services | "6/10 active"; ported rows match lsof; 10th row below fold unclaimed |
| pk_34_security.png | 13:54 | Security & Boundaries | Audit card IO-presented (Firewall `disabled` displayed); Run audit not clicked |
| pk_35_settings.png | 13:56 | Settings & Themes | defaults displayed; **no edits** |
| pk_36_image.png | 13:55 | **Music Studio (dup of pk_28)** | intent≠content; NOT Image Studio |
| pk_37_video.png | 13:54 | Video Studio | FastMetal READY = UI claim; Generate not clicked |
| pk_38_threed.png | 13:54 | 3D Studio | both **RUNTIME BLOCKED** honest |
| pk_39_reexpanded.png | 13:54 | **Image Studio** | corrects earlier "uncaptured" note; gallery = historical artifacts |
| pk_41_scrollup.png | 13:56 | **Music Studio (dup)** | intent≠content |

pk_40 was never created (Overview restore NOT_FOUND after scroll) — honestly absent; Overview already captured as pk_12.

## Coverage & defects observed

All **31 sidebar destinations + Settings** freshly captured (Help screen itself never captured — footer-only, optional). Screen-level honesty is generally strong (blocked/offline/empty states labelled). Defects: PK-UI-001 Jobs detail selection (narrowed, file 10); PK-UI-002 "50 jobs" badge = LIMIT not total; PK-UI-003 Integrations badge drift; PK-UI-004 model counts 19/16/12/11-cached; PK-UI-005 Overview "32 Workspaces" vs 31+Help; PK-UI-006 Observability hardcoded DB label; PK-UI-007 Library "541 assets" vs all-Text list. Prior Layer-7 P3s (Chat "View job" no-op, "Details" disclosure) were **not re-operated** (mutating-adjacent clicks forbidden §2; pk_04 shows collapsed Details observed only).

## Recordings

**0 recordings created or claimed.** Driver captures stills only; no genuine continuous walkthrough was produced. Status: NOT VERIFIED — exact limitation: stills-only capture tooling + §2 navigation-only constraint. No stills were composited into a fake recording.

## Method hazards (for future QA)

Driver `BAD` filter (`/tmp/g2_gui.py:44`) blocks `goto Music Studio`; OCR truncates leading letters ("mage Studio"); sidebar y-coords drift with scroll; intent filenames ≠ content in 5/41 cases (pk_15/26/36/41 + pk_11 dup). Sequential-Read verification is mandatory — applied to all 41.

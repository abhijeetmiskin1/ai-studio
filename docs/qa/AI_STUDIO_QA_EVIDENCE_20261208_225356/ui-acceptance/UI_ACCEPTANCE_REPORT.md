# UI Acceptance Report — AI Studio v1.5.35 (FINAL)

- **App:** AI Studio v1.5.35 (build 1), bundle com.abhijeet.aistudio.native, adhoc arm64
- **Commit tested:** 738b4c2022148ca92fd1e40c22c08185bf328cf9 (main)
- **Method:** Real running installed app; coordinate/AX clicks with frontmost-gated region captures (`screencapture -R86,30,1180,763`, 2x Retina 2360x1526); every frame identity-verified by Vision OCR heading (crop 500,60,900,320 + 500,250,1400,450) and single-image visual reads for ambiguous frames. No feature is marked PASS on UI presence alone (assignment rule).

## Coverage
- **35 filed screenshots** (screenshots/SCREENSHOT_INDEX.csv, 35 rows): all **32 sidebar destinations** captured and heading-verified + launch frame + 2 corroborating variants (UI-002b AX-click Overview, UI-012 redo Live Models).
- Destinations verified: Overview, Live Models, Usage, Observability Lab, Evaluation Lab, Compute Fabric, Training Studio, Experiments/Unsloth/ComfyUI, Dataset Lab, Workflows, Performance & Telemetry, Jobs, API Server, Chat, Developer, Image Studio, Video Studio, 3D Studio, Library, Voice Studio, Transcription, Music Studio, Audio Editor, Knowledge, Calculator, Model Library, Downloads, Runtimes, Integrations, Security, Settings, Help.
- Empty states captured (not treated as failures): Observability (0 traces), Evaluation (0 runs), Dataset Lab (0 datasets), Downloads (0 cached snapshot), Live Models (0 resident).
- Nested tabs/dialogs: NOT captured beyond top screens (no dialog was opened; opening file pickers/management dialogs risks mutating state in read-only mode). Error-state screens: none forced (forcing errors would require state mutation or service shutdown; not attempted).
- Resized windows (min-width, collapsed sidebar): NOT captured — window geometry was never altered in read-only mode; recorded as a limitation, not a pass.

## Recordings cross-reference
7 genuine tours in recordings/ (REC-001, 002, 005, 008, 010, 011, 013 Complete with frame verification; REC-003/004/006/007/009/012 Blocked with reasons in RECORDING_INDEX.csv). REC-001's first frame is Help & Shortcuts (sidebar was scrolled; tour clicks proceed Jobs→Library).

## UI findings (defects filed separately)
- Jobs table JOB column wraps IDs vertically per character fragment — BUG-0008 (Reproduced).
- Overview pipeline card claims "24 Workspaces" vs 32 actual destinations — BUG-0013 (Unconfirmed; Help screen's own service map is accurate).
- AX `entire contents` traversal hangs on Usage screen (3 reproductions) — BUG-0009 (Reproduced); coordinate clicks unaffected.
- Sidebar does not respond to synthesized scroll events — BUG-0016 (Reproduced); keyboard focus inconsistent.
- Cmd+K shows no visible palette in REC-013 samples — BUG-0017 (Unconfirmed).
- Evaluation Lab header overstates Inspect AI/Promptfoo binding — BUG-0001 (Reproduced).
- Compute Fabric honestly labels GPU quota "hardcoded default, unverified" (positive honesty evidence).

## Verdict contribution
UI surface: 32/32 destinations reachable and capturable. Functional acceptance per feature is in AI_STUDIO_FEATURE_INVENTORY.md / FEATURE_STATUS_MATRIX.csv and does NOT follow from screenshots alone.

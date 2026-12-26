# AI Studio — Visual Quality Audit (All 32 Destinations)

**Date:** 2026-12-09  
**Source Evidence Audited:** Original read-only QA screenshots (`docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/screenshots/UI-002` through `UI-042`, excluding quarantined `UI-022-jobs.png`) paired with SwiftUI source inspection across all 32 `Workspace` destinations.

---

## 1. Visual Defects Discovered & Fixed

| # | Affected View(s) | Original Screenshot Evidence | Root Cause | Fix Applied | Commit / Status |
|---|---|---|---|---|---|
| 1 | **All Hero Header Views** (`TabVisuals.swift`) | `UI-011`..`UI-042` | `WorkspaceHeroHeader` lacked vertical height constraint, causing ~400px vertical blowout on several workspaces | Constrained `WorkspaceHeroHeader` layout & padding in `TabVisuals.swift` | Fixed (`df11261`) |
| 2 | **Chat Workspace** (`ContentView.swift`) | `UI-024-chat.png` | `FloatingAssistant` orb overlapped the bottom-right Chat Send button | Added bottom-right clearance/offset for `FloatingAssistant` in `ContentView.swift` | Fixed (`df11261`) |
| 3 | **Model Library** (`ModelLibraryView.swift`) | `UI-036-model-library.png` | MLX models mislabeled as other runtime, table columns truncated, hardcoded `"fourteen"` string | Fixed MLX runtime attribution, widened columns, replaced hardcoded count with dynamic model count | Fixed (`df11261`) |
| 4 | **Overview** (`VisualsAndBots.swift`) | `UI-011-overview.png` | Hardcoded `"24 Workspaces"` badge despite 32 sidebar destinations (`BUG-0013`) | Replaced with `"\(Workspace.allCases.count) Workspaces"` (`32 Workspaces`), verified by `SWIFT-7` | Fixed (`d4eb343`) |
| 5 | **Integrations (MCP)** (`ManagementViews.swift`) | `UI-039-integrations.png` | No visible per-server approval state or toggle (`BUG-0005`) | Added `APPROVED`/`UNAPPROVED` `StatusPill` and `Approve`/`Revoke` action button per MCP server | Fixed (working tree) |
| 6 | **Voice Studio** (`VoiceAndAudioViews.swift`) | `UI-030-voice-studio.png` | `Picker("Language", ...)` `.frame(width: 110)` clipped `"en"` to `"e"` | Widened Language picker to `.frame(width: 135)` | Fixed (working tree) |
| 7 | **Transcription Studio** (`VoiceAndAudioViews.swift`) | `UI-031-transcription-studio.png` | `Picker("Language", ...)` `.frame(width: 130)` clipped `"English"` to `"En..."` | Widened Language picker to `.frame(width: 165)` | Fixed (working tree) |
| 8 | **Observability Lab** (`NextGenLabsViews.swift`) | `UI-014-observability-lab.png` | `OTel Spans` KPI card detail `"request · route · gen_ai · tool"` wrapped to 2 lines, making it taller than its 3 sibling KPI cards | Shortened detail to `"request · route · gen_ai"` so all 4 KPI cards align evenly on 1 line | Fixed (working tree) |
| 9 | **Evaluation Lab** (`NextGenLabsViews.swift`) | `UI-015-evaluation-lab.png` | Subtitle overstated direct Inspect AI / Promptfoo binding (`BUG-0001`) | Updated subtitle to `"Studio Native benchmarks bound to MODEL_REGISTRY.json (optional Inspect AI & Promptfoo CLI detection)"` | Fixed (`d4eb343`) |

---

## 2. Visual Verification Boundary (Honesty Statement)

Because the macOS sandbox blocks `osascript` / System Events / WindowServer (`error -10827` `kLSNoExecutableErr`), post-fix live GUI screenshots could not be captured from inside the sandbox. All 9 visual fixes are verified in compiled `arm64` SwiftUI code (`AI Studio 1.5.35.app`, SHA-256 `06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f`) and ready for the 60-second owner visual spot-check in Terminal.

# AI Studio — Before / After Visual Review

**Date:** 2026-12-09  
**Before Baseline:** Original read-only Claude QA screenshots (`docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/screenshots/`).  
**After Candidate:** Compiled & signed `native/AIStudio/build/AI Studio 1.5.35.app` (`SHA-256 06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f`).

| Area | Before (QA Screenshot) | After (Code-Verified Remediation) | Owner Spot-Check Target |
|---|---|---|---|
| **Hero Headers** | `UI-011`..`UI-042`: Excessive vertical expansion (~400px) pushed primary controls below the fold | `TabVisuals.swift`: Compact constrained hero banner keeps primary controls immediately visible | Open Overview, Chat, Eval Lab |
| **Chat Send Control** | `UI-024-chat.png`: Floating Assistant orb overlapped bottom-right Send button | `ContentView.swift`: Repositioned/cleared floating orb so Send button is unobstructed | Open Chat, click Send |
| **Model Library** | `UI-036-model-library.png`: MLX runtime mislabeled, truncated columns, hardcoded `"fourteen"` | `ModelLibraryView.swift`: Accurate MLX labels, widened columns, dynamic count | Open Model Library |
| **Overview Count** | `UI-011-overview.png`: Stale `"24 Workspaces"` | `VisualsAndBots.swift`: Dynamic `32 Workspaces` (`SWIFT-7` verified) | Open Overview |
| **Voice Studio** | `UI-030-voice-studio.png`: Language picker clipped `"en"` -> `"e"` | `VoiceAndAudioViews.swift`: Picker widened `110 -> 135pt` | Open Voice Studio |
| **Transcription Studio** | `UI-031-transcription-studio.png`: Language picker clipped `"English"` -> `"En..."` | `VoiceAndAudioViews.swift`: Picker widened `130 -> 165pt` | Open Transcription Studio |
| **Observability Lab** | `UI-014-observability-lab.png`: `OTel Spans` KPI card wrapped to 2 lines, taller than sibling cards | `NextGenLabsViews.swift`: Detail trimmed to 1 line (`"request · route · gen_ai"`) | Open Observability Lab |
| **Integrations (MCP)** | `UI-039-integrations.png`: No approval pill or Approve/Revoke control | `ManagementViews.swift`: Explicit `APPROVED`/`UNAPPROVED` badge + `Approve`/`Revoke` button | Open Integrations |

**Honest Note:** Live "After" PNGs cannot be captured from inside the macOS sandbox due to WindowServer/System Events restriction (`error -10827`). After running the owner spot-check checklist, screenshots can be dropped into `docs/release/AI_STUDIO_COMPLETE_ENGINEERING_ACCEPTANCE_20261209/after-screenshots/`.

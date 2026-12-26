# AI Studio — Design System & Layout Conventions

**Date:** 2026-12-09  
**Platform:** Native macOS SwiftUI (`arm64`)

## 1. Core Surface & Component Hierarchy

- **Theme Tokens (`Theme`):** Consistent dark/light semantic tokens (`Theme.background`, `Theme.surfaceSunken`, `Theme.separator`, `Theme.textPrimary`, `Theme.textSecondary`, `Theme.accent`, `Theme.success`, `Theme.warning`, `Theme.failure`, and visualization palette `vizCyan`, `vizBlue`, `vizPurple`, `vizGreen`, `vizAmber`, `vizRose`).
- **Workspace Headers (`WorkspaceHeroHeader`):** Standardized top banner with SF Symbol badge, two-stop gradient accent, concise title + 1-line subtitle, status badge pill, and optional trailing action controls. Constrained vertical height prevents hero blowout.
- **KPI Grid (`LazyVGrid` + `Metric`):** Adaptive 168pt minimum column width with 10pt spacing. All KPI `detail` strings are kept to a single line (~24–28 characters max) to preserve uniform card heights across rows.
- **Section Containers (`SectionCard`):** Consistent card grouping with title, optional subtitle, 14pt vertical rhythm, and 18–20pt outer scroll padding.
- **Action Buttons:** `GoldButtonStyle` reserved strictly for the primary action per card; `QuietButtonStyle` for secondary/refresh/inspect actions.
- **Pickers & Form Controls:** macOS `Picker` widths must accommodate label + popup chevron + longest option without truncation (minimum `135pt` for 2-letter language codes, `165pt` for full language names like `"English"`/`"Marathi"`).
- **Status Pills (`StatusPill`):** Uppercase monospace/rounded micro-badges (`APPROVED`, `UNAPPROVED`, `RUNNING`, `STOPPED`, `OFFLINE (OPTIONAL)`, `PASS`, `FAIL`) paired with semantic colors.
- **Floating Overlays (`FloatingAssistant`):** Positioned with explicit clearance away from bottom-right primary send/submit controls.

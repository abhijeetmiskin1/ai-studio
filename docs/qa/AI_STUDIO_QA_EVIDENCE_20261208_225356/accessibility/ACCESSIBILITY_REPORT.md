# Accessibility Report — AI Studio v1.5.35 (FINAL)

- **App:** AI Studio v1.5.35 (build 1), bundle com.abhijeet.aistudio.native, adhoc arm64
- **Commit:** 738b4c2022148ca92fd1e40c22c08185bf328cf9 (main)
- **Scope reached:** Live AX enumeration (window 1), coordinate keyboard probes, REC-013 keyboard tour. VoiceOver itself was NOT enabled (enabling assistive tech is an owner system setting; not changed in read-only mode).

## Verified positives
- Sidebar exposes 34 AXButtons (x=101, w=210) with AXSelected state; element clicks navigate correctly (idx2 Overview, idx3 Live Models proven with heading text).
- Help screen documents keyboard shortcuts (⌘K palette, ⌘R refresh, ⌘N new chat, ⌥⌘U unload) — UI-042.
- Status bar/footer state (Online, loaded count, headroom) is consistent across all 35 captures.

## Defects / risks
- **AX hang (BUG-0009, High, Reproduced):** `entire contents of window 1` hangs indefinitely (~0 CPU) when Usage is displayed — reproduced 3x (ax_nav v1 >120s, v2 watchdog 45s at idx4+idx5, ax_clickonly single traversal at idx4). An assistive-technology client enumerating the tree can wedge on this screen. Coordinate clicks work, so this is an AX-tree responsiveness defect, not a total freeze.
- **Sidebar scroll (BUG-0016, Medium, Reproduced):** synthesized scroll events (up/down, with/without mouse move) never move the sidebar; off-screen destinations unreachable by scroll. Arrow-key selection worked inconsistently (moved selection in one probe — Voice→Live Models jump observed; failed to advance in the walk script when focus was in-page).
- **Double-selection artifact (observation):** AX reports AXSelected=true on both the clicked row and idx6 persistently. Unverified whether artifact or real double highlight on that row; visually single selection observed in screenshots. Recorded, not filed as a bug.
- **⌘K palette (BUG-0017, Low, Unconfirmed):** no visible palette in REC-013 samples after ⌘K on Calculator.
- **Not tested:** VoiceOver traversal order, labels/values coverage, contrast ratios, Dynamic Type/zoom, Reduce Motion, dark-mode rendering captures, full keyboard-only completion of a task. Window resizing and sidebar collapse were not performed (read-only geometry preservation).

## Verdict contribution
Accessibility: PARTIAL. Core AX structure exists and element activation works, but the Usage-screen AX hang and sidebar scroll/keyboard-focus inconsistencies are live risks for AT users.

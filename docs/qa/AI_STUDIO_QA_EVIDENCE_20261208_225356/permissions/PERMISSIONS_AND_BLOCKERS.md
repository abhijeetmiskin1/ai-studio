# Permissions & Blockers
- macOS lock screen ENGAGED ~23:30 IST 2026-12-08 (owner Touch ID/password required). Blocks: remaining 16 destination screenshots, nested/resized states, all REC-001..013 recordings, VoiceOver/keyboard a11y pass, screencapture -v feasibility. Owner action: unlock Mac and re-run capture loop (scripts in /tmp: qa_capture_all4b.sh pattern + /tmp/ocr_head verification).
- Screen Recording permission: UNVERIFIED (screencapture stills worked pre-lock; -v never tested).
- AX enumeration hang on Usage is an app defect (BUG-0009), not a QA permission issue.
- CAUTION suites NOT run by design (read-only): security_audit.py (mutates live server), bench_suite.py (needs loaded model, ~18 requests). DO-NOT-RUN: acceptance_api.py, acceptance_v3.sh, acceptance_v4.sh (canonical DB writes / service restarts / GPU loads). Owner-window items.
- Occluder apps hidden during capture via AX visible=false (Gemini, Music, VantageVisualTarget) — reversible, none quit/killed; may have been left hidden. Music/Gemini window state after lock is owner's to restore.
- No credentials were read, printed, or included in evidence. API token file never opened.


## Update — 2026-12-09 (recapture completed)
- Owner unlocked the Mac (twice) and directed retry ("Try again"). All 32 destinations captured; 7 tours recorded. Display was held awake with a reversible `caffeinate -u -t 3600` during sweeps only (no persistent setting changed; stopped at end).
- Screen Recording permission: PROVEN sufficient (region stills + `screencapture -v` video both work). The earlier blockers were occlusion + lock screen, not TCC.
- VoiceOver: still NOT enabled (owner system setting; not changed). AX enumeration used instead; Usage-screen AX hang is BUG-0009.
- Remaining permission/owner items: run CAUTION suites (security_audit.py, bench_suite.py) in an owner window; decide on deleting the quarantined privacy-sensitive legacy UI-022; restore any occluder windows left hidden (Gemini/Music/Vantage*/ChatGPT/Claude/ZCode/Brave were hidden reversibly, never quit).
- Unexplained observation preserved: AIStudio PID changed 690→12125 ~02:36 IST during lock period; no crash report; backends unchanged. Not attributed.

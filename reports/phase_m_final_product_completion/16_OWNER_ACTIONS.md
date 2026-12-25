# Phase M — 16 Owner Actions

All shell blocks below are comment-free `zsh` commands ready to paste into Terminal outside the sandbox.

## Step 1 — Build New Phase M Release Candidate (Preserves Frozen `AI Studio 1.7.0.app`)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
AI_STUDIO_APP_NAME="AI Studio 1.7.0-phaseM-rc.app" bash native/AIStudio/Packaging/build_app.sh
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" -c "Print :CFBundleVersion" "native/AIStudio/build/AI Studio 1.7.0-phaseM-rc.app/Contents/Info.plist"
"native/AIStudio/build/AI Studio 1.7.0-phaseM-rc.app/Contents/MacOS/AIStudio" --unit-tests
```

Expected: `0 errors`, `0 warnings`, `1.7.0`, `2`, and `46/46 passed` (`rc=0`).

## Step 2 — Launch Rebuilt App, Verify Clean & Second Launch, and Capture Fresh Screenshots

```zsh
open "/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.7.0-phaseM-rc.app"
```

1. Confirm Overview, Live Models, Chat, Plugins & Integrations, API Server, Performance, Jobs, and Security render cleanly with LM Studio `UP` (`holo2-4b` or another loaded model).
2. Send one Chat prompt and confirm live streamed reply; trigger one MCP tool call and confirm approval prompt -> execution -> durable SQLite audit row.
3. Quit and relaunch once to confirm persisted conversation/UI state.
4. Save fresh screenshots into `reports/phase_m_final_product_completion/screenshots/` and update `19_SCREENSHOT_INDEX.md` if desired before final release tag.

## Step 3 — Optional External Credentials

- Open **Plugins & Integrations -> Connected Accounts (Keychain)** inside AI Studio to add `BRAVE_API_KEY` (for `studio-web-search`) or `GITHUB_TOKEN` (for `studio-github`). Keyless web search is already live via `parallel-search`.

## Step 4 — Independent Read-Only Audit by Claude Code Desktop

Hand off `reports/phase_m_final_product_completion/` (verified via `shasum -a 256 -c SHA256SUMS.txt`) and the Claude Code Desktop read-only handoff prompt in the Phase M final summary.

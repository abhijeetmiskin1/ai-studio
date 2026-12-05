# Native Release — AI Studio 1.0.0

Date: 2026-11-29 · Machine: MacBook Pro M5 Pro, 24 GB, macOS 26.3 (arm64)

## 1. Application

| Item | Value |
|---|---|
| Path | `~/Applications/AI Studio.app` |
| Bundle identifier | `com.abhijeet.aistudio.native` |
| Version / build | 1.0.0 (1) |
| Architecture | Mach-O 64-bit arm64 |
| Bundle size | 5.3 MB |
| Signing | **ad-hoc** (`Signature=adhoc`, no Team ID) — not Developer ID, not notarised |
| Minimum macOS | 14.0 |
| Source | `~/AI-Studio/native/AIStudio` (SwiftPM, SwiftUI) |
| Backend | existing V4 stack, unchanged contracts |

The previous AppleScript launcher was backed up to
`~/AI-Studio/backups/AI Studio (AppleScript).app.20261129_192150` before replacement.

## 2. Implemented workspaces

Overview · Chat · Developer · Image Studio · Voice Studio · Transcription ·
Music Studio · Audio Editor · Knowledge · Calculator · Models · Downloads ·
Runtimes · Performance · Jobs · API Server · Integrations · Security · Settings ·
Help · menu-bar companion.

Each workspace talks to the existing backend through a typed client; no view
launches an inference process directly.

## 3. Verified controls (evidence)

| Check | Result | Evidence |
|---|---|---|
| Native self-test | **9/9** | `--self-test`, exit 0 |
| Live chat via native client | **PASS** | job `abb5996e1182`, content `NATIVE_SMOKE_OK` |
| Registry preserved | **14 models** | registry count 14, runtime 8 |
| Gateway start/stop | **PASS** | health 200 after start; zero listeners after stop |
| Single worker | **PASS** | exactly one `job-worker` |
| Idle state | **PASS** | 0 models loaded after unload |
| Frontend footprint | **99.6 MB RSS** | `ps` after launch (target <200 MB) |
| Bundle structure | **PASS** | Info.plist, icon, executable, ad-hoc signature valid |
| Loopback only | **PASS** | 1234 / 17801 / 17806 bind 127.0.0.1 |

## 4. Backend compatibility

- API, scheduler, leases, calculator, RAG, MCP and receipts are unchanged.
- One additive backend change: the `tts` capability now selects
  `mlx-community/Kokoro-82M-bf16` when the requested model is `kokoro`
  (previously Qwen3-TTS only). Qwen3-TTS behaviour is unchanged.
- V4 acceptance evidence is preserved (`ACCEPTANCE_RESULTS_V4.json`, 59 PASS /
  1 PARTIAL / 60).

## 5. Measured footprint

| Metric | Value |
|---|---|
| App bundle | 5.3 MB |
| Frontend RSS (idle, after launch) | 99.6 MB |
| Idle CPU | ~3 % during startup polling, settles; adaptive 2/6/20 s polling |
| Backend services | not counted in frontend footprint |
| Model memory | not counted; no model is loaded at launch |

## 6. What is not verified

- **Visual appearance and interaction**: no screenshot could be captured
  (`screencapture` → "could not create image from display"; Screen Recording
  permission is not granted to this session). UI behaviour is therefore verified
  through the shared client paths and self-test, not by pixel inspection.
- **Creative UI paths** (image, voice, transcription, music, audio, knowledge)
  reuse artifacts and endpoints verified in V4; each screen was not driven
  end-to-end by an automated UI harness.
- **Menu-bar and window lifecycle**: implemented, process verified, not
  interaction-tested.
- Sound effects remain blocked by the Stability licence gate.
- Music vocals/lyrics remain unverified.
- 27B models still cannot run on 24 GB with a normal desktop.

## 7. Rollback

```bash
# restore the previous AppleScript launcher
rm -rf ~/Applications/"AI Studio.app"
ditto ~/AI-Studio/backups/"AI Studio (AppleScript).app.20261129_192150" \
      ~/Applications/"AI Studio.app"
```

Backend rollback is unchanged: `ai-studio rollback` restores
config/registry/scripts from the newest archive in `~/AI-Studio/backups`.

## 8. Daily use

Open **AI Studio** from Finder, Dock, Spotlight or the menu bar. No Terminal is
required. See `NATIVE_USER_GUIDE.md` for the changed usage only.

## 9. Security posture

- Token read from the 0600 backend file; mirrored to the Keychain; never in
  arguments, titles or logs.
- No new listeners; all services remain loopback-only.
- Model output is never executed as shell; code generation uses the existing
  restricted sandbox.
- Destructive actions (unload, stop services, delete) require confirmation.

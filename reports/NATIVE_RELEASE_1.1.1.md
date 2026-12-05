# AI Studio Native 1.1.1 — Chat Repair and UI Refinement

Released 30 November 2026 · installed at `~/Applications/AI Studio.app` · version **1.1.1** (build 3) · arm64 · ad-hoc signed · 11 MB

## 1. Exact root cause

`JobRunner.submit` started the poll loop in a detached `Task` and returned immediately:

```swift
isRunning = true
await poll(id)          // poll() only assigned pollTask and returned
```

`ChatView.sendAsJob` then read `runner.outputText` in the same turn, while it was still `nil`, and appended nothing. The background poll later received `COMPLETED` but had no callback into the conversation. The backend was correct: job `7d883e5933e5` contains `choices[0].message.content = "My name is **Qwen3.5**…"`, 16 prompt + 39 completion tokens, exact usage, receipt `COMPLETED`. `conversations.json` contained both user messages and **zero** assistant messages, proving the result was never appended rather than merely not rendered. The headless smoke passed because it read the output endpoint directly and never exercised this race.

## 2. Files and functions changed

| File | Change |
|---|---|
| `Core/JobRunner.swift` | `submit` now awaits terminal completion; new typed `run`/`JobRunResult`; bounded output retrieval; other workspaces inherit the fix |
| `Core/ChatResponse.swift` (new) | Typed OpenAI-compatible response contract: text, reasoning, tool calls, usage, finish reason; rejects error documents |
| `Core/ChatRuntime.swift` (new) | Per-assistant-message runtime; queued polling, wait reasons, retrieval retry, streaming, cancellation, exactly-once updates by UUID |
| `Features/ChatView.swift` | Backward-compatible message fields, placeholder + `updateMessage`, conversation-bound sends, lifecycle UI, premium layout, collapsible sidebar/inspector, compact composer, Markdown/code blocks, retry/regenerate/copy/details, relaunch reconciliation, acceptance harness |
| `Core/API/APIClient.swift` | `streamChat` emits final gateway usage via callback |
| `DesignSystem/Theme.swift`, `ThemePresets.swift` | Theme vs appearance separation, layered light/dark palettes, on-accent token, semantic accents |
| `App/ContentView.swift` | Three-group navigation, compact shell, toolbar/status refinements |
| `Features/ManagementViews.swift` | Theme cards + explicit Light/Dark/Follow System |
| `Core/AppState.swift` | `--appearance` support hook |
| `scripts/job-worker` | Rejects empty assistant completions (requires text, tool call or reasoning) |
| `Packaging/Info.plist` | 1.1.1 / build 3 |

Existing `conversations.json` decodes unchanged; all new fields are optional. The user's “hi” conversation was not edited or cleared.

## 3. Evidence from the failed job

- `7d883e5933e5`: `COMPLETED`, content present, 55 total tokens, 2 s inference, exact usage.
- First message job `894d39d974f8`: output `"Hello! How can I help you today?"`; both user timestamps match the conversation file.
- Backend validator previously accepted `{choices:[{message:{}}]}` as COMPLETED; now empty-without-text/tools/reasoning becomes `FAILED — empty assistant response` (fixture-tested).

## 4. Queued-chat acceptance — PASS

Real installed Chat workspace, gateway off, `qwen3.8-9b-distill`:

| Message | Job | Reply | Tokens | Duration |
|---|---|---|---|---|
| “Hi. Reply with a short greeting.” | `05bb440aa1ea` | “Hello! How can I help you today?” | 20 in / 10 out | 4.95 s |
| “What is your name?” | `d61f71214ad5` | “My name is **Qwen3.5**…” | 17 in / 40 out | 3.79 s |

Each job has exactly one usage event, both `exact`. Both replies are visible in the real conversation; the second did not remove the first.

## 5. Streaming-chat acceptance — PASS

Managed gateway on, one request through the native stream path:
- Reply `STREAM_OK`; 18 prompt / 3 completion tokens; 567 ms UI duration.
- Gateway ledger event `u-gw6592841572`: 21 tokens, 507 ms, source `gateway`, client `AI Studio (master)`, exactly one.
- Conversation contains one user + one assistant message (no duplicate final bubble).

## 6. Visible assistant evidence

- [queued-gold-light.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/queued-gold-light.png)
- [gold-light.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/gold-light.png)
- [gold-dark.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/gold-dark.png)
- [silver-light.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/silver-light.png)
- [silver-dark.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/silver-dark.png)
- [rgb-dark.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/rgb-dark.png)
- [stream-gold-light.png](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat111/stream-gold-light.png)

OCR confirms both user prompts and both assistant replies in the chat area. Gold Light averages RGB 240,240,239; Gold Dark 27,28,30; Silver Light 236,238,241; RGB 22,24,27 — real render, not mockups.

## 7. Persistence

After quitting and relaunching, the queued conversation reloaded with **4 messages** (user/assistant/user/assistant), both assistants `completed`; the harness reported `already_present`, no duplicate sends. Streaming conversation reloaded with 2 messages and one assistant.

## 8. Theme/UI improvements

- Theme selection is separate from appearance; Classic Gold + Light forces light chrome on a dark Mac.
- Palettes: white/platinum/silver/graphite, layered dark surfaces, restrained RGB semantic accents; gold reserved for selection/primary.
- Contrast audit (source tokens, both appearances): worst text pair **5.33:1**, all ≥4.5; on-accent 5.34–11.54.
- Chat: collapsible/resizable history, optional inspector, cleaner header, 14 pt assistant body, 13.5 pt user text, borderless user bubbles, compact auto-growing composer, Enter-to-send option, Markdown/code blocks, auto-scroll near bottom, jump-to-latest, per-message diagnostics.
- Navigation: Control Center / AI Workspace / Management groups, remembered collapse state.

## 9. Independent review

A local vision model (`gemma-4-12b-it-heretic`, no cloud) reviewed the actual screenshots. Its first verdict was **NEEDS WORK** (header density, metadata size, bubble styling). After fixes it returned **PASS** with minor notes, then **NEEDS WORK** again on three small issues (metadata legibility, sidebar selection alignment, crowded header). I addressed the header/icon and sidebar metadata sizes, but I am **not claiming full aesthetic acceptance**. Please give the screenshots a short manual visual review; the reviewer is a 12B local model, not a human designer.

## 10. Footprint

- Idle overview after settling: **110.1 MB RSS, 0.0% CPU** (146.6 MB shortly after launch).
- Chat with history: ~153 MB during use, below the 200 MB ceiling.
- No duplicate workers; no model resident at finish; gateway stopped.

## 11. Agent execution record

All four real background agents launched together at **2026-11-29T17:29:07Z** with exclusive file ownership. Harness-internal worker IDs are not exposed for quoting, but concurrency is evidenced by overlapping file writes:

- Backend investigator: completed ~18:01Z; read-only report confirming content/contract.
- Chat runtime/UI agent: wrote `ChatResponse` 18:13Z, `JobRunner` 18:18Z, `ChatRuntime` 18:16Z and `ChatView` 18:28Z before its upstream session failed ~18:29Z.
- Theme/shell agent: wrote `ManagementViews` 17:59Z, `ContentView` 18:15Z, `ThemePresets` 18:24Z before its session failed.
- Acceptance agent: session failed before producing a report.

The Lead integrated from 18:25Z onward, fixed compile errors, completed the chat lifecycle/UI, built and verified. I am not claiming that the failed agents finished their assigned scopes; their files were completed and reviewed by the Lead.

## 12. Remaining blockers / not claimed

- Interactive cancel, backend-offline and interrupted-stream cases were not driven through the real window; the response contract fixtures cover empty/malformed/reasoning-only/tool-call-only. Their runtime handling exists but is not claimed as UI-accepted.
- Human aesthetic acceptance is still requested (see §9).
- Two clearly labelled acceptance conversations remain in the local history as evidence; the user's original conversation is untouched. Delete them from the sidebar if unwanted.
- Ad-hoc signature only; no notarisation.

## 13. Rollback

- Previous app: `~/AI-Studio/backups/AI Studio.app.1.1.0.replaced-1.1.1-20261130_011933`
- Pre-1.1.1 source: `~/AI-Studio/backups/native-source-1.1.0.20261129_230319.tar.gz`
- Database snapshot: `~/AI-Studio/backups/studio.db.pre-1.1.1.20261129_230319`

Installed self-test: **13/13**. Fourteen models preserved; nothing downloaded; no benchmarks repeated.

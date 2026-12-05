# Native User Guide — changed usage only

The V4 guides remain valid for CLI commands. This file covers only what the
native app changes.

## Opening

Open **AI Studio** from Finder, Dock, Spotlight or the menu-bar item. No Terminal
is needed. The app starts only the essential Studio services if they are missing
and never loads a model automatically.

## Model library

- **Models** lists the 14 registry entries with runtime state. Filters include
  LLMs, vision, embeddings, image, speech, transcription, music, loaded,
  unloaded, heavy, verified and favourites.
- Select a model to inspect licence, revision, integrity, measured peak memory,
  benchmark score and active leases.
- **Load…** opens a dialog with context length and current admission headroom;
  the request is queued through the backend, which decides admission.
- **Unload Studio Models** releases only models the Studio loaded. Models another
  application loaded are never touched.

## Chat

- Create conversations; history is stored locally under
  `~/Library/Application Support/AIStudio/conversations.json`.
- **Streaming** happens when the managed gateway is running
  (**API Server → Managed gateway → Start**). Otherwise the message runs as a
  queued job and completes in one pass; the composer states which mode is active.
- Arithmetic in a message is computed by the deterministic calculator first and
  shown as a verified value.
- **Attach image** performs a single-image vision analysis with the vision model
  (not multi-turn image chat). The image is copied into
  `~/AI-Studio/outputs/attachments`.
- Metrics under the last answer show model, elapsed time, first-token latency,
  characters streamed, or output tokens when the job reports usage.

## Calculator

Deterministic, no model: evaluation, units, bases, statistics, symbolic
simplification, equation solving, matrices and claim verification. Results are
exact where the engine is exact.

## Developer

Runs the existing generate → static review → sandbox → repair pipeline. The
sandbox denies network and home reads; `/etc` remains readable. If no test file
is chosen, only static checks run and the report says so.

## Creative workspaces

- **Image Studio**: create (Z-Image Turbo) and edit (FLUX.2 Klein) with gallery,
  preview, reveal and "use as edit source".
- **Voice Studio**: Qwen3-TTS or Kokoro; nine voices for Qwen3, five for Kokoro.
  Playback is in-app. Voice cloning is not supported by these models.
- **Transcription**: choose or import audio, then edit, copy or export the
  transcript.
- **Music Studio**: start the engine explicitly; generate instrumentals; play and
  reveal tracks. The engine is never started at launch.
- **Audio Editor**: the nine verified FFmpeg operations, with playback or waveform
  preview. Originals are never overwritten.
- **Knowledge**: index a chosen file, then ask a grounded question; citations are
  listed and `NOT_FOUND` is shown when the answer is absent.

## Menu bar

Shows backend state, mode, loaded/active counts, free memory and swap. Actions:
open the app, new chat, model library, start/stop managed API, unload Studio
models, cancel the current Studio job, switch mode, open outputs, stop Studio
services, quit.

## Quitting

Default: **Studio services keep running** so external clients are not cut off.
Stopping services from the app or menu bar stops only Studio-owned services; LM
Studio and externally loaded models are left alone.

## Security

The token is read from the backend's 0600 file and mirrored to the Keychain. It
is never shown unless you press Reveal, and never written to logs or titles.
Rendering errors are shown in plain language with a copyable diagnostic.

## If something looks wrong

| Symptom | Action |
|---|---|
| Overview says backend offline | It auto-starts; if it stays offline run `ai-studio doctor` |
| Music button disabled | Start the engine in Music Studio |
| Gateway shows stopped | Start it in API Server; chat then streams |
| Job waiting | Jobs page shows the reason and retry time |
| 27B load never starts | Expected on 24 GB: admission refuses it |

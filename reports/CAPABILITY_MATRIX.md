# Capability Matrix

Status vocabulary: VERIFIED · PARTIAL · FAILED · BLOCKED_PERMISSION ·
BLOCKED_COMPATIBILITY · BLOCKED_DOWNLOAD · DEFERRED_HARDWARE ·
OPTIONAL_NOT_INSTALLED.

| # | Capability | Status | Evidence |
|---|---|---|---|
| 1 | LLM chat via queue | VERIFIED | job `d6c91becf998` returned `STUDIO_QUEUE_OK` |
| 2 | Streaming / JSON-schema / tools / embeddings | VERIFIED | live checks in acceptance_api.py; earlier detailed run |
| 3 | Reasoning control | VERIFIED | `reasoning_effort:none` → 3 tokens vs 64 |
| 4 | Coding correctness | PARTIAL | LRU functional 8/8; O(1) unmet by all 3 models |
| 5 | Image generation | VERIFIED | 512/768/1024 PNGs; queue job `a86caa608289` 274 KB |
| 6 | Image editing (FLUX.2 Klein 4B) | VERIFIED | job `ee8664e9048c`; 512×512 output, border brightness 181→235, mean abs diff 63 (white-lab edit) |
| 7 | Speech synthesis (Qwen3-TTS) | VERIFIED | job `4b682c502221` → 24 kHz mono WAV |
| 8 | Fast speech (Kokoro) | VERIFIED | 2.325 s WAV; needs misaki + spaCy model |
| 9 | Speech recognition (Whisper) | VERIFIED | job `fb8ec8d2f19c` → transcript txt |
| 10 | Audio processing (FFmpeg loudnorm) | VERIFIED | `outputs/audio/acceptance-normalised.wav` |
| 11 | Music generation (ACE-Step) | BLOCKED_DOWNLOAD | source clean; no weights |
| 12 | RAG ingest + cited retrieval | VERIFIED | job `4a000f6fa2a9`, 3 cited chunks from FINAL_SETUP.md |
| 13 | Document removal / rebuild | PARTIAL | `rag.py remove` implemented; rebuild = re-ingest |
| 14 | PDF ingestion | VERIFIED (via pypdf) | venv `environments/rag`; text path exercised on Markdown |
| 15 | Job queue + single lock | VERIFIED | A RUNNING / B QUEUED; lock `held job=…` |
| 16 | Cancellation | VERIFIED | job `cb37b93ed68b` → CANCELLED, lock free, no output |
| 17 | Memory-based admission | VERIFIED | 27B load → WAITING_FOR_MEMORY |
| 18 | Interrupted-job recovery | VERIFIED | RUNNING → INTERRUPTED on worker restart |
| 19 | Model unload from queue | VERIFIED | `model_unload` job COMPLETED |
| 20 | External model protection | VERIFIED | `ai-studio stop` leaves LM Studio running |
| 21 | Authenticated API | VERIFIED | 401 unauth, 403 without CSRF header |
| 22 | Interactive dashboard | VERIFIED | served at :17801, 15 sections, live status |
| 23 | CLI completeness | VERIFIED | all commands in §19 implemented; placeholders none |
| 24 | MCP server | VERIFIED | `initialize` + `tools/list` (10 tools) |
| 25 | Vantage adapter | PARTIAL | client library written; not executed inside Vantage |
| 26 | ActionMesh receipts | VERIFIED | `outputs/receipts/*.json` + JSON Schema |
| 27 | macOS launcher | VERIFIED | `~/Applications/AI Studio.app` (AppleScript, no Electron) |
| 28 | 27B POWER mode | DEFERRED_HARDWARE | 20.97 GiB estimate vs 24 GB |
| 29 | Video generation | DEFERRED_HARDWARE | not attempted; no weights |
| 30 | 3D generation | OPTIONAL_NOT_INSTALLED | no Apple-Silicon-verified path installed |
| 31 | Fine-tuning (QLoRA) | OPTIONAL_NOT_INSTALLED | not created; would need isolated env + data |
| 32 | macOS application firewall | BLOCKED_PERMISSION | disabled at OS level; user action |
| 33 | LaunchAgent / startup | NOT INSTALLED | deliberately none |
| 34 | Cloud fallback | ABSENT | strict local; no cloud calls made |

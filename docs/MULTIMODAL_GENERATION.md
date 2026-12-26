# Multimodal Generation & Verified Export

AI Studio provides dedicated local workspaces for every major modality, each paired with its own per-section model downloader and verified file export:

- **Chat & Vision (`ChatView`)**: Local streaming LLMs/VLMs, image attachment for vision models, adaptive output budgets, live web search, URL/PDF reader, calculator, local knowledge RAG, and verified **Export Conversation** (`.md`, `.txt`, `.json`, `.html`).
- **Image Studio (`ImageStudioView`)**: On-device MFlux creation (`Z-Image Turbo Q4`) and image-to-image editing (`FLUX.2 Klein 4B`), with verified **Export** (`PNG`, `JPEG`, `TIFF`) and **Reveal in Finder**.
- **Video Studio (`VideoStudioView`)**: Local text-to-video and image-to-video pipelines (ComfyUI / Wan / LTX-Video) with per-section video model downloads.
- **Voice & Transcription (`VoiceAndAudioViews`)**: Local TTS voice generation and Whisper transcription.
- **Music & Audio (`MusicStudioView`, `AudioEditorView`)**: Local music generation (e.g., ACE-Step) and audio editing.
- **3D Studio (`ThreeDStudioView`)**: Local 3D asset generation and preview.

All exports routed through `UniversalExporter` verify that the destination file exists and has non-zero byte size before confirming success.

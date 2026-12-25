# AI Studio for macOS

A native SwiftUI control center and local AI workspace for Apple Silicon Macs. Run local LLMs, vision, speech, image, music, RAG, and coding agents through a memory-aware scheduler and OpenAI/Anthropic-compatible local gateway.

## Features

- **Live Models & Instant Local Import**: Import `.gguf` files or MLX / Safetensors folders directly into `~/.lmstudio/models/local-imports/` with automatic disk discovery and lease-aware load/unload.
- **Managed Local API Gateway (`127.0.0.1:17817/v1`)**: OpenAI (`/v1/chat/completions`, `/v1/embeddings`, `/v1/images/generations`, `/v1/audio/speech`, `/v1/models`) and Anthropic (`/v1/messages`) compatible local endpoint for Claude Code, Cursor, ZCode, Vantage, and any OpenAI SDK client.
- **Multi-User Ready**: Zero hardcoded user paths. Each macOS user account automatically initializes isolated state under `~/Library/Application Support/AI Studio/`.
- **Loopback-Only Security**: Services bind strictly to `127.0.0.1` by default, with `0600` bearer tokens and macOS Keychain storage.

## Requirements

- macOS 14.0 (Sonoma) or later on Apple Silicon (arm64)
- Python 3 (macOS system or Homebrew `python3`) and `jq` (`brew install jq`)
- [LM Studio](https://lmstudio.ai) installed in `/Applications/LM Studio.app` (open once to enable the `lms` CLI at `~/.lmstudio/bin/lms`)

## Download & Install

1. Download **`AI-Studio-macOS.dmg`** from GitHub Releases.
2. Open the DMG and drag **AI Studio.app** into **Applications**.
3. Launch **AI Studio** from Applications (on first launch, right-click -> **Open** if unsigned/ad-hoc signed).
4. Open **Live Models** -> **Add Model** to import any `.gguf` file or MLX folder, then click **Load**.

## Build from Source & Package Release DMG

```bash
git clone <your-repo-url>
cd ai-studio
./scripts/package_release.sh
```

This builds the SwiftUI release binary, bundles the backend scripts and resources into `dist/AI Studio.app`, codesigns it, and generates `dist/AI-Studio-macOS.dmg` ready for distribution.

## Data Locations

| Path | Purpose |
| --- | --- |
| `~/Library/Application Support/AI Studio/` | Per-user config, SQLite job registry, API tokens, logs, and generated outputs |
| `~/.lmstudio/models/` | Local GGUF and MLX model weights (including `local-imports/`) |

## License

MIT License — see [LICENSE](LICENSE).

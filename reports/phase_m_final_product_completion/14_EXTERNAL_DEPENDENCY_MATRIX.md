# Phase M — 14 External Dependency Matrix

| Feature / Integration | External Dependency | Currently Configured / Available on Host? | Behavior When Absent |
|---|---|---|---|
| **Local LLM Chat & Streaming** | LM Studio (`localhost:1234`) + loaded model | **YES** (`PID 67306`, `holo2-4b` + 10+ models live) | Live probe reports LM Studio `DOWN` honestly |
| **Keyless Web Search** | Internet -> `https://search.parallel.ai/mcp` (`parallel-search`) | **YES (Verified Live, 3 tools)** | Structured network error |
| **Brave Web Search (`studio-web-search`)** | `BRAVE_API_KEY` in macOS Keychain | **NO** | Honest `MISSING_API_KEY` error |
| **GitHub Integration (`studio-github`)** | `GITHUB_TOKEN` in macOS Keychain | **NO** | Honest auth/token required error |
| **DuckDuckGo MCP (`duckduckgo-mcp`)** | `uvx duckduckgo-mcp-server` + internet | **INSTALLED, LIVE SYNC TIMED OUT (45s)** | Times out cleanly (`health_status='offline'`) |
| **Live Browser Automation** | `playwright-browser-official` (`npx @playwright/mcp`) | **Optional external** (`studio-browser` is `engine_wired: false`) | `studio-browser` clearly flagged unwired |
| **Colab GPU Bridge (`mcp-colab`)** | `colab-mcp` binary + active Chrome/Colab browser tab | **Binary LIVE SYNC PASS**; browser tab unpaired | Honest `WS LISTENING (UNPAIRED)` state |
| **Kaggle GPU / Unsloth** | Kaggle API credentials (`~/.kaggle/kaggle.json`) | Optional external | Fails closed with auth error |
| **ACE-Step Music (`:8001`)** | Local ACE-Step service | **STOPPED** | Service indicator shows stopped |
| **Managed Gateway (`:17817`)** | `scripts/gateway.py` | **STOPPED** | Startable from toolbar/API Server |
| **Langfuse / MLflow** | Optional OTLP / MLflow server | Local-first offline by default | Zero data leaves Mac unless configured |

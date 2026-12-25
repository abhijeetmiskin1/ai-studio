# AI Studio 1.7 — Owner Acceptance & Live Verification Guide

The frozen candidate bundle is at:
`native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app`

## Exact Owner Steps to Complete Live Gates (BLOCKED in Headless Sandbox)
1. **Install Node.js 20+ (for official `@playwright/mcp` and `@brave/brave-search-mcp-server`)**:
   ```bash
   brew install node
   node --version   # verify >= v20
   ```
2. **Launch the 1.7.0 Candidate App**:
   ```bash
   open "native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app"
   ```
3. **Configure Credentials in macOS Keychain**:
   - Open **Integrations** -> **Connected Accounts**.
   - Paste your `BRAVE_API_KEY` (and optionally read-only `GITHUB_TOKEN`) and click **Save to Keychain**.
4. **Install & Authorize Plugins**:
   - In **Discover**, install `Web Reader & Fetch (SSRF-Hardened)`, `Web Search (Brave Search Adapter)`, and `Playwright Browser Automation (Official)`.
   - In **Permissions**, set `network_search` and `web_fetch` to `Allow Plugin` (or `Allow Once` to test interactive approval).
5. **Run Live Local-Model Research E2E (Demo 1–6)**:
   - Start LM Studio with `qwen2.5-coder` (native tool calling) or `gemma` (JSON compatibility adapter) on `127.0.0.1:1234`.
   - Ask: *"Search for the latest official Model Context Protocol specification, fetch the page, and summarize its key 2026 changes with source URLs."*
   - Inspect the **Activity** tab to verify request ID, model attribution, provenance URLs, and redacted arguments.

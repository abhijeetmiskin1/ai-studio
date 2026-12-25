# Phase M — 22 PLI Learning Update

**Target Document Updated:** `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md`  
**Section Added:** `## 9. Phase M — Final Product Completion, Live LM Studio Acceptance & Release Hardening (2026-12-11)`

## Summary of Recorded Learnings

1. **Real Live Inference & Streaming Verified:** Documented live LM Studio (`localhost:1234`, `PID 67306`, `holo2-4b`) non-mock completion (`LIVE OK`, 25 tokens) and SSE streaming (`21` chunks), plus live `parallel-search` (`1.83s`) and `mcp-colab` (`1.08s`) syncs alongside the honest live `uvx duckduckgo-mcp-server` 45s timeout.
2. **Swift 6 Concurrency & Build Cleanliness:** Documented `ContentView.swift:977` `BotHubPopoverContent(dismiss:)` compile fix and elimination of all 7 `#SendableClosureCaptures` / unused-variable warnings across `PluginModels.swift`, `RemediationUnitTests.swift`, and `MCPToolBridge.swift`.
3. **Minimal-PATH Stdio Executable Resolution (`hub.py`):** Documented `_resolve_stdio_cmd()` + `/opt/homebrew/bin:/usr/local/bin:~/.local/bin` PATH augmentation so bare commands like `uvx`/`npx` resolve under macOS GUI launches.
4. **Release-Candidate & Regression Hygiene:** Documented `AI_STUDIO_APP_NAME` override in `build_app.sh`, dynamic `AI Studio 1.7.0.app` resolution + `mode=ro&immutable=1` WAL snapshots in `scripts/run_phase_e_regression.py` (**450/450 PASS**), and active-bundle fallback in `test_phase_g3_security_remediation.py`.

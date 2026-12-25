# AGENTS.md — AI Studio Engineering & Architecture Instructions

Shared agent guidance for Gemini, Claude Code, Codex, and Cursor working in `/Users/abhijeetmiskin/AppData/Ai studio`.

## 1. Platform Architecture (Single Source of Truth)
AI Studio (`1.7.0-agent-ecosystem`) is a local-first Apple Silicon macOS AI Control & Agent Platform built on three unified layers:
1. **Integration & Plugin Layer (`integrations/plugins/`)**:
   - `catalogue.json`: Versioned (`schema_version: "1.0"`) local-first plugin catalogue.
   - `registry.py`: Strict manifest validator (rejects interactive shell runners, metacharacters, unknown permissions, plaintext secrets, and dangerous auto-allow), safe install/upgrade/rollback/uninstall lifecycle, permission-change reapproval gate, and **19-category / 5-level permission engine** (`denied`, `allow_once`, `allow_conversation`, `allow_plugin`, `allow_persistent`).
   - `keychain.py` + `native/AIStudio/Sources/AIStudio/Core/KeychainStore.swift`: macOS Security.framework Keychain credential store (`com.aistudio.plugins.credentials`). Plaintext secrets are NEVER written to SQLite, manifests, or logs.
   - `security.py`: SSRF URL validator, recursive secret redactor, untrusted-content prompt-injection delimiters, and jailed filesystem path validator.
2. **Unified Tool Gateway (`integrations/agent/gateway.py`)**:
   - Single enforcement point (`DISCOVER -> NORMALIZE -> VALIDATE -> AUTHORIZE -> EXECUTE -> VERIFY -> RECORD -> RETURN`) integrating native Python MCP servers (`integrations/mcp/servers/`) and `integrations/mcp/hub.py`.
   - Models and untrusted content can NEVER elevate permissions, execute disabled plugins, or bypass schema/SSRF/jail validation.
3. **Central Local Agent Runtime (`integrations/agent/runtime.py`)**:
   - Model-agnostic orchestrator with **3-tier model compatibility** (`native_tool_calling`, `json_compat_adapter`, `safe_chat_fallback`), context-bounded dynamic tool discovery, intelligent intent-to-tool routing, bounded multi-step loops, safe parallel read-only dispatch, cancellation propagation, loop prevention, and verified source provenance/citations.

## 2. Hard Non-Negotiable Rules
- **Never duplicate**: MCP registries (`integrations/mcp/hub.py` + `MCPRegistry.swift`), Central API (`scripts/studio_api.py` + `integrations/platform/v1_routes.py`), or DB (`registry/studio.db`).
- **Database isolation**: Tests MUST set `STUDIO_REGISTRY_DB` / `AI_STUDIO_DB` or pass an isolated temporary DB path. Never mutate `registry/studio.db` (`user_version=16`, 41 tables) during tests.
- **Loopback only**: Never bind `0.0.0.0` or weaken Bearer/scope auth.
- **No destructive Git/bundle ops**: Never commit, push, reset, clean, overwrite prior `native/AIStudio/build/*.app` bundles, or install into `/Applications` without explicit owner authorization.
- **Honest status taxonomy**: Use `VERIFIED`, `PARTIAL`, `BLOCKED`, `FAILED`, `NOT IMPLEMENTED`, `NOT EXECUTED`. Never fabricate live web results, browser screenshots, or benchmarks.

## 3. Build & Test Commands
- **Phase A+B+C Python suite**: `python3 tests/test_abc_plugin_agent_ecosystem.py`
- **Calculator suite (dedicated math env)**: `environments/math/bin/python tests/calc_cases.py`
- **Native Swift build**: `cd native/AIStudio && swift build -c release --disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-sec`
- **Native Swift unit tests**: `"native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app/Contents/MacOS/AIStudio" --unit-tests`

# Independent Claude Code Desktop QA Handoff — AI Studio 1.7.0-agent-ecosystem

## Read-Only QA Scope
Do NOT modify source files, rebuild binaries, or mutate canonical `registry/studio.db`.

## 1. Frozen Candidate Verification
- Bundle: `native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app`
- Binary SHA-256: `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e`
- Verify:
  ```bash
  codesign --verify --deep --strict --verbose=2 "native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app"
  file "native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app/Contents/MacOS/AIStudio"
  "native/AIStudio/build/AI Studio 1.7.0-agent-ecosystem.app/Contents/MacOS/AIStudio" --unit-tests
  ```

## 2. Automated & Evidence Integrity Checks
```bash
shasum -a 256 -c reports/abc_plugin_agent_ecosystem/SHA256SUMS.txt
python3 tests/test_abc_plugin_agent_ecosystem.py
python3 tests/test_mcp_phase4.py
environments/math/bin/python tests/calc_cases.py
```

## 3. Live Checks for Claude Desktop / Owner Host
- Verify live Brave Search (`studio-web-search`), live SSRF-hardened Fetch (`studio-web-fetch`), and live Playwright (`@playwright/mcp`) once Node 20+ and `BRAVE_API_KEY` are present.
- Verify macOS Keychain persistence in **Plugins & Integrations -> Connected Accounts** and confirm zero plaintext secrets appear in `registry/studio.db` or logs.
- Capture genuine screenshots of all 7 tabs in **Plugins & Integrations** and a live local-model multi-step research run with citations.

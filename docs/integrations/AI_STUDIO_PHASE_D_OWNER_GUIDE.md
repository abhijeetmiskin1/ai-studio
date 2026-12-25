# AI Studio 1.7.0 — Phase D Owner Desktop Verification Guide

Use this runbook on your interactive macOS desktop to complete the **4 live gates** that were honestly marked `BLOCKED` in the headless, network-restricted sandbox.

---

## 1. Prerequisites (Desktop Only)

1. Confirm your working directory:
   ```bash
   cd "/Users/abhijeetmiskin/AppData/Ai studio"
   ```
2. Verify the Phase D evidence checksums before starting:
   ```bash
   shasum -a 256 -c reports/phase_d_acceptance/SHA256SUMS.txt
   ```
3. Optional runtime installs for live Playwright browser automation:
   - Install Node.js LTS (`node` + `npx`), then `npx playwright install chromium`.

---

## 2. Gate 1 — Live Web Fetch & Brave Search Verification

Test live public HTTPS fetch (SSRF-hardened):
```bash
/usr/bin/python3 -c '
from integrations.mcp.servers.web_fetch_mcp import fetch_url
r = fetch_url("https://modelcontextprotocol.io/introduction", max_chars=2000)
print("ok=", r["ok"], "title=", r.get("title"), "status=", r.get("status_code"), "sha=", (r.get("content_sha256") or "")[:12])
'
```

Test live Brave Search (only after setting your key in shell or Keychain — never print the key):
```bash
export BRAVE_API_KEY="<your-brave-api-key>"
/usr/bin/python3 -c '
from integrations.mcp.servers.web_search_mcp import execute_web_search
r = execute_web_search("Model Context Protocol specification", count=3)
print("ok=", r["ok"], "results=", len(r.get("results", [])), "top_url=", (r.get("results") or [{}])[0].get("url"))
'
```

---

## 3. Gate 2 — Live Local LLM E2E (`LM Studio :1234`)

1. Start LM Studio and load a tool-capable local model (e.g., `qwen2.5-coder` or `qwen3`) with the local OpenAI-compatible server listening on port `1234`.
2. Confirm `/v1/models` responds on loopback port `1234`, then run an isolated gateway/agent test against a temp DB (`/tmp/phase_d_live_llm.db`) so canonical `registry/studio.db` stays untouched.

---

## 4. Gate 3 — Live macOS GUI Acceptance (`AI Studio 1.7.0-phaseD-acceptance.app`)

Launch the frozen Phase D candidate directly (do **not** overwrite `/Applications`):
```bash
open "native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app"
```

Verify in the live window and capture screenshots if desired:
1. **Integrations & MCP -> Plugin Marketplace**: Confirm all 10 curated plugins render with honest runtime readiness badges (`python3` ready, `node`/`npx` status accurate).
2. **Permissions Tab**: Confirm all 19 permission categories default to `denied` and support the 5 explicit approval levels.
3. **Credentials Tab**: Store a test key in macOS Keychain, verify it shows as `configured` without revealing plaintext, then delete it cleanly.
4. **Agent Activity Tab**: Confirm tool execution records appear with redacted arguments and source provenance links.
5. **Integrations -> MCP Servers**: Confirm `colab-mcp` shows amber `PROTOCOL ONLY (UNPAIRED)` until paired with a live Colab browser session.

---

## 5. Gate 4 — Optional Live Loopback Security Audit

Once the Studio API server is running on your desktop, you may also run:
```bash
/usr/bin/python3 tests/security_audit.py
```

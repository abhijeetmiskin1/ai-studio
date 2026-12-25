# AI Studio 1.7.0 — Phase E Blocked & Deferred Tests Inventory

**Date:** 2026-12-10  
**Policy:** Every test that cannot execute truthfully in this sandbox is explicitly classified as `BLOCKED` or `NOT TESTED`. None are claimed as passed.

| Test Area | Classification | Exact Blocker in Sandbox | Required Environment to Execute |
|---|---|---|---|
| Live Brave Web Search (`web_search`, `news_search`) | `BLOCKED` | `BRAVE_API_KEY` unset; outbound network blocked (`Errno 1`) | Host macOS with network access + Keychain/env `BRAVE_API_KEY` |
| Live Public HTTPS Web Fetch (`fetch_url`) | `BLOCKED` | Outbound network sockets blocked (`Errno 1`) | Host macOS with outbound HTTPS access |
| Live GitHub REST API (`github_repo_info`, `github_read_file`, `github_list_releases`) | `BLOCKED` | Outbound network blocked; `GITHUB_TOKEN` unset | Host macOS with outbound HTTPS (optional `GITHUB_TOKEN`) |
| Live Playwright Chromium Navigation (`@playwright/mcp`) | `BLOCKED` | `node`, `npx`, and Python `playwright` absent from sandbox PATH; outbound network blocked | Host macOS with Node 20+ (`npx -y @playwright/mcp@latest --headless`) |
| Live LM Studio Model E2E (`:1234`) | `BLOCKED` | Loopback sockets blocked / LM Studio daemon not running in sandbox | Host macOS with LM Studio running on `localhost:1234` |
| Live Shuttrr MCP Backend (`:8484`) | `BLOCKED` | Loopback sockets blocked / Shuttrr daemon not running in sandbox | Host macOS with Shuttrr running on `localhost:8484` |
| Live Google Colab MCP Interactive Pairing | `BLOCKED` | Requires interactive browser OAuth + outbound network | Host macOS desktop session with Chrome/Safari |
| macOS WindowServer GUI / SwiftUI Visual Inspection | `BLOCKED` | Headless sandbox has no WindowServer GUI session | Host macOS desktop session (`open "native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app"`) |
| Independent Read-Only QA Re-Verification (Claude Code Desktop) | `NOT TESTED` | Must be executed independently by Claude Code Desktop after Phase E handoff | Independent Claude Code Desktop review using `PHASE_E_CLAUDE_QA_HANDOFF.md` |

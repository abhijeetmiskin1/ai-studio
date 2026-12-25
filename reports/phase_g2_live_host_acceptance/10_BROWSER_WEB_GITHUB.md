# 10 — Browser, Web, Brave & GitHub

- **Browser (`studio-browser` / `@playwright/mcp`)**: `BLOCKED BY ENVIRONMENT` (`node=false`, `npx=false`, `python_playwright=false`). `studio-browser` honestly reports `backend_ready: false` and `browser_navigate` advertises `execution_capable: false` (no fake success).
- **Brave Web Search (`studio-web-search`)**: `BLOCKED BY ENVIRONMENT` (`BRAVE_API_KEY` not set, outbound network blocked).
- **GitHub (`studio-github`)**: `BLOCKED BY ENVIRONMENT` (`GITHUB_TOKEN` not set, outbound network blocked; zero write operations attempted).

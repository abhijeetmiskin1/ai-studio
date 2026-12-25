# 02 — Live Host Environment Readiness

| Dependency | Status | Observed Evidence |
|---|---|---|
| Unlocked macOS desktop / WindowServer | `UNAVAILABLE` | `screencapture -x /tmp/g2_probe_screen.png` -> `could not create image from display` (`rc=1`) |
| Candidate `.app` CLI (`--unit-tests`) | `AVAILABLE` | Executed directly on `arm64` host: `42/42 passed` |
| Candidate `.app` GUI launch | `UNAVAILABLE` | Blocked by WindowServer unavailability |
| Process table inspection (`ps`) | `UNAVAILABLE` | `/bin/ps: Operation not permitted` |
| Local Studio API (`127.0.0.1:17802`) | `UNAVAILABLE` | TCP connect returned `errno=1` (`EPERM` sandbox restriction) |
| Companion loopback ports (`17810`, `8484`, `1234`) | `UNAVAILABLE` | TCP connect returned `errno=1` (`EPERM`) |
| Python 3 & Git | `AVAILABLE` | `python3=true`, `git=true` |
| `BRAVE_API_KEY` | `UNAVAILABLE` | Not set in environment (value not inspected) |
| `GITHUB_TOKEN` | `UNAVAILABLE` | Not set in environment (value not inspected) |
| `node` / `npx` / `uvx` / `@playwright/mcp` | `UNAVAILABLE` | `node=false`, `npx=false`, `uvx=false`, `python_playwright=false` |
| `gh` CLI | `UNAVAILABLE` | `gh=false` |

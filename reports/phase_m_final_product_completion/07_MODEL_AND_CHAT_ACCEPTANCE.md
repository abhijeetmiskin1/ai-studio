# Phase M — 07 Model and Chat Acceptance

**Evidence:** `raw/10_live_host_acceptance.txt`, `raw/11_live_streaming_and_real_mcp.txt`, `raw/12_final_regression_18_suites.txt`

## 1. Live LM Studio Verification (Real Local Model, Non-Mock)

| Check | Result | Observed Evidence |
|---|---|---|
| LM Studio running on `localhost:1234` | **PASS LIVE** | `PID 67306` listening on `127.0.0.1:1234` (`raw/01_baseline_and_runtime.txt`) |
| Model discovery (`/v1/models`) | **PASS LIVE** | HTTP `200`, 10+ local models returned (`holo2-4b`, `inkling-2-mini-uncensored`, `lfm3-1.7b`, `ternary-bonsai-2.5-27b`, `gemma-4-12b-it-heretic`, `qwen3.8-9b-distill`, `mist-8b`, `qwen3.8-27b-mlx`, etc.) |
| Non-streaming chat completion (`/v1/chat/completions`) | **PASS LIVE** | Model `holo2-4b`: HTTP `200`, reply `'LIVE OK'`, `prompt_tokens=19`, `completion_tokens=6`, `total_tokens=25` |
| SSE streaming completion (`stream: true`) | **PASS LIVE** | Model `holo2-4b`: `21` streamed chunks received cleanly |
| API v1 model routing & switching | **PASS (Isolated E2E)** | `L-API-01..04` (`24` models, `6` providers, `task`/`task_type` routing, `models:manage` scope check) |
| Interactive SwiftUI Chat -> Approval -> ToolGateway -> Audit UI walkthrough | **PENDING OWNER UI LAUNCH** | Automated HTTP + Swift unit tests pass (`L-SEC-01..12`, `SWIFT-13a..13d`); interactive GUI walkthrough requires launching rebuilt `AI Studio 1.7.0-phaseM-rc.app` |

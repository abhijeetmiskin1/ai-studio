# Phase K — 12 UI-to-Backend Workflow Matrix (§12 Phase I)

Trace per workflow: UI → handler → API/bridge → gateway/MCP/plugin → runtime → result → persistence → display → audit. "Broken/unverified link" named exactly; nothing upgraded from partial traces.

| # | Workflow | Trace (verified segments) | Broken / unverified link | Verdict |
|---|---|---|---|---|
| 1 | Chat + agent tools | Chat UI → ChatRuntime:885 → MCPToolBridge direct stdio (enabled+approved gates) | **Audit/durable link absent** (PK-SEC-001); inference leg needs LM :1234 (OFF) | PARTIALLY WORKING |
| 2 | Chat inference | UI → queued job → studio_api `HTTPConnection(:1234)` (:160) | **LM server OFF** — honest empty-response failure observed (pk_04) | BLOCKED BY ENVIRONMENT |
| 3 | Web search/fetch (research+cricket) | gateway built-ins + Parallel MCP (backend) | Brave key absent; Parallel MCP-approved=0 → UI path unexposed; cricket fixture prior-verified backend only | PARTIALLY WORKING |
| 4 | Browser automation | studio-browser status; Playwright MCP 2/25 prior | navigate unwired (native, honest); 23 Playwright tools untested | PARTIALLY WORKING |
| 5 | Inference (any LM model) | API cap → :1234 | server OFF; no load performed (forbidden) | BLOCKED BY ENVIRONMENT |
| 6 | Model selection/routing | picker → Settings defaults → `POST /api/v1/models/route` | **404 on running API (PK-CAP-404)** | BROKEN |
| 7 | Image generation/edit | Image Studio → scheduler → MFlux | Generate not clicked (§2); gallery historical only | PRESENT BUT UNVERIFIED |
| 8 | Voice (TTS) | Voice Studio → Qwen3-TTS/Kokoro | Generate not clicked; engines on-demand unproven | BLOCKED BY ENVIRONMENT |
| 9 | Transcription (STT) | picker → Whisper | no file; Transcribe not clicked | BLOCKED BY ENVIRONMENT |
| 10 | Music | Music Studio → ACE-Step :8001 | engine STOPPED/DOWN; Start forbidden (loads GB) | BLOCKED BY ENVIRONMENT |
| 11 | Audio editing | picker → FFmpeg ops | Run not clicked; no input selected | PRESENT BUT UNVERIFIED |
| 12 | Video | Video Studio → FastMetal/Wan/LTX | READY is UI claim; Generate not clicked | PRESENT BUT UNVERIFIED |
| 13 | 3D | cards → remote GPU requirement | **no local MPS path exists** (honest RUNTIME BLOCKED) | BLOCKED BY ENVIRONMENT |
| 14 | RAG/knowledge | Knowledge screen → FTS5+F32 pipeline claims → embed :1234 | Index/Ask not clicked; embedding runtime OFF | BLOCKED BY ENVIRONMENT |
| 15 | Calculator/compute | screen → calc :17809 (UP, lsof) | Compute not clicked (§2); **prior Layer-7 UI PASS (400) stands as prior evidence** | PARTIALLY WORKING |
| 16 | Jobs/orchestration | JobsView → API list (200) → detail API (200) | **UI row-selection link** unverified (pk_10 caveated); badge= LIMIT 50 | PARTIALLY WORKING |
| 17 | File/library | Library → candidate outputs listing (541 Text JSON) | subtitle overclaims media; selection/inspector unverified | PARTIALLY WORKING |
| 18 | GitHub | gateway plugin tools (prior 5/5 anon PASS) | UI leg unverified; authed ops need credential | VERIFIED AUTOMATED ONLY (prior live) |
| 19 | Training/Colab | Training screen honest-empty; colab MCP sync healthy | no checkpoint; colab unpaired; Kaggle telemetry not ingested | BLOCKED BY ENVIRONMENT |
| 20 | Observability/evaluation | ObsLab → NextGenClient subprocess → scratch otel (env-inherited); Eval → MODEL_REGISTRY (16) | **DB label link false** (PK-UI-006); Run Suite not clicked | PARTIALLY WORKING |
| 21 | Plugin install/approval | Integrations → catalogue → MCPRegistry gates | install/approve clicks forbidden (§2); badge drift (PK-UI-003) | OWNER ACTION REQUIRED |

End-to-end (G.2 §9 critical gate: User → Model/Agent → ToolGateway → permission → MCPHub → server → result → UI → audit) was **not** completable live this phase: inference leg environment-blocked and UI leg audit-broken (PK-SEC-001). Backend sub-chains are suite/prior-proven; the full chain is honestly NOT VERIFIED end-to-end by Phase K.

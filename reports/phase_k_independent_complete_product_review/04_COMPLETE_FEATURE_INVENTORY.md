# Phase K — 04 Complete Feature Inventory (§6 Phase C)

One row per capability/sub-feature. Classification per §6 (exactly one): `VERIFIED LIVE` · `VERIFIED AUTOMATED ONLY` · `PARTIALLY WORKING` · `PRESENT BUT UNVERIFIED` · `BROKEN` · `BLOCKED BY ENVIRONMENT` · `OWNER ACTION REQUIRED` · `NOT IMPLEMENTED`. "Verified" always names its evidence level; nothing is called WORKING generically. Detail: files 05–14; matrix: file 16.

## Native app & shells

| Capability | UI visible | Source | Runtime responds | Executes | Truthful | Persists | Tests | Live evidence (Phase K) | Classification |
|---|---|---|---|---|---|---|---|---|---|
| Sidebar navigation (31 destinations) | yes | ContentView workspaces 13+12+6 | yes | n/a (nav only) | yes ("32 Workspaces" card excepted, PK-UI-005) | n/a | SWIFT-7 (mislabeled) | 41 fresh captures PID 14997 | PARTIALLY WORKING |
| Help screen (32nd case) | footer button | ContentView `.help` :344 | — | — | — | — | — | never freshly captured | PRESENT BUT UNVERIFIED |
| Overview dashboard | yes | SwiftUI | yes (process topology matches lsof) | read-only | mostly (44%/7741MB/swap match Performance screen) | n/a | — | pk_12 | VERIFIED LIVE (read surface) |
| Settings & Themes | yes | SwiftUI | yes (display) | edits forbidden/not clicked | yes | unknown (edits not performed) | — | pk_35 | PRESENT BUT UNVERIFIED (execution) |
| Security & Boundaries screen | yes | SwiftUI | yes (display) | Run audit not clicked | displayed values unverified this frame | n/a | — | pk_34 | PRESENT BUT UNVERIFIED |

## Chat / agent / models

| Capability | UI | Source | Runtime | Executes | Truthful | Persists | Tests | Live evidence | Classification |
|---|---|---|---|---|---|---|---|---|---|
| Chat conversation UI | yes | ChatRuntime | yes | send **not performed** (§2) | honest failure state shown | conversations.json (11 convs observed) | — | pk_04 (pre-existing failed reply) | PARTIALLY WORKING |
| Chat inference (LM :1234) | yes | studio_api:160 hardwire | **server OFF** | no | yes (empty-response error surfaced) | jobs ledger | E-suites (mocked paths) | `lms status` OFF; no :1234 listener | BLOCKED BY ENVIRONMENT |
| Model routing (`route_model`) | yes (pickers) | v1_routes:284 | 404 on running API | no | no (UI implies selectable) | n/a | — | direct HTTP 404 (file 19) | BROKEN (PK-CAP-404) |
| Model load/unload | yes | candidate MCP :555 | 404 (v1 absent) | no | — | n/a | — | 404 proof | BROKEN (PK-CAP-404) |
| Live Models list | yes | SwiftUI + LM metadata | shows 0 resident | Load not clicked | mixed counts (19 card vs 12 list) | n/a | — | pk_00/pk_01 | PARTIALLY WORKING |
| Vision (Gemma 12B etc.) | yes | CAP_NOTES vision→Gemma | server OFF | no | unknown | — | — | none live | BLOCKED BY ENVIRONMENT |
| Embeddings/RAG | yes (Knowledge screen) | rag pipeline UI claims FTS5+F32 | server OFF | Index/Ask not clicked | unknown | documents=1 canonical / 0 candidate | — | pk_30 display only | BLOCKED BY ENVIRONMENT |

## MCP / plugins (detail: files 05–07)

| Capability | UI | Source | Runtime | Executes | Truthful | Persists/audit | Tests | Live evidence | Classification |
|---|---|---|---|---|---|---|---|---|---|
| Native fs/sqlite/terminal/github/fetch (gateway built-ins) | chat tools | gateway | yes (prior isolated) | yes (prior) | yes | dual audit (gateway path) | G/E suites | prior raw accepted; not re-run (§3) | VERIFIED AUTOMATED ONLY (Phase K scope) |
| Native web/news search (Brave) | listed | Brave API | MISSING_API_KEY | no | yes (honest error) | n/a | — | prior raw | BLOCKED BY ENVIRONMENT (auth) |
| Native browser navigate | listed | session mgr | `engine_not_wired` honest | no | yes | n/a | — | prior raw | PARTIALLY WORKING |
| local-studio legacy reads (7) | yes | candidate MCP | yes | yes (prior) | yes | API ledger | phaseC | prior raw + Phase K legacy-200 spot checks | VERIFIED LIVE (reads, prior+spot) |
| local-studio v1 discover/list/providers/route/switch/unload (6) | yes | candidate MCP → v1 | **404** | no | no | n/a | — | **fresh direct HTTP 404** | **BROKEN (PK-CAP-404)** |
| local-studio writes (load/switch via jobs) | yes | candidate MCP | not executed | **no (safety)** | — | would write candidate DB | — | none (forbidden) | OWNER ACTION REQUIRED |
| shuttrr (20 tools) | yes | MCP→daemon | daemon down | discovery only | yes | n/a | phaseC sync | prior raw | BLOCKED BY ENVIRONMENT |
| colab (1 tool) | yes | MCP | sync healthy, unpaired | timeout (prior) | yes | n/a | phase4 P4-10 | fresh isolated sync 449 ms | BLOCKED BY ENVIRONMENT |
| Parallel search/fetch | plugin only | catalogue streamable_http | yes (prior keyless) | yes (prior) | yes | n/a | G.3 support test | prior raw (file 08 Layer-6) | IMPLEMENTED BUT NOT EXPOSED → PARTIALLY WORKING* |
| Playwright official (25) | MCP approved=0 | npx @playwright/mcp | 2 tools prior PASS | 2/25 prior | yes | n/a | — | prior raw | PARTIALLY WORKING |
| DuckDuckGo MCP | plugin installed, MCP 0/0 | uvx server | **handshake FAIL** | no | no (catalogue protos stale) | n/a | G.3 support | **fresh `-32022` reproduction** | **BROKEN (PK-MCP-001)** |
| Brave-official row (canonical) | plugin 1/1, MCP 0/0 | orphan registry row | uninstallable | no | no | n/a | — | fresh DB rows | BROKEN (registry orphan) |
| mcp-fetch-reference | catalogue | uvx fetch | install guard blocks | no | yes (by design) | n/a | — | catalogue | REGISTERED BUT NOT EXECUTABLE (by design) |
| Approval lifecycle (gateway) | dialog unverified | gateway+hub tokens | yes | yes (suite) | yes | durable dual audit | **G.3 11/11 fresh** | suite rc0 | VERIFIED AUTOMATED ONLY |
| Rate-limit atomicity (gateway) | n/a | hub/SQLite | yes | yes (suite) | yes | durable | G.3 barrier checks | suite rc0 | VERIFIED AUTOMATED ONLY |
| Swift-path audit durability | primary UI path | MCPToolBridge | in-memory only | yes (direct) | **no durable record** | **none** | SWIFT tests (presence) | source re-read + scratch audit=0 | **BROKEN (PK-SEC-001)** |

\* Layer-6 taxonomy term; Phase K §6-classified as PARTIALLY WORKING (backend executes, UI path unexposed because MCP approval=0).

## Feature screens (execution forbidden this phase — presence only)

| Capability | UI | Runtime claim | Executes (Phase K) | Classification |
|---|---|---|---|---|
| Calculator (EVAL :17809) | prefilled `17*23+9` | engine UP (lsof) | **Compute not clicked (§2)** | PARTIALLY WORKING (prior UI PASS stands; fresh = presence) |
| Image Studio | Create/Edit, pipeline, gallery (historical imgs) | MFlux on-demand UP claim | Generate not clicked | PRESENT BUT UNVERIFIED |
| Video Studio | FastMetal 5B READY claim | "installed and verified" (UI claim) | Generate not clicked | PRESENT BUT UNVERIFIED |
| 3D Studio | 2 models listed | **RUNTIME BLOCKED honest** | n/a (impossible local) | BLOCKED BY ENVIRONMENT (honest) |
| Voice Studio (TTS) | Qwen3-TTS/Kokoro | READY strip shown | Generate not clicked | BLOCKED BY ENVIRONMENT (engines off) |
| Transcription (Whisper) | no file selected | — | Transcribe not clicked | BLOCKED BY ENVIRONMENT |
| Music Studio (ACE-Step) | STANDBY, engine STOPPED | :8001 DOWN | Start/Generate not clicked | BLOCKED BY ENVIRONMENT (honest) |
| Audio Editor (FFmpeg ×9) | normalize picker, no input | — | Run not clicked | PRESENT BUT UNVERIFIED |
| Knowledge/RAG | pipeline claims, no file | — | Index/Ask not clicked | BLOCKED BY ENVIRONMENT |
| Dataset Lab | 0 datasets honest | — | Import/Inspect not clicked | PRESENT BUT UNVERIFIED (honest empty) |
| Training Studio | MLX LM 0.32.2 | "No trainable checkpoint is present" honest | none started | PRESENT BUT UNVERIFIED (honest) |
| Experiments/Unsloth/Comfy | validator copy; Comfy OFFLINE | VALIDATED pill pre-existing (QA did not click) | none | PRESENT BUT UNVERIFIED |
| Workflows (5 stages) | declarative cards | all "Not executed" honest | none | PRESENT BUT UNVERIFIED (honest) |
| Performance & Telemetry | GREEN, charts | values match Overview | read-only | VERIFIED LIVE (read surface) |
| Observability Lab | Local Only, 0/0/0 | reads **scratch** (label wrong) | read-only | PARTIALLY WORKING (PK-UI-006 label) |
| Usage Analytics | 43 requests | **= candidate usage_events (proven)** | read-only | VERIFIED LIVE (read surface) |
| Jobs & Scheduler | "50 jobs" badge, rows, Select-a-job pane | list+detail backend 200; UI selection unverified | row-click ×1 no selection (pk_10) | PARTIALLY WORKING (PK-UI-001/002 narrowed) |
| API Server screen | UP/DOWN per port | matches lsof exactly | read-only | VERIFIED LIVE (read surface) |
| Compute Fabric | 6 providers, 36.0h quota labelled hardcoded | "1 verified" provider | no provider buttons clicked | PARTIALLY WORKING |
| Developer/Codegen | 4-step loop claims | Generate leg blocked (LM off) | Run not clicked | BLOCKED BY ENVIRONMENT |
| Evaluation Lab | 16 registry / 0 live / 0 runs | Run Suite not clicked | none | PRESENT BUT UNVERIFIED |
| Library (541 assets) | all-Text candidate JSON list | subtitle claims images/audio/video | Refresh not clicked | PARTIALLY WORKING (PK-UI-007 count honesty) |
| Downloads (11 cached) | HF-cache inventory, 10 COMPLETE + 1 INCOMPLETE | inventory ≠ execution | Refresh snapshot not clicked | PRESENT BUT UNVERIFIED (execution) |
| Runtimes & Services | 6/10 active | ported rows match lsof; MFlux/MLX-Audio UP = on-demand claim | Start not clicked | PARTIALLY WORKING |
| Integrations | badge drifts (source-dependent) | `ManagementViews.swift:146` | none clicked | PARTIALLY WORKING (PK-UI-003) |
| Model Library | 19 models table | all Idle | Load not clicked | PARTIALLY WORKING (count surface) |

**Totals (distinct capabilities above, ~44 rows):** VERIFIED LIVE 5 (Overview, Performance, Usage, API Server read surfaces + local-studio legacy reads) · VERIFIED AUTOMATED ONLY 3 (native built-ins group, approval, rate-limit) · PARTIALLY WORKING 12 · PRESENT BUT UNVERIFIED 10 · BROKEN 4 · BLOCKED BY ENVIRONMENT 9 · OWNER ACTION REQUIRED 1 · NOT IMPLEMENTED 0 (Help counted PRESENT). Machine-readable matrix: `raw/acceptance_matrix_pk.csv` (file 16).

# AI Studio Feature Inventory (Forensic QA, read-only)
App: v1.5.35 (build 1), com.abhijeet.aistudio.native, arm64 adhoc, SHA-256 8c00db628e6c42d70e077be663275283b5148a76842c3c7069e694896fde2d4b
Repo HEAD: 738b4c2022148ca92fd1e40c22c08185bf328cf9 (main). Installed app byte-identical to candidate build (verified).
Sidebar: NavigationSplitView (min 196 / ideal 216 / max 300pt), 32 Workspace destinations in 3 groups + Help. Command Palette sheet, toast overlay, FloatingAssistant, StatusBar.

## Control Center (13)
F-001 Overview — dashboard cards (memory headroom, swap, compressor, disk), pipeline topology. UI entry: sidebar Overview. Backend: local probes + :17802. Status: Pass (screenshot UI-011).
F-002 Live Models — resident/available/leases/jobs cards, load/unload. Backend: LM Studio :1234 (UP, 0 loaded) + leases DB. Screenshot UI-012. Status: Partial (empty state only; load not exercised read-only).
F-003 Usage — analytics ledger (36 requests, P50/P95, throughput). Backend: studio_api :17802. Screenshot UI-013. Status: Partial (display verified; export not exercised).
F-004 Observability Lab — local OTel traces/spans, privacy mode. Backend: integrations/observability/telemetry.py (hand-rolled W3C, OTLP manual). Screenshot UI-014 (empty, 0 traces corroborates DB otel_*=0). Status: Partial.
F-005 Evaluation Lab — suites + inspector. Backend: integrations/evals/runner.py via LM Studio :1234 / gateway :17817 (DOWN). Screenshot UI-015 (0 runs). Inspect AI/Promptfoo DETECTION ONLY (never invoked) — defect. Status: Fail (labeling) / Partial (native scorer code present).
F-006 Compute — providers/nodes/quota topology. Backend: compute_fabric :17810. Screenshot UI-016 (6 providers, GPU quota honestly labeled "hardcoded default, unverified"). Status: Partial.
F-007 Training — MLX LoRA manifest builder (native, NO Unsloth). Screenshot UI-017. Status: Partial.
F-008 Experiments & Comfy — MLflow export list + Unsloth T4 validator + ComfyUI card. Screenshot UI-018 (3 COMPLETED runs match DB; Comfy OFFLINE OPTIONAL :8188). Status: Partial (see integrations).
F-009 Dataset Lab — import/inspect, SHA-256 provenance. Screenshot UI-019 (0 datasets). Core: integrations/datasets/dataset_lab.py (jsonl/csv/json stdlib; parquet needs pyarrow absent). Status: Partial.
F-010 Workflows — 5-stage pipeline contracts, all "Not executed". Screenshot UI-020. Status: Partial (display only).
F-011 Performance — memory/swap telemetry charts. Screenshot UI-021. Status: Partial.
F-012 Jobs — scheduler queue, lanes, ledger table. Screenshot UI-022 (50 jobs; JOB-ID column vertical-wrap anomaly). Status: Partial + defect candidate.
F-013 API Server — scoped clients, token auth display. Screenshot UI-023 (:17802). Status: Partial (display; token never read/printed).

## AI Workspace (12)
F-014 Chat — conversation + tool calls. NOT CAPTURED (lock screen blocked). MCP chat path dead-code defect (static). Status: Blocked (capture) / Fail (MCP validation, static).
F-015 Developer — verified codegen. Screenshot UI-025. Status: Partial.
F-016 Image Studio — NOT CAPTURED (blocked). Status: Blocked.
F-017 Video Studio — Screenshot UI-027 (FastMetal 5B). Status: Partial.
F-018 3D Studio — NOT CAPTURED (blocked). Status: Blocked.
F-019 Library — 77 generated files list. Screenshot UI-029. Status: Partial.
F-020 Voice Studio — NOT CAPTURED (blocked). Status: Blocked.
F-021 Transcription — NOT CAPTURED (blocked). Status: Blocked.
F-022 Music Studio — NOT CAPTURED (blocked). Status: Blocked.
F-023 Audio Editor — NOT CAPTURED (blocked). Status: Blocked.
F-024 Knowledge — NOT CAPTURED (blocked). Status: Blocked.
F-025 Calculator — NOT CAPTURED (blocked; backend calc conformance 41/41 via tests). Status: Blocked (UI) / Pass (engine tests).

## Management (7)
F-026 Model Library — NOT CAPTURED (blocked). Registry drift defect (disjoint local vs main sets). Status: Blocked / Fail (drift, artifact-verified).
F-027 Downloads — NOT CAPTURED (blocked). Status: Blocked.
F-028 Runtimes — NOT CAPTURED (blocked). Status: Blocked.
F-029 Integrations — NOT CAPTURED (blocked); integration matrix below. Status: Blocked (UI).
F-030 Security — NOT CAPTURED (blocked); static audit in security report. Status: Blocked (UI).
F-031 Settings — NOT CAPTURED (blocked). Status: Blocked.
F-032 Help — NOT CAPTURED (blocked). Status: Blocked.

## Backend services (live-verified)
studio_api :17802 (401 on /health = auth-gated; root 200), calc :17809, compute_fabric :17810 (401), LM Studio :1234 (200, 0 models loaded). Gateway :17817 DOWN. ComfyUI :8188 DOWN. Ollama :11434 absent. Langfuse :3000 absent (no code).

## Integrations summary
Kaggle/Unsloth T4: AVAILABLE_AND_VERIFIED (downloaded CUDA artifacts: aistudiogpureal2, aistudio-gpusmoke-0f96ecbc 2xT4 fp16_verified, aistudio-unslothsmoke-0eb8239f QLoRA 5-step). MLflow: OPTIONAL_DEPENDENCY_MISSING + honest fallback bundle (5 synthetic/test bundles in reports/mlflow_bundles — defect). ComfyUI: CONFIGURED_BUT_OFFLINE. LM Studio: UP. MCP gated Python hub vs native Swift bridge divergence — defects.

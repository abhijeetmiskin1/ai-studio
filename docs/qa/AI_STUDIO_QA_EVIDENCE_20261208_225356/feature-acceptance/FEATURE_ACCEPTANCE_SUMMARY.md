# Feature Acceptance Summary (read-only)
Model Registry/DB: integrity ok + FK pass on COPIES (36 user tables, user_version 0); models=0 rows; jobs=327 (COMPLETED 272/CANCELLED 27/FAILED 23/INTERRUPTED 5). Committed schema covers ~8/31 tables; ~23 tables undocumented in SQL (drift). Registries disjoint: main 20 entries vs local 8 models, ZERO ID overlap — genuine drift defect.
MCP: gated hub passes tests (30/30 suite incl. 409 mutated-args + audit redaction + stdio timeout-kill); native bridge ungated + chat path dead (static, labeled).
Eval Lab: native runner real vs LM Studio (code); NO live artifact exists (all 8 baseline JSONs mock: 0.0ms, token=wordcount); Inspect/Promptfoo detect-only. DB eval_runs=0 corroborates.
Observability: local-only enforced in code; DB otel_*=0; UI empty state matches. Hand-rolled W3C (not OTel SDK) — naming honesty note.
Kaggle: verified via downloaded artifacts (2xT4 fp16_verified; Unsloth QLoRA 5-step real checkpoint). No new submissions. One smoke dir (-808789cf) script-only, no outputs.
Unsloth: Apple Silicon correctly refused UNSLOTH_CUDA_REQUIRED; T4 guardrails (VRAM/precision/optimizer/seq) enforced + ast.parse validated.
MLflow: SDK absent both interpreters; fallback bundles written (5 synthetic test bundles with placeholder sha "abc123" — defect: indistinguishable from real exports without reading mlflow_sdk_installed=false).
ComfyUI: CONFIGURED_BUT_OFFLINE :8188 (conn fail verified); honest OPTIONAL labeling.
Dataset Lab: stdlib formats complete; parquet OPTIONAL_DEPENDENCY_MISSING (pyarrow absent, clear error); tamper block tested; HF zero-download REST (code).


## Final acceptance addendum (2026-12-09 recapture round)
- All 32 destinations screenshot-verified (35 filed UI images). UI presence alone was never used as functional PASS.
- Live-state observations corroborating DB/code: Live Models 0 resident (models=0); Model Library 20 models; Downloads 0 cached; Integrations 1 MCP (mcp_servers=0 rows in DB — UI count is from its own registry file, see BUG-0005 context); Runtimes 7/10 active; Security shows API bind 127.0.0.1:17802; Calculator screen present (engine 41/41 conformance executed).
- Walk-script lesson recorded: Down-arrow focus lands in-page (Voice Studio controls) unless sidebar row has focus — captured in BUG-0016 evidence; the 'v5-audio-editor' walk save was a FALSE POSITIVE (Voice Studio frame; word 'audio' in subtitle) and was renamed v5-audio-editor-FALSEPOS-voice.png, never filed. Round-2 with tightened keywords captured the genuine Audio Editor.
- Headless finding preserved: `scroll` AppleEvents do not move the sidebar (controlled before/after OCR identical) — BUG-0016.

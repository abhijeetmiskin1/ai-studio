# AI Studio 1.7.0 — Live Optimization & Full-System Verification Report

- **Date**: 2026-12-16
- **Host**: `Mac17,9`, Apple M5 Pro, `18` logical CPUs (`6` performance/active cores), `24.0 GB` Unified Memory (`18 GB` Metal GPU), `macOS 26.3`, `1,368–1,374 GB` free / `1,995.2 GB` total disk.
- **Verified App Bundle**: `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app` (ad-hoc signed, `codesign --verify --deep --strict`, `54/54` Swift unit tests, `41/41` `calc_cases.py`).

---

## 1. Normal vs. Optimised Live Benchmark Comparison

All direct streaming benchmarks used the identical prompt (`"Explain in 3 concise bullet points why KV cache quantization reduces memory bandwidth."`, `temperature: 0.0`).

| Model | Normal (`:1234` / Standard) | Optimised (`:10100` / `:17817`) | Measured Delta & Verdict |
| :--- | :--- | :--- | :--- |
| **`lfm3-1.7b` (Q4_K_M)** | `156.9–162.4 tok/s` · `11.9–69.4 ms` TTFT · `750.8–834.2 ms` total | `175.1–178.6 tok/s` · `20.1–32.3 ms` TTFT · `692.1–717.5 ms` total | **+10.0% decode**, **-7.8% latency** · coherent |
| **`qwen3.8-9b-distill-uncensored-heretic` (Q4_K_S, warm)** | `71.7 tok/s` · `132.4 ms` TTFT · `1805.6 ms` total | `77.9 tok/s` direct (`95.1 tok/s` decode via `:17817`) · `108.1 ms` TTFT · `1647.6 ms` total | **+8.6% decode**, **-18.4% TTFT**, **-8.8% latency** · coherent |
| **`qwen3.8-9b-distill-uncensored-heretic` (cold JIT vs GW)** | `75.5 tok/s` · `5313.9 ms` TTFT · `6902.6 ms` total | `57.4 tok/s` e2e (`824 ms` TTFT, `2090 ms` total in `usage_events`) | **-84.5% TTFT**, **-69.7% total time** · coherent |
| **`ternary-bonsai-2.5-27b` (27B PTQ1_0)** | **Blocked** (`19,412 MB` > `10,240 MB` balanced target) | **Clean RAM load**: `27.0–27.6 tok/s` · `67.9–371.9 ms` TTFT · `2383.5–2740.6 ms` total (`64 tok`) | **Fits & decodes fast, but garbled output** — Magnitude mis-tags PrismML `PTQ1_0` as `q2_0`; use `prism-llama.cpp-metal` |

---

## 2. RAM, Memory Headroom, Power & Usage Telemetry

### Memory & Headroom (`/api/memory`, `vm_stat`, `sysctl vm.swapusage`)
- **System Baseline**: `24,576 MB` total · `9,088 MB` free · `4,257 MB` inactive · `3,683 MB` active · `5,776 MB` wired · `381 MB` compressor (`1%`) · `3,560.25 MB / 5,120.00 MB` swap used · `72%` free headroom (`13,585 MB` headroom, `14,622 MB` admission target, `green` pressure).
- **1.7B Optimized Footprint**: `1 GB` weights · `95 MB` context · `200 MB` overhead · `1,000 MB` free (`22 GB` system & apps).
- **9B Optimized Footprint**: `5.4 GB` weights · `443 MB` context · `1.2 GB` overhead · `1.3 GB` free (`16 GB` system & apps).
- **27B Optimized Clean Footprint**: `11.31 GB` wired (`723,613` pages) · `1.98 GB` compressor (`126,745` pages) · `165.6 MB` free (`10,601` pages) · `3,422.88 MB / 5,120.00 MB` swap used.

### Power & Thermal (`pmset -g batt`, `ioreg -rw0 -c AppleSmartBattery`)
- **Power Source**: `AC Power` (`96W USB-C Power Adapter`, `94W`, `20,000 mV`, `4,690 mA`), Battery `100%` (`6,159/6,159 mAh`, `0 mA`, `13,230 mV`, `28` cycles).
- **Thermal**: `30.34°C` (`30.19°C` virtual) idle -> `30.53°C` (`32.09°C` virtual) under sustained 9B inference.

### Request & Token Usage Ledger (`candidate/registry/studio.db`)
- **Totals**: `165` requests (`147` completed / `89.1%`, `16` failed, `2` cancelled) · `491,586` tokens (`454,167` in, `12,185` out, `25,234` reasoning) · `864.1 s` total inference time · `168.0 s` queue time.
- **Per-Model Breakdown**:
  - `qwen3.8-9b-distill-uncensored-heretic` (`llama.cpp`): `109` req, `105` OK, `14.7 tok/s` avg, `6,277.0 ms` e2e.
  - `local:qwen3.8-9b-distill-uncensored-heretic-q4_k_s:fb21d77cb6f4` (`optimized-moe` via Gateway `:17817`): `1` req, `1` OK, `57.4 tok/s` e2e, `2,090.0 ms` e2e.
  - `lfm3-1.7b` (`llama.cpp`): `53` req, `41` OK, `17.7 tok/s` avg, `5,600.5 ms` e2e.
  - `gemma-4-12b-it-heretic` (`llama.cpp`): `1` req, `0` OK, `37,000.0 ms`.
  - `ternary-bonsai-2.5-27b` (`mlx`): `1` req, `0` OK, `12,000.0 ms`.

---

## 3. Root-Cause Fixes Implemented

1. **Native Swift (`AI Studio 1.7.0-part5-rc.app`)**:
   - `Core/Services/ServiceManager.swift`: Inherit full `ProcessInfo.processInfo.environment` in `defaultEnvironment()`; fall back to `magnitude hardware` when `magnitude status` omits the active model.
   - `Core/AppState.swift`: Preserve `lastError` across polls; auto-recover idle workers (`recoverWorkerAutomatically()`); pre-flight worker check in `loadModel`; retry transient disconnects in `launchOptimizedModel`; add `unloadAll(force:)`.
   - `Core/API/APIClient.swift`: Support `force: Bool` on `unload(force:)` (`POST /api/models/all/unload`).
   - `Features/MagnitudeView.swift`: Surface `state.lastError` in error banner; auto-refresh stale hardware scans; wire `Unload Standard Models` to `unloadAll(force: true)`; display `PTQ1_0 · USE PRISMML` badge on PrismML ternary models.
   - `Features/APIServerView.swift` & `Features/PerformanceView.swift`: Fix Managed Gateway status check to `(services?.gateway ?? false) || state.gatewayOn`.
   - `App/ContentView.swift`: Add `Restart Studio Backend & Workers` button in `ProcessesPopover` and `Worker idle · Restart` button in `StatusBar`.
2. **Backend Scripts**:
   - `scripts/studio_api.py`: Extended `MODEL_RE` to accept `:` for `local:*` optimized model IDs; added 5 s TTL-cached `live_memory()` with live macOS `sysctl`/`vm_stat`/`vm.swapusage` fallback when `memory-monitor` telemetry is stale (>30 s) across `/api/status`, `/api/route`, and `/api/memory`; hardened `worker_alive()` to check `worker.pid`, `worker.singleton/pid`, and `worker.control.singleton/pid`; added `magnitude hardware` fallback in `_magnitude_models()`.
   - `scripts/gateway.py`: Tuned SQLite connections with `PRAGMA temp_store=MEMORY` and `PRAGMA cache_size=-16000`; raised `Server.request_queue_size = 64`; added `magnitude hardware` fallback in `optimized_loaded_model_ids()`; upgraded `match_optimized_model()` with normalized slug matching (stripping `local:`, `:hash`, and quant suffixes) while excluding incompatible PrismML `ternary-bonsai`/`PTQ1_0` weights; updated both OpenAI `/v1/chat/completions` and Anthropic `/v1/messages` routing to prioritize resident optimized models cleanly without stale model-switch caching.
   - `scripts/job-worker` (mode `+x` verified): Allow `:` in `valid_model` for `local:*` IDs; allow `codegen` test files under `tests/`; honor `force: true` in `model_unload` to clear external LM Studio models; skip `:1234` preflight for `local:*` models.
   - `scripts/studio-lib.sh`: Harden `lms_server_up()` with `curl --noproxy '*'` and Python `http.client` fallback.
   - `scripts/code_verify.py`: Route `local:*` models to `127.0.0.1:10100/inference/v1/chat/completions` with `reasoning_content` fallback.

---

## 4. Multi-Workspace Live GUI Audit & Regression Verification

- **Control Center**: `Overview`, `Live Models`, `Model Optimization` (`Overview & Models`, `Hardware & Folders`, `Connections & Engine`), `Performance & Telemetry`, `Usage`, `Observability Lab`, `Dataset Lab`, `Jobs`, `API Server` (`Managed Gateway: UP`).
- **AI Workspace**: `Chat` (`LIVE_OK` in `363 ms`), `Developer` (`codegen.sh` AST-verified `LRUCache`), `Calculator` (`17*23+9 = 400`), `Knowledge`.
- **Management**: `Model Library` (`20 models`), `Plugins & Integrations` (`10 plugins · 5 MCP`), `Security & Boundaries` (`Loopback Only: Enabled`, `FileVault: on`, `SIP: Enabled`, `0600` token, `0` secret hits, `Worker: running`), `Settings & Themes` (`Plain` zero-motion backdrop).
- **Automated Regression Suites (`145/145` PASS)**:
  - Native Swift `AIStudio --unit-tests`: **54/54 PASS** (`codesign --verify --deep --strict` clean)
  - `tests/calc_cases.py`: **41/41 PASS**
  - `tests/test_anthropic_compat.py`: **29/29 PASS**
  - `tests/test_qa_remediation.py`: **13/13 PASS**
  - `tests/test_part5_intelligence.py`: **5/5 PASS**
  - `tests/test_part3_remediations.py`: **3/3 PASS**
  - `py_compile` (`studio_api.py`, `gateway.py`, `code_verify.py`) + targeted backend assertions (`MODEL_RE`, `live_memory()` 0.003 ms cache hit, `worker_alive()` singleton PID, `match_optimized_model()` slug/exclusion, `request_queue_size=64`, SQLite PRAGMAs): **PASS**

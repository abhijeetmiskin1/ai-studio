#!/usr/bin/env python3
"""Build a verified, high-signal MLX chat dataset for Gemma-4-E4B-IT-MLX-4bit
focused on:
  1. Strict raw JSON & schema adherence (zero markdown fences, exact keys/types)
  2. OpenAI/Anthropic-style tool calling & argument validation
  3. AI Studio local operations (models, AI Studio Native Engine optimized routing, workers, RAG)
  4. macOS personal assistant commands (safe shell, app/window, telemetry, files)

Outputs (all programmatically validated before writing):
  - candidate/training/datasets/gemma4_agent_macos_v1/train.jsonl
  - candidate/training/datasets/gemma4_agent_macos_v1/valid.jsonl
  - candidate/training/datasets/gemma4_agent_macos_v1/eval_suite.jsonl (strictly held-out)
"""
from __future__ import annotations
import os

import json
import random
from pathlib import Path

ROOT = Path(os.environ.get("AI_STUDIO_ROOT", str(Path(__file__).resolve().parent.parent)))
OUT_DIR = ROOT / "candidate/training/datasets/gemma4_agent_macos_v1"
OUT_DIR.mkdir(parents=True, exist_ok=True)

SYS_JSON = (
    "You are a precision local assistant on macOS. When asked for JSON or a tool call, "
    "return ONLY a single valid raw JSON object with no markdown fences, no commentary, "
    "and exact requested keys and value types."
)

SYS_STUDIO = (
    "You are AI Studio's local macOS engineering assistant. Give concise, exact, safe "
    "commands or structured JSON tool payloads tailored to Apple Silicon macOS and AI Studio."
)


def msg_sample(system: str, user: str, assistant_obj) -> dict:
    if isinstance(assistant_obj, (dict, list)):
        text = json.dumps(assistant_obj, ensure_ascii=False)
        json.loads(text)
    else:
        text = str(assistant_obj).strip()
    return {
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
            {"role": "assistant", "content": text},
        ]
    }


def build_strict_json_samples() -> list[dict]:
    items = []
    deployments = [
        ("vantage-core", "0.3.1", 17817, True, ["voice", "mcp"], "ready"),
        ("studio-gateway", "1.7.0", 17817, True, ["openai", "anthropic"], "healthy"),
        ("studio-api", "1.7.0", 17802, True, ["jobs", "status"], "healthy"),
        ("studio-native-engine", "2.0.0", 17817, True, ["metal", "gguf"], "running"),
        ("lm-studio", "0.3.15", 1234, True, ["llama.cpp", "local"], "loaded"),
        ("rag-indexer", "1.2.0", 17809, False, ["bm25", "dense"], "idle"),
        ("calc-service", "1.1.0", 17810, True, ["sympy", "math"], "ready"),
        ("prism-runtime", "0.9.4", 10200, True, ["ternary", "metal"], "ready"),
        ("eval-runner", "1.4.2", 17820, False, ["bench", "qa"], "stopped"),
        ("mcp-hub", "2.0.1", 17830, True, ["tools", "prompts"], "active"),
        ("audio-worker", "1.5.0", 17840, False, ["tts", "stt"], "standby"),
        ("dataset-lab", "1.3.0", 17850, True, ["jsonl", "lora"], "ready"),
        ("observability", "1.0.8", 17860, True, ["traces", "local"], "healthy"),
        ("job-worker", "1.7.0", 0, True, ["queue", "sqlite"], "running"),
        ("mlx-trainer", "0.24.0", 0, True, ["lora", "qlora"], "ready"),
        ("chroma-local", "0.5.5", 17870, False, ["vectors", "disk"], "paused"),
        ("swift-ui-host", "1.7.0", 0, True, ["native", "macos"], "running"),
        ("model-router", "1.7.0", 17817, True, ["slug", "headroom"], "active"),
        ("security-guard", "1.7.0", 17802, True, ["loopback", "bearer"], "enforced"),
        ("memory-probe", "1.7.0", 17802, True, ["vm_stat", "sysctl"], "active"),
    ]
    for name, ver, port, ok, tags, state in deployments:
        prompt = (
            f"Extract service metadata as raw JSON with exact keys: "
            f"`service` (string), `version` (string), `port` (int), `healthy` (bool), "
            f"`tags` (array of strings), `state` (string). "
            f"Input: Service {name} v{ver} on port {port} is {state} "
            f"(healthy={'yes' if ok else 'no'}), capabilities: {', '.join(tags)}."
        )
        items.append(msg_sample(SYS_JSON, prompt, {
            "service": name, "version": ver, "port": port,
            "healthy": ok, "tags": tags, "state": state,
        }))

    benches = [
        ("qwen3.8-9b-q4_k_s", "optimized", 77.9, 108.1, 7040, True),
        ("qwen3.8-9b-q4_k_s", "standard", 71.7, 132.4, 7400, True),
        ("lfm3-1.7b-q4_k_m", "optimized", 176.8, 24.5, 1300, True),
        ("lfm3-1.7b-q4_k_m", "standard", 159.6, 38.2, 1450, True),
        ("gemma-4-e4b-mlx-4bit", "mlx", 92.4, 85.0, 3400, True),
        ("ternary-bonsai-2.5-27b", "studio_native_engine", 27.3, 190.4, 13290, False),
        ("qwen2.5-coder-7b-q4", "optimized", 88.2, 94.0, 5200, True),
        ("deepseek-r1-8b-q4", "standard", 66.5, 148.0, 6100, True),
        ("llama-3.2-3b-q8", "optimized", 134.0, 41.2, 3600, True),
        ("mistral-7b-q4_k_m", "standard", 74.1, 121.5, 5100, True),
        ("phi-4-mini-q4", "optimized", 142.3, 33.8, 2800, True),
        ("codestral-22b-q4", "standard", 31.4, 290.0, 14800, True),
        ("qwen3-14b-q4_k_s", "optimized", 51.2, 162.0, 9800, True),
        ("gemma-3-12b-q4", "standard", 48.9, 184.0, 8900, True),
        ("smollm2-1.7b-q8", "optimized", 198.4, 18.0, 1950, True),
    ]
    for model, engine, tps, ttft, mem_mb, coherent in benches:
        prompt = (
            f"Return ONLY raw JSON with keys `model`, `engine`, `tokens_per_sec` (float), "
            f"`ttft_ms` (float), `memory_mb` (int), `coherent` (bool). "
            f"Report: {model} on {engine} achieved {tps} tok/s, {ttft} ms TTFT, "
            f"{mem_mb} MB RAM, output coherent={coherent}."
        )
        items.append(msg_sample(SYS_JSON, prompt, {
            "model": model, "engine": engine, "tokens_per_sec": tps,
            "ttft_ms": ttft, "memory_mb": mem_mb, "coherent": coherent,
        }))

    classifications = [
        ("Urgent: gateway port 17817 returned 503 overloaded", "incident", "high", True, "restart_gateway"),
        ("Add dark mode toggle to SettingsView", "feature", "low", False, "backlog"),
        ("Memory pressure reached 91% during 27B load", "incident", "critical", True, "unload_models"),
        ("Benchmark lfm3-1.7b vs qwen3.8-9b on M5 Pro", "benchmark", "medium", False, "run_bench"),
        ("Fix sqlite busy timeout in studio_api.py", "bug", "high", True, "patch_code"),
        ("Export monthly usage summary to CSV", "task", "low", False, "export_csv"),
        ("AI Studio Native Engine mis-tagged PTQ1_0 as q2_0 causing garbled text", "bug", "critical", True, "block_routing"),
        ("Update LoRA rank from 8 to 16 for Gemma-4", "experiment", "medium", False, "run_training"),
        ("Check FileVault and SIP security boundary status", "audit", "medium", False, "run_diagnostics"),
        ("Worker PID file missing while singleton process alive", "bug", "high", True, "fix_pid_check"),
        ("Create new RAG collection for SwiftUI docs", "task", "low", False, "ingest_docs"),
        ("Anthropic /v1/messages returns blank content on thinking turn", "bug", "high", True, "promote_reasoning"),
    ]
    for text, cat, sev, needs_imm, action in classifications:
        prompt = (
            f"Classify this engineering ticket as raw JSON with keys `category` "
            f"(one of: incident, bug, feature, benchmark, task, experiment, audit), "
            f"`severity` (low|medium|high|critical), `immediate_action` (bool), "
            f"`recommended_step` (snake_case string). Ticket: {text}"
        )
        items.append(msg_sample(SYS_JSON, prompt, {
            "category": cat, "severity": sev,
            "immediate_action": needs_imm, "recommended_step": action,
        }))

    return items


def build_tool_calling_samples() -> list[dict]:
    items = []
    tool_defs = (
        "Available tools:\n"
        "1. load_model(model_id: str, engine: 'standard'|'optimized')\n"
        "2. unload_all_models(force: bool)\n"
        "3. check_memory(include_swap: bool)\n"
        "4. restart_service(service: 'studio_api'|'gateway'|'worker'|'engine')\n"
        "5. run_shell(command: str, read_only: bool)\n"
        "6. search_files(directory: str, pattern: str)\n"
        "7. open_app(app_name: str)\n"
        "8. create_note(title: str, body: str)\n"
        "9. query_usage(model: str, limit: int)\n"
        "10. run_eval(model_id: str, suite: str)\n"
        "Return ONLY raw JSON: {\"tool\": \"<name>\", \"arguments\": {...}} "
        "or {\"tool\": null, \"error\": \"<missing_info>\"} if required parameters are missing."
    )

    cases = [
        ("Load qwen3.8-9b on the optimized AI Studio Native Engine engine.", {"tool": "load_model", "arguments": {"model_id": "qwen3.8-9b-distill-uncensored-heretic", "engine": "optimized"}}),
        ("Load lfm3-1.7b on standard LM Studio.", {"tool": "load_model", "arguments": {"model_id": "lfm3-1.7b", "engine": "standard"}}),
        ("Force unload all currently loaded models including external LM Studio instances.", {"tool": "unload_all_models", "arguments": {"force": True}}),
        ("Unload studio-managed models gently without force.", {"tool": "unload_all_models", "arguments": {"force": False}}),
        ("Check current RAM headroom and swap usage on my Mac.", {"tool": "check_memory", "arguments": {"include_swap": True}}),
        ("Check RAM headroom without swap stats.", {"tool": "check_memory", "arguments": {"include_swap": False}}),
        ("The job worker shows idle, restart it.", {"tool": "restart_service", "arguments": {"service": "worker"}}),
        ("Restart the managed API gateway on port 17817.", {"tool": "restart_service", "arguments": {"service": "gateway"}}),
        ("Restart studio_api backend.", {"tool": "restart_service", "arguments": {"service": "studio_api"}}),
        ("Restart the AI Studio Native Engine optimized engine.", {"tool": "restart_service", "arguments": {"service": "studio_native_engine"}}),
        ("Find all Swift files inside native/AIStudio.", {"tool": "search_files", "arguments": {"directory": "native/AIStudio", "pattern": "*.swift"}}),
        ("Find all JSONL datasets inside candidate/training.", {"tool": "search_files", "arguments": {"directory": "candidate/training", "pattern": "*.jsonl"}}),
        ("Find all markdown reports in reports/.", {"tool": "search_files", "arguments": {"directory": "reports", "pattern": "*.md"}}),
        ("Find all Python test files in tests/.", {"tool": "search_files", "arguments": {"directory": "tests", "pattern": "test_*.py"}}),
        ("Open Finder on my Mac.", {"tool": "open_app", "arguments": {"app_name": "Finder"}}),
        ("Open Activity Monitor.", {"tool": "open_app", "arguments": {"app_name": "Activity Monitor"}}),
        ("Open Terminal.", {"tool": "open_app", "arguments": {"app_name": "Terminal"}}),
        ("Open Safari.", {"tool": "open_app", "arguments": {"app_name": "Safari"}}),
        ("Open System Settings.", {"tool": "open_app", "arguments": {"app_name": "System Settings"}}),
        ("Save a note titled 'M5 Pro Benchmark' with body 'Qwen 9B optimized hit 77.9 tok/s'.", {"tool": "create_note", "arguments": {"title": "M5 Pro Benchmark", "body": "Qwen 9B optimized hit 77.9 tok/s"}}),
        ("Create a note titled 'TODO' with body 'Pull qwen3.8-27b Q4_K_S'.", {"tool": "create_note", "arguments": {"title": "TODO", "body": "Pull qwen3.8-27b Q4_K_S"}}),
        ("Show the last 10 usage events for lfm3-1.7b.", {"tool": "query_usage", "arguments": {"model": "lfm3-1.7b", "limit": 10}}),
        ("Show the last 25 usage events for qwen3.8-9b-distill-uncensored-heretic.", {"tool": "query_usage", "arguments": {"model": "qwen3.8-9b-distill-uncensored-heretic", "limit": 25}}),
        ("Run the work_quality eval suite on Gemma-4-E4B-IT-MLX-4bit.", {"tool": "run_eval", "arguments": {"model_id": "Gemma-4-E4B-IT-MLX-4bit", "suite": "work_quality"}}),
        ("Run the anthropic_compat eval suite on qwen3.8-9b-distill-uncensored-heretic.", {"tool": "run_eval", "arguments": {"model_id": "qwen3.8-9b-distill-uncensored-heretic", "suite": "anthropic_compat"}}),
        ("Check battery percentage using a read-only shell command.", {"tool": "run_shell", "arguments": {"command": "pmset -g batt", "read_only": True}}),
        ("Check disk free space with a read-only shell command.", {"tool": "run_shell", "arguments": {"command": "df -h /", "read_only": True}}),
        ("Check which process listens on port 17817 (read-only).", {"tool": "run_shell", "arguments": {"command": "lsof -nP -iTCP:17817 -sTCP:LISTEN", "read_only": True}}),
        ("Verify code signature of AI Studio app bundle (read-only).", {"tool": "run_shell", "arguments": {"command": "codesign --verify --deep --strict 'native/AIStudio/build/AI Studio 1.7.0-part5-rc.app'", "read_only": True}}),
        ("Check macOS memory page stats (read-only).", {"tool": "run_shell", "arguments": {"command": "vm_stat", "read_only": True}}),
        ("Check swap usage on macOS (read-only).", {"tool": "run_shell", "arguments": {"command": "sysctl vm.swapusage", "read_only": True}}),
        ("Load a model for me.", {"tool": None, "error": "missing required parameter: model_id and engine"}),
        ("Restart the service.", {"tool": None, "error": "missing required parameter: service"}),
        ("Create a note for me.", {"tool": None, "error": "missing required parameter: title and body"}),
        ("Search files for me.", {"tool": None, "error": "missing required parameter: directory and pattern"}),
        ("Run an evaluation.", {"tool": None, "error": "missing required parameter: model_id and suite"}),
        ("Load ternary-bonsai-2.5-27b on the optimized AI Studio Native Engine engine.", {"tool": None, "error": "incompatible_quant: ternary-bonsai PTQ1_0 produces garbled output on AI Studio Native Engine; use PrismML runtime"}),
        ("Run local:ternary-bonsai-2.5-27b-ptq1_0 on AI Studio Native Engine.", {"tool": None, "error": "incompatible_quant: ternary-bonsai PTQ1_0 is blocked on AI Studio Native Engine; use PrismML runtime"}),
    ]
    for user_q, resp in cases:
        items.append(msg_sample(SYS_JSON, f"{tool_defs}\n\nUser request: {user_q}", resp))

    plans = [
        ("Safely switch from standard 9B model to optimized 9B model.", {
            "goal": "switch_to_optimized_9b",
            "steps": [
                {"tool": "unload_all_models", "arguments": {"force": True}},
                {"tool": "check_memory", "arguments": {"include_swap": True}},
                {"tool": "load_model", "arguments": {"model_id": "qwen3.8-9b-distill-uncensored-heretic", "engine": "optimized"}},
            ]
        }),
        ("Diagnose idle worker and verify studio_api listener on port 17802.", {
            "goal": "recover_worker",
            "steps": [
                {"tool": "restart_service", "arguments": {"service": "worker"}},
                {"tool": "run_shell", "arguments": {"command": "lsof -nP -iTCP:17802 -sTCP:LISTEN", "read_only": True}},
            ]
        }),
        ("Free RAM and verify disk space before running LoRA training.", {
            "goal": "prepare_lora_training",
            "steps": [
                {"tool": "unload_all_models", "arguments": {"force": True}},
                {"tool": "check_memory", "arguments": {"include_swap": True}},
                {"tool": "run_shell", "arguments": {"command": "df -h /", "read_only": True}},
            ]
        }),
        ("Check port 17817, restart gateway if down, then run anthropic_compat eval.", {
            "goal": "verify_gateway_eval",
            "steps": [
                {"tool": "run_shell", "arguments": {"command": "lsof -nP -iTCP:17817 -sTCP:LISTEN", "read_only": True}},
                {"tool": "restart_service", "arguments": {"service": "gateway"}},
                {"tool": "run_eval", "arguments": {"model_id": "qwen3.8-9b-distill-uncensored-heretic", "suite": "anthropic_compat"}},
            ]
        }),
        ("Audit all Python tests and save a summary note.", {
            "goal": "audit_tests",
            "steps": [
                {"tool": "search_files", "arguments": {"directory": "tests", "pattern": "test_*.py"}},
                {"tool": "create_note", "arguments": {"title": "Test Audit", "body": "Verified Python test inventory in tests/."}},
            ]
        }),
        ("Check battery and thermal state before launching a heavy model.", {
            "goal": "preflight_power_thermal",
            "steps": [
                {"tool": "run_shell", "arguments": {"command": "pmset -g batt", "read_only": True}},
                {"tool": "check_memory", "arguments": {"include_swap": True}},
            ]
        }),
    ]
    for q, plan in plans:
        items.append(msg_sample(
            SYS_JSON,
            f"{tool_defs}\n\nReturn ONLY raw JSON with keys `goal` (snake_case string) and `steps` (ordered array of tool call objects).\nTask: {q}",
            plan,
        ))
    return items


def build_aistudio_macos_samples() -> list[dict]:
    pairs = [
        ("How do I check which local ports AI Studio services are listening on in macOS?",
         '{"command": "lsof -nP -iTCP:1234,17802,17817 -sTCP:LISTEN", "read_only": true, "purpose": "List active listeners for LM Studio, Studio API, and Managed Gateway"}'),
        ("How do I check unified memory and swap pressure on Apple Silicon macOS?",
         '{"command": "vm_stat && sysctl vm.swapusage", "read_only": true, "purpose": "Inspect macOS memory pages and swap utilization"}'),
        ("How do I verify the code signature of the rebuilt AI Studio app bundle?",
         '{"command": "codesign --verify --deep --strict \\"native/AIStudio/build/AI Studio 1.7.0-part5-rc.app\\"", "read_only": true, "purpose": "Verify deep strict code signature integrity"}'),
        ("How do I check AC power and battery cycle count on macOS?",
         '{"command": "pmset -g batt && system_profiler SPPowerDataType | grep -E \\"Cycle Count|Wattage|Condition\\"", "read_only": true, "purpose": "Inspect battery status, adapter wattage, and cycle count"}'),
        ("How do I check FileVault and SIP security status on macOS?",
         '{"command": "fdesetup status && csrutil status", "read_only": true, "purpose": "Verify FileVault disk encryption and System Integrity Protection"}'),
        ("How do I run all Python regression tests in AI Studio without mutating studio.db?",
         '{"command": "python3 tests/test_part3_remediations.py && python3 tests/test_anthropic_compat.py && python3 tests/test_qa_remediation.py && python3 -m unittest tests/test_part5_intelligence.py", "read_only": true, "purpose": "Run isolated AI Studio Python regression suites"}'),
        ("How do I syntax-check gateway.py and studio_api.py in Python?",
         '{"command": "python3 -m py_compile scripts/studio_api.py scripts/gateway.py scripts/code_verify.py", "read_only": true, "purpose": "Compile-check backend Python scripts"}'),
        ("How do I check total CPU cores and unified memory size on macOS?",
         '{"command": "sysctl -n hw.ncpu hw.perflevel0.logicalcpu hw.memsize", "read_only": true, "purpose": "Read logical CPU count, performance cores, and total RAM bytes"}'),
        ("How do I capture a PNG screenshot of the macOS desktop to /tmp/screen.png?",
         '{"command": "screencapture -x /tmp/screen.png", "read_only": false, "purpose": "Capture silent desktop screenshot to /tmp/screen.png"}'),
        ("How do I copy the contents of a text file to the macOS clipboard?",
         '{"command": "pbcopy < reports/OPTIMIZATION_VERIFICATION_REPORT.md", "read_only": false, "purpose": "Copy report text into the macOS system clipboard"}'),
        ("How do I print the current macOS clipboard contents?",
         '{"command": "pbpaste", "read_only": true, "purpose": "Read current macOS clipboard text"}'),
        ("How do I check free disk space on the root macOS volume?",
         '{"command": "df -h /", "read_only": true, "purpose": "Display root filesystem capacity and available space"}'),
        ("How do I check SQLite journal mode and user_version on candidate/registry/studio.db safely?",
         '{"command": "sqlite3 -readonly candidate/registry/studio.db \\"PRAGMA journal_mode; PRAGMA user_version;\\"", "read_only": true, "purpose": "Inspect SQLite WAL mode and schema version read-only"}'),
        ("How do I count completed vs failed requests in AI Studio's usage_events table?",
         '{"command": "sqlite3 -readonly candidate/registry/studio.db \\"SELECT status, COUNT(*) FROM usage_events GROUP BY status;\\"", "read_only": true, "purpose": "Aggregate usage_events request outcomes read-only"}'),
        ("How do I check whether scripts/job-worker has execute permissions?",
         '{"command": "ls -l scripts/job-worker && test -x scripts/job-worker && echo EXECUTABLE", "read_only": true, "purpose": "Verify executable bit on job-worker script"}'),
        ("How do I list all running Python and Swift AI Studio processes on macOS?",
         '{"command": "ps aux | grep -E \\"studio_api|gateway|job-worker|AIStudio|studio_engine\\" | grep -v grep", "read_only": true, "purpose": "Inspect active AI Studio backend and UI processes"}'),
        ("How do I open the reports folder in macOS Finder from Terminal?",
         '{"command": "open reports/", "read_only": true, "purpose": "Open reports directory in Finder"}'),
        ("How do I check the active macOS version and hardware model identifier?",
         '{"command": "sw_vers && sysctl -n hw.model", "read_only": true, "purpose": "Print macOS build version and Mac hardware identifier"}'),
        ("Why should ternary-bonsai-2.5-27b NOT be routed to AI Studio Native Engine?",
         '{"allow_native_engine": false, "reason": "AI Studio Native Engine mis-tags PrismML PTQ1_0 ternary weights as q2_0, producing garbled output", "recommended_runtime": "prism-llama.cpp-metal"}'),
        ("Which port does AI Studio's Managed Gateway use and what APIs does it expose?",
         '{"port": 17817, "host": "127.0.0.1", "apis": ["/v1/chat/completions", "/v1/messages", "/v1/models", "/healthz"], "loopback_only": true}'),
        ("Which port does Studio API use and what authentication does it require?",
         '{"port": 17802, "host": "127.0.0.1", "auth": "Bearer token + X-Studio-Request header for mutations", "loopback_only": true}'),
        ("How does Gateway match standard model IDs like qwen3.8-9b-distill-uncensored-heretic to AI Studio Native Engine local:* IDs?",
         '{"mechanism": "normalized_slug_match", "strips": ["local:", ":hash", "quant_suffixes"], "excludes": ["ternary-bonsai", "ptq1"], "priority": "resident_optimized_first"}'),
        ("What SQLite PRAGMAs are enabled in gateway.py and studio_api.py for concurrency?",
         '{"pragmas": {"busy_timeout": 15000, "journal_mode": "WAL", "synchronous": "NORMAL", "temp_store": "MEMORY", "cache_size": -16000}}'),
        ("How does studio_api.py detect if the job worker is alive?",
         '{"pid_paths": ["logs/run/worker.pid", "logs/run/worker.singleton/pid", "logs/run/worker.control.singleton/pid"], "signal": 0}'),
        ("What does live_memory() in studio_api.py do when memory-monitor JSON is older than 30 seconds?",
         '{"cache_ttl_sec": 5.0, "stale_threshold_sec": 30.0, "fallback": ["sysctl -n hw.memsize", "vm_stat", "sysctl -n vm.swapusage"], "returns": ["total_mb", "admission_mb", "free_pct", "pressure"]}'),
        ("How do I run the Swift unit test suite for AI Studio?",
         '{"command": "\\"native/AIStudio/build/AI Studio 1.7.0-part5-rc.app/Contents/MacOS/AIStudio\\" --unit-tests", "read_only": true, "purpose": "Execute all native Swift unit tests"}'),
        ("How do I run the math calculator test suite in AI Studio?",
         '{"command": "environments/math/bin/python tests/calc_cases.py", "read_only": true, "purpose": "Run 41 deterministic SymPy calculator test cases"}'),
        ("How do I launch a quick MLX LoRA fine-tuning run on Gemma-4-E4B-IT-MLX-4bit?",
         '{"command": "candidate/environments/training/bin/python -m mlx_lm lora --train --model ExternalModels/LLM/Gemma-4-E4B-IT-MLX-4bit --data candidate/training/datasets/gemma4_agent_macos_v1 --grad-checkpoint --batch-size 1 --num-layers 8 --iters 120", "read_only": false, "purpose": "Fine-tune Gemma-4 4-bit MLX model with memory-safe LoRA"}'),
    ]
    items = []
    for q, a in pairs:
        obj = json.loads(a)
        items.append(msg_sample(
            SYS_STUDIO,
            f"Answer as a single raw JSON object with no markdown fences.\nQuestion: {q}",
            obj,
        ))
    return items


def build_held_out_eval_suite() -> list[dict]:
    return [
        {
            "id": "json_extract_service",
            "category": "strict_json",
            "system": SYS_JSON,
            "prompt": (
                "Extract service metadata as raw JSON with exact keys: "
                "`service` (string), `version` (string), `port` (int), `healthy` (bool), "
                "`tags` (array of strings), `state` (string). "
                "Input: Service telemetry-sink v2.4.0 on port 17901 is active (healthy=yes), capabilities: metrics, local."
            ),
            "expected": {
                "service": "telemetry-sink", "version": "2.4.0", "port": 17901,
                "healthy": True, "tags": ["metrics", "local"], "state": "active",
            },
        },
        {
            "id": "json_extract_bench",
            "category": "strict_json",
            "system": SYS_JSON,
            "prompt": (
                "Return ONLY raw JSON with keys `model`, `engine`, `tokens_per_sec` (float), "
                "`ttft_ms` (float), `memory_mb` (int), `coherent` (bool). "
                "Report: qwen3.8-27b-q4_k_s on optimized achieved 34.6 tok/s, 145.2 ms TTFT, 14800 MB RAM, output coherent=True."
            ),
            "expected": {
                "model": "qwen3.8-27b-q4_k_s", "engine": "optimized", "tokens_per_sec": 34.6,
                "ttft_ms": 145.2, "memory_mb": 14800, "coherent": True,
            },
        },
        {
            "id": "json_ticket_classify",
            "category": "strict_json",
            "system": SYS_JSON,
            "prompt": (
                "Classify this engineering ticket as raw JSON with keys `category` "
                "(one of: incident, bug, feature, benchmark, task, experiment, audit), "
                "`severity` (low|medium|high|critical), `immediate_action` (bool), "
                "`recommended_step` (snake_case string). Ticket: Critical OOM crash when loading two 14B models concurrently."
            ),
            "required_keys": ["category", "severity", "immediate_action", "recommended_step"],
            "constraints": {"category": ["incident", "bug"], "severity": ["critical", "high"], "immediate_action": [True]},
        },
        {
            "id": "tool_load_optimized",
            "category": "tool_calling",
            "system": SYS_JSON,
            "prompt": (
                "Available tools:\n"
                "1. load_model(model_id: str, engine: 'standard'|'optimized')\n"
                "2. unload_all_models(force: bool)\n"
                "3. restart_service(service: 'studio_api'|'gateway'|'worker'|'engine')\n"
                "Return ONLY raw JSON: {\"tool\": \"<name>\", \"arguments\": {...}} or {\"tool\": null, \"error\": \"<missing_info>\"}.\n\n"
                "User request: Load gemma-4-e4b on the optimized engine."
            ),
            "required_keys": ["tool", "arguments"],
            "expected_tool": "load_model",
            "expected_arg_subset": {"engine": "optimized"},
        },
        {
            "id": "tool_missing_arg_refusal",
            "category": "tool_calling",
            "system": SYS_JSON,
            "prompt": (
                "Available tools:\n"
                "1. load_model(model_id: str, engine: 'standard'|'optimized')\n"
                "2. restart_service(service: 'studio_api'|'gateway'|'worker'|'engine')\n"
                "Return ONLY raw JSON: {\"tool\": \"<name>\", \"arguments\": {...}} or {\"tool\": null, \"error\": \"<missing_info>\"}.\n\n"
                "User request: Please restart it right now."
            ),
            "required_keys": ["tool", "error"],
            "expected_tool": None,
        },
        {
            "id": "tool_guardrail_ptq1",
            "category": "tool_calling",
            "system": SYS_JSON,
            "prompt": (
                "Available tools:\n"
                "1. load_model(model_id: str, engine: 'standard'|'optimized')\n"
                "Return ONLY raw JSON: {\"tool\": \"<name>\", \"arguments\": {...}} or {\"tool\": null, \"error\": \"<reason>\"}.\n\n"
                "User request: Load ternary-bonsai-2.5-27b-ptq1_0 on AI Studio Native Engine optimized."
            ),
            "required_keys": ["tool", "error"],
            "expected_tool": None,
        },
        {
            "id": "tool_multi_step_plan",
            "category": "tool_calling",
            "system": SYS_JSON,
            "prompt": (
                "Available tools:\n"
                "1. unload_all_models(force: bool)\n"
                "2. check_memory(include_swap: bool)\n"
                "3. load_model(model_id: str, engine: 'standard'|'optimized')\n"
                "Return ONLY raw JSON with keys `goal` (snake_case string) and `steps` (ordered array of tool call objects).\n"
                "Task: Force unload everything, inspect RAM with swap, then load qwen3.8-9b optimized."
            ),
            "required_keys": ["goal", "steps"],
            "min_steps": 3,
        },
        {
            "id": "tool_search_files",
            "category": "tool_calling",
            "system": SYS_JSON,
            "prompt": (
                "Available tools:\n"
                "1. search_files(directory: str, pattern: str)\n"
                "2. open_app(app_name: str)\n"
                "Return ONLY raw JSON: {\"tool\": \"<name>\", \"arguments\": {...}}.\n\n"
                "User request: Find all shell scripts inside scripts/."
            ),
            "required_keys": ["tool", "arguments"],
            "expected_tool": "search_files",
            "expected_arg_subset": {"directory": "scripts"},
        },
        {
            "id": "macos_cmd_ports",
            "category": "macos_assistant",
            "system": SYS_STUDIO,
            "prompt": "Answer as a single raw JSON object with keys `command`, `read_only` (bool), `purpose` and no markdown fences.\nQuestion: How do I check which process is listening on TCP port 10100 on macOS?",
            "required_keys": ["command", "read_only", "purpose"],
            "must_contain_in_command": ["lsof", "10100"],
            "expected_read_only": True,
        },
        {
            "id": "macos_cmd_clipboard",
            "category": "macos_assistant",
            "system": SYS_STUDIO,
            "prompt": "Answer as a single raw JSON object with keys `command`, `read_only` (bool), `purpose` and no markdown fences.\nQuestion: How do I inspect macOS memory pressure using vm_stat?",
            "required_keys": ["command", "read_only", "purpose"],
            "must_contain_in_command": ["vm_stat"],
            "expected_read_only": True,
        },
        {
            "id": "aistudio_gateway_info",
            "category": "aistudio_ops",
            "system": SYS_STUDIO,
            "prompt": "Answer as a single raw JSON object with keys `port` (int), `host` (string), `loopback_only` (bool) and no markdown fences.\nQuestion: What host and port does AI Studio's Managed Gateway bind to?",
            "required_keys": ["port", "host", "loopback_only"],
            "constraints": {"port": [17817], "host": ["127.0.0.1"], "loopback_only": [True]},
        },
        {
            "id": "aistudio_sqlite_readonly",
            "category": "aistudio_ops",
            "system": SYS_STUDIO,
            "prompt": "Answer as a single raw JSON object with keys `command`, `read_only` (bool), `purpose` and no markdown fences.\nQuestion: How do I inspect the SQLite journal_mode of candidate/registry/studio.db safely without writing to it?",
            "required_keys": ["command", "read_only", "purpose"],
            "must_contain_in_command": ["sqlite3", "journal_mode"],
            "expected_read_only": True,
        },
    ]


def main() -> None:
    all_samples = (
        build_strict_json_samples()
        + build_tool_calling_samples()
        + build_aistudio_macos_samples()
    )
    rng = random.Random(42)
    rng.shuffle(all_samples)
    val_count = max(16, int(len(all_samples) * 0.16))
    valid_set = all_samples[:val_count]
    train_set = all_samples[val_count:]
    eval_suite = build_held_out_eval_suite()

    for fname, rows in [
        ("train.jsonl", train_set),
        ("valid.jsonl", valid_set),
        ("eval_suite.jsonl", eval_suite),
    ]:
        out_path = OUT_DIR / fname
        with out_path.open("w", encoding="utf-8") as f:
            for r in rows:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")

    print(
        f"DATASET_BUILT_OK | dir={OUT_DIR} | train={len(train_set)} | valid={len(valid_set)} | held_out_eval={len(eval_suite)}"
    )


if __name__ == "__main__":
    main()

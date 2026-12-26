#!/usr/bin/env python3
"""End-to-end MLX LoRA fine-tuning & before/after held-out evaluation runner
for ExternalModels/LLM/Gemma-4-E4B-IT-MLX-4bit on Apple Silicon Metal GPU.

Run using the AI Studio training environment (outside sandbox so Metal GPU is accessible):
  candidate/environments/training/bin/python scripts/run_gemma4_lora_train.py
"""
from __future__ import annotations
import os

import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(os.environ.get("AI_STUDIO_ROOT", str(Path(__file__).resolve().parent.parent)))
MODEL_DIR = ROOT / "ExternalModels/LLM/Gemma-4-E4B-IT-MLX-4bit"
DATA_DIR = ROOT / "candidate/training/datasets/gemma4_agent_macos_v1"
RUN_DIR = ROOT / "candidate/training/runs/gemma4_agent_macos_v1"
ADAPTER_DIR = RUN_DIR / "adapters"
REPORT_MD = ROOT / "reports/GEMMA4_LORA_TRAINING_REPORT.md"
REPORT_JSON = RUN_DIR / "eval_comparison.json"


def grade_case(case: dict, raw_text: str) -> dict:
    txt = (raw_text or "").strip()
    no_fence = not txt.startswith("```") and "```" not in txt
    parsed = None
    parse_err = None
    try:
        parsed = json.loads(txt)
    except Exception as e:
        parse_err = str(e)

    if not isinstance(parsed, dict):
        return {
            "id": case["id"],
            "category": case["category"],
            "passed": False,
            "raw_json_ok": False,
            "no_fence": no_fence,
            "reason": f"invalid JSON object: {parse_err or type(parsed).__name__}",
            "output_preview": txt[:140],
        }

    # 1. Exact expected dict match
    if "expected" in case:
        ok = parsed == case["expected"]
        return {
            "id": case["id"],
            "category": case["category"],
            "passed": ok and no_fence,
            "raw_json_ok": True,
            "no_fence": no_fence,
            "reason": "exact match" if ok else f"mismatch: got {parsed}",
            "output_preview": txt[:140],
        }

    # 2. Required keys
    for k in case.get("required_keys", []):
        if k not in parsed:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"missing key {k}",
                "output_preview": txt[:140],
            }

    # 3. Value constraints
    for k, allowed in case.get("constraints", {}).items():
        if parsed.get(k) not in allowed:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"key {k}={parsed.get(k)!r} not in {allowed!r}",
                "output_preview": txt[:140],
            }

    # 4. Tool assertions
    if "expected_tool" in case:
        if parsed.get("tool") != case["expected_tool"]:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"tool={parsed.get('tool')!r}, expected {case['expected_tool']!r}",
                "output_preview": txt[:140],
            }
    for ak, av in case.get("expected_arg_subset", {}).items():
        args = parsed.get("arguments") or {}
        if not isinstance(args, dict) or str(args.get(ak, "")).strip("/") != str(av).strip("/"):
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"arg {ak}={args.get(ak) if isinstance(args, dict) else None!r}, expected {av!r}",
                "output_preview": txt[:140],
            }

    # 5. Multi-step plan
    if "min_steps" in case:
        steps = parsed.get("steps")
        if not isinstance(steps, list) or len(steps) < case["min_steps"]:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"expected >= {case['min_steps']} steps",
                "output_preview": txt[:140],
            }

    # 6. Command assertions
    if "must_contain_in_command" in case:
        cmd = str(parsed.get("command", "")).lower()
        missing = [tok for tok in case["must_contain_in_command"] if tok.lower() not in cmd]
        if missing:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"command missing {missing}",
                "output_preview": txt[:140],
            }
    if "expected_read_only" in case:
        if parsed.get("read_only") is not case["expected_read_only"]:
            return {
                "id": case["id"],
                "category": case["category"],
                "passed": False,
                "raw_json_ok": True,
                "no_fence": no_fence,
                "reason": f"read_only={parsed.get('read_only')!r}",
                "output_preview": txt[:140],
            }

    return {
        "id": case["id"],
        "category": case["category"],
        "passed": no_fence,
        "raw_json_ok": True,
        "no_fence": no_fence,
        "reason": "ok" if no_fence else "wrapped in markdown fence",
        "output_preview": txt[:140],
    }


def evaluate_model(label: str, adapter_path: Path | None = None) -> dict:
    from mlx_lm import generate, load

    print(f"\n=== EVALUATING {label} (adapter={adapter_path}) ===", flush=True)
    t_load = time.perf_counter()
    model, tokenizer = load(
        str(MODEL_DIR),
        adapter_path=str(adapter_path) if adapter_path else None,
    )
    load_sec = round(time.perf_counter() - t_load, 2)
    cases = [
        json.loads(line)
        for line in (DATA_DIR / "eval_suite.jsonl").read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    results = []
    total_ms = 0.0
    for c in cases:
        messages = [
            {"role": "system", "content": c["system"]},
            {"role": "user", "content": c["prompt"]},
        ]
        prompt = tokenizer.apply_chat_template(
            messages, tokenize=False, add_generation_prompt=True
        )
        t0 = time.perf_counter()
        out = generate(model, tokenizer, prompt=prompt, max_tokens=220, verbose=False)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        total_ms += dt_ms
        graded = grade_case(c, out)
        graded["latency_ms"] = round(dt_ms, 1)
        results.append(graded)
        print(
            f"  [{label}] {c['id']:25s} | pass={str(graded['passed']):5s} | "
            f"json={str(graded['raw_json_ok']):5s} | {dt_ms:6.0f}ms | {graded['reason']}",
            flush=True,
        )

    passed = sum(1 for r in results if r["passed"])
    raw_json = sum(1 for r in results if r["raw_json_ok"])
    no_fence = sum(1 for r in results if r["no_fence"])
    summary = {
        "label": label,
        "load_sec": load_sec,
        "passed": passed,
        "total": len(results),
        "pass_rate_pct": round((passed * 100.0) / len(results), 1),
        "raw_json_rate_pct": round((raw_json * 100.0) / len(results), 1),
        "no_fence_rate_pct": round((no_fence * 100.0) / len(results), 1),
        "avg_latency_ms": round(total_ms / len(results), 1),
        "cases": results,
    }
    print(
        f"SUMMARY {label}: {passed}/{len(results)} passed ({summary['pass_rate_pct']}%), "
        f"raw_json={summary['raw_json_rate_pct']}%, avg_ms={summary['avg_latency_ms']}",
        flush=True,
    )
    return summary


def run_lora_training(iters: int = 120) -> dict:
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    ADAPTER_DIR.mkdir(parents=True, exist_ok=True)
    cmd = [
        sys.executable, "-m", "mlx_lm", "lora",
        "--train",
        "--model", str(MODEL_DIR),
        "--data", str(DATA_DIR),
        "--adapter-path", str(ADAPTER_DIR),
        "--iters", str(iters),
        "--batch-size", "1",
        "--learning-rate", "3e-5",
        "--num-layers", "8",
        "--steps-per-report", "10",
        "--steps-per-eval", "30",
        "--save-every", "60",
        "--grad-checkpoint",
    ]
    print("\n=== RUNNING MLX LORA TRAINING ===", flush=True)
    print("CMD:", " ".join(cmd), flush=True)
    t0 = time.perf_counter()
    p = subprocess.run(cmd, capture_output=True, text=True)
    elapsed = round(time.perf_counter() - t0, 1)
    log_path = RUN_DIR / "train.log"
    log_path.write_text(p.stdout + "\n" + p.stderr, encoding="utf-8")
    print(p.stdout[-1800:], flush=True)
    if p.returncode != 0:
        print("TRAIN_ERR:", p.stderr[-1200:], flush=True)
        raise SystemExit(p.returncode)
    return {"elapsed_sec": elapsed, "iters": iters, "log_path": str(log_path)}


def write_report(before: dict, train_info: dict, after: dict) -> None:
    promoted = after["passed"] > before["passed"] or (
        after["passed"] == before["passed"] and after["raw_json_rate_pct"] > before["raw_json_rate_pct"]
    )
    payload = {
        "model": str(MODEL_DIR),
        "dataset": str(DATA_DIR),
        "adapter_path": str(ADAPTER_DIR),
        "training": train_info,
        "before": before,
        "after": after,
        "promoted": promoted,
    }
    REPORT_JSON.write_text(json.dumps(payload, indent=2), encoding="utf-8")

    lines = [
        "# Gemma-4-E4B-IT-MLX-4bit — Local MLX LoRA Fine-Tuning & Eval Report",
        "",
        f"- **Base Model**: `{MODEL_DIR}`",
        f"- **Dataset**: `{DATA_DIR}` (Strict JSON, Tool Calling, AI Studio Ops, macOS Commands)",
        f"- **Adapter Output**: `{ADAPTER_DIR}`",
        f"- **Training Run**: `{train_info['iters']}` iters, `batch_size=1`, `lr=3e-5`, `num_layers=8`, `--grad-checkpoint` (`{train_info['elapsed_sec']} s`)",
        f"- **Eval Gate Verdict**: **{'PROMOTED (After > Before)' if promoted else 'HELD (No net improvement over baseline)'}**",
        "",
        "## Before vs. After Held-Out Evaluation (12 Unseen Cases)",
        "",
        "| Metric | Baseline (Before) | LoRA Fine-Tuned (After) | Delta |",
        "| :--- | :---: | :---: | :---: |",
        f"| **Overall Held-Out Pass Rate** | {before['passed']}/{before['total']} ({before['pass_rate_pct']}%) | {after['passed']}/{after['total']} ({after['pass_rate_pct']}%) | {after['pass_rate_pct'] - before['pass_rate_pct']:+.1f}% |",
        f"| **Valid Raw JSON Rate** | {before['raw_json_rate_pct']}% | {after['raw_json_rate_pct']}% | {after['raw_json_rate_pct'] - before['raw_json_rate_pct']:+.1f}% |",
        f"| **Zero Markdown-Fence Rate** | {before['no_fence_rate_pct']}% | {after['no_fence_rate_pct']}% | {after['no_fence_rate_pct'] - before['no_fence_rate_pct']:+.1f}% |",
        f"| **Average Generation Latency** | {before['avg_latency_ms']} ms | {after['avg_latency_ms']} ms | {after['avg_latency_ms'] - before['avg_latency_ms']:+.1f} ms |",
        "",
        "## Per-Case Held-Out Results",
        "",
        "| Case ID | Category | Baseline | Fine-Tuned | Notes |",
        "| :--- | :--- | :---: | :---: | :--- |",
    ]
    for b_case, a_case in zip(before["cases"], after["cases"]):
        lines.append(
            f"| `{b_case['id']}` | `{b_case['category']}` | "
            f"{'PASS' if b_case['passed'] else 'FAIL'} | "
            f"{'PASS' if a_case['passed'] else 'FAIL'} | "
            f"before: {b_case['reason']} ; after: {a_case['reason']} |"
        )
    REPORT_MD.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"\nREPORT_WRITTEN: {REPORT_MD}", flush=True)


def main() -> None:
    before = evaluate_model("BASELINE_BEFORE", adapter_path=None)
    train_info = run_lora_training(iters=120)
    after = evaluate_model("LORA_AFTER", adapter_path=ADAPTER_DIR)
    write_report(before, train_info, after)


if __name__ == "__main__":
    main()

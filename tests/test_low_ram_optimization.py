import json
import os
import sys
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
if SCRIPTS not in sys.path:
    sys.path.insert(0, SCRIPTS)

import advanced_inference
import lms_load_optimized
import model_estimation


class LowRamOptimizationTests(unittest.TestCase):
    def test_recommended_context_adapts_by_size_and_profile_2x(self):
        # Small <= 4B (2x context lengths)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="eco"), 16384)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=True, power_profile="balanced"), 24576)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="balanced"), 32768)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="performance"), 65536)

        # Medium 5B-12B (2x context lengths)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="eco"), 8192)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=True, power_profile="balanced"), 16384)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="balanced"), 32768)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="performance"), 49152)

        # Large > 12B (2x context lengths)
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=False, power_profile="eco"), 8192)
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=True, power_profile="balanced"), 16384)
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=False, power_profile="balanced"), 32768)

    def test_estimate_model_2x_context_with_kv_quant_uses_less_ram(self):
        base_fp16 = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=32768, flash_attention=False, low_ram=False, power_profile="performance", kv_quant="fp16"
        )
        low_2x = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=16384, flash_attention=True, low_ram=True, power_profile="balanced", kv_quant="q8_0"
        )
        eco_2x = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=8192, flash_attention=True, low_ram=True, power_profile="eco", kv_quant="q8_0"
        )
        q4_2x = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=16384, flash_attention=True, low_ram=True, power_profile="balanced", kv_quant="q4_0"
        )
        self.assertLess(low_2x["estimate_mb"], base_fp16["estimate_mb"])
        self.assertLess(eco_2x["estimate_mb"], low_2x["estimate_mb"])
        self.assertLess(q4_2x["estimate_mb"], low_2x["estimate_mb"])
        self.assertGreater(low_2x["estimated_savings_mb"], 2000)
        self.assertGreater(eco_2x["estimated_savings_mb"], low_2x["estimated_savings_mb"])
        self.assertEqual(low_2x["baseline_32k_mb"], base_fp16["estimate_mb"])

    def test_lab_candidates_include_2x_context_low_ram_and_eco(self):
        hw = {"ram_total_gb": 24.0, "tier_label": "Apple Silicon 24 GB"}
        res = advanced_inference.build_lab_candidates("gemma-4-12b-q4", hw)
        cands = res["candidates"]
        self.assertGreaterEqual(len(cands), 5)
        self.assertEqual(cands[0]["id"], "lm_studio_low_ram")
        self.assertEqual(cands[0]["context_length"], 16384)
        self.assertTrue(cands[0]["low_ram"])
        self.assertTrue(cands[0]["flash_attention"])
        self.assertEqual(cands[0]["eval_batch_size"], 256)
        self.assertGreater(cands[0]["estimated_savings_mb"], 2000)
        self.assertEqual(cands[1]["id"], "lm_studio_eco_power")
        self.assertEqual(cands[1]["context_length"], 8192)
        self.assertEqual(cands[1]["power_profile"], "eco")
        self.assertEqual(cands[1]["eval_batch_size"], 128)
        self.assertLess(cands[1]["estimated_ram_mb"], cands[0]["estimated_ram_mb"])
        self.assertEqual(cands[2]["context_length"], 49152)

    def test_lms_load_optimized_payload_uses_only_documented_rest_keys(self):
        captured = {}

        class FakeResp:
            status = 200

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps({"status": "loaded", "load_config": {"flash_attention": True}}).encode("utf-8")

        def fake_urlopen(req, timeout=180):
            captured["url"] = req.full_url
            captured["body"] = json.loads(req.data.decode("utf-8"))
            return FakeResp()

        with mock.patch("urllib.request.urlopen", side_effect=fake_urlopen):
            ok, detail = lms_load_optimized._try_rest_load(
                host="127.0.0.1",
                port=1234,
                model="qwen/qwen3-4b",
                context=16384,
                eval_batch_size=256,
                flash_attention=True,
                offload_kv_cache_to_gpu=True,
            )
        self.assertTrue(ok)
        self.assertIn("flash_attention", detail)
        allowed_keys = {
            "model",
            "context_length",
            "eval_batch_size",
            "flash_attention",
            "offload_kv_cache_to_gpu",
            "echo_load_config",
            "ttl",
            "kv_cache_quantization",
        }
        self.assertEqual(set(captured["body"].keys()), allowed_keys)
        self.assertEqual(captured["body"]["context_length"], 16384)
        self.assertEqual(captured["body"]["eval_batch_size"], 256)
        self.assertTrue(captured["body"]["flash_attention"])
        self.assertTrue(captured["body"]["offload_kv_cache_to_gpu"])

    def test_gateway_api_optimization_profile_and_cold_preload(self):
        import gateway

        with mock.patch("builtins.open", mock.mock_open(read_data=json.dumps({"mode": "eco"}))):
            self.assertEqual(gateway._active_api_optimization_profile(), ("eco", True))
        with mock.patch("builtins.open", mock.mock_open(read_data=json.dumps({"mode": "balanced"}))):
            self.assertEqual(gateway._active_api_optimization_profile(), ("balanced", True))
        with mock.patch("builtins.open", mock.mock_open(read_data=json.dumps({"mode": "power"}))):
            self.assertEqual(gateway._active_api_optimization_profile(), ("performance", False))

        # Already loaded model skips cold preload
        with mock.patch.object(gateway, "load_model_optimized") as mock_load:
            with mock.patch.object(gateway, "_active_api_optimization_profile", return_value=("balanced", True)):
                did_load, ctx, label = gateway._ensure_api_model_optimized_loaded(
                    "gemma-4-12b-q4", {"gemma-4-12b-q4": "loaded"}, use_optimized=False
                )
        self.assertFalse(did_load)
        self.assertEqual(ctx, 16384)
        self.assertEqual(label, "balanced-low-ram")
        mock_load.assert_not_called()

        # Cold unloaded model triggers load_model_optimized with 2x context & flash_attention
        with mock.patch.object(gateway, "load_model_optimized", return_value=(True, "ok")) as mock_load:
            with mock.patch.object(gateway, "_active_api_optimization_profile", return_value=("balanced", True)):
                did_load, ctx, label = gateway._ensure_api_model_optimized_loaded(
                    "gemma-4-12b-q4", {}, use_optimized=False
                )
        self.assertTrue(did_load)
        self.assertEqual(ctx, 16384)
        self.assertEqual(label, "balanced-low-ram")
        mock_load.assert_called_once()
        kwargs = mock_load.call_args.kwargs
        self.assertEqual(kwargs["context"], 16384)
        self.assertEqual(kwargs["eval_batch_size"], 256)
        self.assertTrue(kwargs["flash_attention"])
        self.assertTrue(kwargs["offload_kv_cache_to_gpu"])


if __name__ == "__main__":
    unittest.main()


class TestStudioNativeEngine(unittest.TestCase):
    def test_studio_engine_status_and_hardware(self):
        import studio_engine
        st = studio_engine.engine_status()
        self.assertTrue(st["installed"])
        self.assertTrue(st["running"])
        res = studio_engine.engine_action("hardware")
        self.assertTrue(isinstance(res, tuple) and len(res) >= 2)
        self.assertTrue(res[0])

    def test_studio_engine_recommend(self):
        import studio_engine
        res = studio_engine.engine_action("recommend")
        self.assertTrue(isinstance(res, tuple) and len(res) >= 2)
        self.assertTrue(res[0])

    def test_studio_engine_estimate_and_set_profile(self):
        import tempfile
        import studio_engine

        ok, code, out = studio_engine.engine_action("estimate", model="holo2-4b")
        self.assertTrue(ok)
        self.assertEqual(code, 0)
        parsed = json.loads(out)
        self.assertEqual(parsed["model"], "holo2-4b")
        self.assertEqual(parsed["eco"]["context"], 16384)
        self.assertEqual(parsed["balanced"]["context"], 24576)
        self.assertEqual(parsed["performance"]["context"], 65536)
        self.assertGreater(parsed["eco"]["savings_mb"], 0)

        with tempfile.TemporaryDirectory() as td:
            with mock.patch.object(studio_engine, "STUDIO", td):
                ok1, c1, _ = studio_engine.engine_action("set_profile", model="eco")
                self.assertTrue(ok1)
                self.assertEqual(c1, 0)
                self.assertEqual(studio_engine._active_mode_and_profile(), ("eco", "eco", True))

                ok2, c2, _ = studio_engine.engine_action("set_profile", model="performance")
                self.assertTrue(ok2)
                self.assertEqual(c2, 0)
                self.assertEqual(studio_engine._active_mode_and_profile(), ("power", "performance", False))

                ok3, c3, _ = studio_engine.engine_action("set_profile", model="balanced")
                self.assertTrue(ok3)
                self.assertEqual(c3, 0)
                self.assertEqual(studio_engine._active_mode_and_profile(), ("balanced", "balanced", True))

                ok4, c4, _ = studio_engine.engine_action("set_profile", model="invalid_mode")
                self.assertFalse(ok4)
                self.assertEqual(c4, 400)

    def test_studio_engine_hardware_metal_cap_and_harness_config(self):
        import studio_engine

        st = studio_engine.engine_status()
        self.assertGreater(st["hardware"]["metal_wired_limit_gb"], 0)
        ok_hw, _, out_hw = studio_engine.engine_action("hardware")
        self.assertTrue(ok_hw)
        self.assertIn("Metal GPU Cap:", out_hw)

        for harness, expected in [
            ("claude-code", "ANTHROPIC_BASE_URL"),
            ("codex", "OPENAI_BASE_URL"),
            ("opencode", "OPENAI_BASE_URL"),
            ("cline", "Base URL:"),
        ]:
            ok, code, out = studio_engine.engine_action("harness_config", model=harness)
            self.assertTrue(ok)
            self.assertEqual(code, 0)
            self.assertIn(expected, out)

    def test_lms_load_3tier_fallback_preserves_ttl(self):
        import urllib.error
        import io
        sent_payloads = []

        class FakeResp:
            status = 200
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def read(self): return json.dumps({"status": "loaded", "load_config": {"ttl": 180}}).encode("utf-8")

        def fake_urlopen(req, timeout=180):
            body = json.loads(req.data.decode("utf-8"))
            sent_payloads.append(body)
            if "kv_cache_quantization" in body:
                raise urllib.error.HTTPError(req.full_url, 400, "Bad Request", {}, io.BytesIO(b"unknown key kv_cache_quantization"))
            return FakeResp()

        with mock.patch("urllib.request.urlopen", side_effect=fake_urlopen):
            with mock.patch.object(lms_load_optimized, "_persist_load_receipt") as mock_receipt:
                ok, _ = lms_load_optimized._try_rest_load(
                    host="127.0.0.1",
                    port=1234,
                    model="gemma-4-12b-q4",
                    context=16384,
                    eval_batch_size=256,
                    flash_attention=True,
                    offload_kv_cache_to_gpu=True,
                    ttl=180,
                    kv_cache_quantization="q8_0",
                    power_profile="balanced",
                )
        self.assertTrue(ok)
        self.assertEqual(len(sent_payloads), 2)
        self.assertIn("kv_cache_quantization", sent_payloads[0])
        self.assertNotIn("kv_cache_quantization", sent_payloads[1])
        self.assertEqual(sent_payloads[1]["ttl"], 180)
        self.assertEqual(mock_receipt.call_args.args[0]["method"], "rest_ttl_fallback")

    def test_auto_tune_unified_memory_floor_and_performance_kv_quant(self):
        import studio_engine

        fake_hw = {"ram_total_gb": 24.0, "ram_available_gb": 3.5}
        with mock.patch.object(studio_engine.model_discovery, "detect_hardware_profile", return_value=fake_hw):
            with mock.patch.object(studio_engine, "_detect_metal_wired_limit_gb", return_value=(18.0, False)):
                tuned = studio_engine.auto_tune_for_model("gemma-4-12b-q4")
        self.assertTrue(tuned["fits_safely"])
        self.assertGreaterEqual(tuned["safe_budget_mb"], 11000)
        self.assertIn(tuned["recommended_profile"], ("speed", "balanced", "quality"))

        perf_est = model_estimation.estimate_model("gemma-4-12b-q4", context=49152, flash_attention=True, low_ram=False, power_profile="performance")
        qual_est = model_estimation.estimate_model("gemma-4-12b-q4", context=49152, flash_attention=True, low_ram=False, power_profile="quality")
        self.assertEqual(perf_est["kv_quant"], "q8_0")
        self.assertEqual(qual_est["kv_quant"], "fp16")
        self.assertLess(perf_est["estimate_mb"], qual_est["estimate_mb"])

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
    def test_recommended_context_adapts_by_size_and_profile(self):
        # Small <= 4B
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="eco"), 8192)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=True, power_profile="balanced"), 12288)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="balanced"), 16384)
        self.assertEqual(model_estimation.recommended_context_for_model("qwen3-4b-q4", low_ram=False, power_profile="performance"), 32768)

        # Medium 5B-12B
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="eco"), 4096)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=True, power_profile="balanced"), 8192)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="balanced"), 16384)
        self.assertEqual(model_estimation.recommended_context_for_model("gemma-4-12b-q4", low_ram=False, power_profile="performance"), 24576)

        # Large > 12B
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=False, power_profile="eco"), 4096)
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=True, power_profile="balanced"), 8192)
        self.assertEqual(model_estimation.recommended_context_for_model("deepseek-r1-14b-q4", low_ram=False, power_profile="balanced"), 16384)

    def test_estimate_model_reports_savings_vs_32k_baseline(self):
        base = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=32768, flash_attention=False, low_ram=False, power_profile="performance"
        )
        low = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=8192, flash_attention=True, low_ram=True, power_profile="balanced"
        )
        eco = model_estimation.estimate_model(
            "gemma-4-12b-q4", context=4096, flash_attention=True, low_ram=True, power_profile="eco"
        )
        self.assertLess(low["estimate_mb"], base["estimate_mb"])
        self.assertLess(eco["estimate_mb"], low["estimate_mb"])
        self.assertGreater(low["estimated_savings_mb"], 0)
        self.assertGreater(eco["estimated_savings_mb"], low["estimated_savings_mb"])
        self.assertEqual(low["baseline_32k_mb"], base["estimate_mb"])

    def test_lab_candidates_include_low_ram_and_eco_with_ram_estimates(self):
        hw = {"ram_total_gb": 24.0, "tier_label": "Apple Silicon 24 GB"}
        res = advanced_inference.build_lab_candidates("gemma-4-12b-q4", hw)
        cands = res["candidates"]
        self.assertGreaterEqual(len(cands), 5)
        self.assertEqual(cands[0]["id"], "lm_studio_low_ram")
        self.assertTrue(cands[0]["low_ram"])
        self.assertTrue(cands[0]["flash_attention"])
        self.assertEqual(cands[0]["eval_batch_size"], 256)
        self.assertGreater(cands[0]["estimated_ram_mb"], 0)
        self.assertGreater(cands[0]["estimated_savings_mb"], 0)
        self.assertEqual(cands[1]["id"], "lm_studio_eco_power")
        self.assertEqual(cands[1]["power_profile"], "eco")
        self.assertEqual(cands[1]["eval_batch_size"], 128)
        self.assertLessEqual(cands[1]["estimated_ram_mb"], cands[0]["estimated_ram_mb"])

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
                context=8192,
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
        }
        self.assertEqual(set(captured["body"].keys()), allowed_keys)
        self.assertEqual(captured["body"]["context_length"], 8192)
        self.assertEqual(captured["body"]["eval_batch_size"], 256)
        self.assertTrue(captured["body"]["flash_attention"])
        self.assertTrue(captured["body"]["offload_kv_cache_to_gpu"])


if __name__ == "__main__":
    unittest.main()

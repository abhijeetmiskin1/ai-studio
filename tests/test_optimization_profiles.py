#!/usr/bin/env python3
"""End-to-end verification tests for the 4 AI Studio optimization profiles:
ultra_low_ram (Less RAM), speed (Speed), quality (Best Results), balanced (All-Round).
"""
import json
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS_DIR = os.path.join(REPO_ROOT, "scripts")
if SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, SCRIPTS_DIR)

import gateway
import model_estimation
import studio_api
import studio_engine


class _FakeStudioHandler(studio_api.Handler):
    """Minimal Handler harness that captures insert_job payloads without a socket."""

    def __init__(self, req_body):
        self._req_body = req_body
        self.captured = None

    def body(self):
        return self._req_body

    def insert_job(self, cap, model, payload, est, idem=None):
        self.captured = {
            "cap": cap,
            "model": model,
            "payload": payload,
            "est": est,
        }
        return self.captured

    def send_json(self, code, obj, extra_headers=None):
        self.captured = {"code": code, "obj": obj}
        return self.captured


class TestOptimizationProfilesEndToEnd(unittest.TestCase):
    MODEL = "qwen3-8b-q4"

    def test_studio_api_preserves_all_four_profiles(self):
        cases = [
            ("ultra_low_ram", {"low_ram": True, "eval_batch_size": 64, "ttl": 120, "unload_others": True, "context": 4096}),
            ("speed", {"low_ram": False, "eval_batch_size": 1024, "ttl": 600, "unload_others": False, "context": 16384}),
            ("quality", {"low_ram": False, "eval_batch_size": 512, "ttl": 900, "unload_others": False, "context": 49152}),
            ("balanced", {"low_ram": True, "eval_batch_size": 256, "ttl": 300, "unload_others": True, "context": 16384}),
        ]
        for profile, expected in cases:
            with self.subTest(profile=profile):
                h = _FakeStudioHandler({"power_profile": profile, "context": 0})
                res = h.model_action(f"/api/models/{self.MODEL}/load")
                self.assertEqual(res["cap"], "model_load")
                p = res["payload"]
                self.assertEqual(p["power_profile"], profile)
                self.assertEqual(p["low_ram"], expected["low_ram"])
                self.assertEqual(p["eval_batch_size"], expected["eval_batch_size"])
                self.assertEqual(p["ttl"], expected["ttl"])
                self.assertEqual(p["unload_others"], expected["unload_others"])
                self.assertEqual(p["context"], expected["context"])
                self.assertTrue(p["flash_attention"])
                self.assertTrue(p["offload_kv_cache_to_gpu"])

    def test_studio_api_normalizes_aliases(self):
        for alias, canonical in [("less_ram", "ultra_low_ram"), ("max_speed", "speed"), ("results", "quality")]:
            h = _FakeStudioHandler({"power_profile": alias})
            res = h.model_action(f"/api/models/{self.MODEL}/load")
            self.assertEqual(res["payload"]["power_profile"], canonical)

    def test_gateway_reads_optimization_profile_and_maps_batch_and_kv(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cfg_dir = os.path.join(tmpdir, "config")
            os.makedirs(cfg_dir, exist_ok=True)
            cfg_path = os.path.join(cfg_dir, "studio.json")

            expected = [
                ("ultra_low_ram", ("ultra_low_ram", True), 64, "q4_0"),
                ("speed", ("speed", False), 1024, "q8_0"),
                ("quality", ("quality", False), 512, "fp16"),
                ("balanced", ("balanced", True), 256, "q8_0"),
            ]
            with patch.object(gateway, "STUDIO", tmpdir):
                for profile, exp_tuple, exp_batch, exp_kv in expected:
                    with self.subTest(profile=profile):
                        with open(cfg_path, "w", encoding="utf-8") as f:
                            json.dump({"mode": "balanced", "optimization_profile": profile}, f)
                        got_profile, got_low_ram = gateway._active_api_optimization_profile()
                        self.assertEqual((got_profile, got_low_ram), exp_tuple)
                        self.assertEqual(gateway._profile_eval_batch(got_profile, got_low_ram), exp_batch)
                        self.assertEqual(gateway._profile_kv_quant(got_profile), exp_kv)

                        with patch.object(gateway, "load_model_optimized", return_value=(True, "ok")) as mock_load:
                            ok, ctx, label = gateway._ensure_api_model_optimized_loaded(self.MODEL, {})
                            self.assertTrue(ok)
                            self.assertGreater(ctx, 0)
                            self.assertIn(profile, label)
                            mock_load.assert_called_once()
                            _, kwargs = mock_load.call_args
                            self.assertEqual(kwargs["eval_batch_size"], exp_batch)
                            self.assertTrue(kwargs["flash_attention"])
                            self.assertTrue(kwargs["offload_kv_cache_to_gpu"])

    def test_ram_ordering_across_profiles(self):
        ulr = model_estimation.estimate_model(self.MODEL, 4096, 1, flash_attention=True, low_ram=True, power_profile="ultra_low_ram", kv_quant="q4_0")["estimate_mb"]
        bal = model_estimation.estimate_model(self.MODEL, 16384, 1, flash_attention=True, low_ram=True, power_profile="balanced", kv_quant="q8_0")["estimate_mb"]
        spd = model_estimation.estimate_model(self.MODEL, 16384, 1, flash_attention=True, low_ram=False, power_profile="speed", kv_quant="q8_0")["estimate_mb"]
        qual = model_estimation.estimate_model(self.MODEL, 49152, 1, flash_attention=True, low_ram=False, power_profile="quality", kv_quant="fp16")["estimate_mb"]
        self.assertLess(ulr, bal)
        self.assertLessEqual(bal, spd)
        self.assertLess(spd, qual)

    def test_studio_engine_show_includes_all_four_profiles(self):
        ok, code, out = studio_engine.engine_action("show", self.MODEL)
        self.assertTrue(ok)
        self.assertEqual(code, 0)
        for token in ("Auto-Tune Pick", "Less RAM (Ultra)", "All-Round (Def)", "Speed (Max tok/s)", "Best Results"):
            self.assertIn(token, out)

    def test_studio_api_respects_advanced_overrides_and_kv_quant(self):
        h = _FakeStudioHandler({
            "power_profile": "balanced",
            "context": 32768,
            "eval_batch_size": 1024,
            "ttl": 1800,
            "kv_cache_quantization": "q4_0",
            "flash_attention": False,
            "offload_kv_cache_to_gpu": False,
            "unload_others": False,
        })
        res = h.model_action(f"/api/models/{self.MODEL}/load")
        p = res["payload"]
        self.assertEqual(p["context"], 32768)
        self.assertEqual(p["eval_batch_size"], 1024)
        self.assertEqual(p["ttl"], 1800)
        self.assertEqual(p["kv_cache_quantization"], "q4_0")
        self.assertFalse(p["flash_attention"])
        self.assertFalse(p["offload_kv_cache_to_gpu"])
        self.assertFalse(p["unload_others"])

    def test_lms_load_optimized_sends_ttl_kv_and_falls_back_cleanly(self):
        import lms_load_optimized
        with tempfile.TemporaryDirectory() as tmpdir:
            with patch.object(lms_load_optimized, "STUDIO", tmpdir):
                # Simulate LM Studio rejecting extended kv_cache_quantization (422) then accepting core payload (200)
                calls = []
                def _fake_post(host, port, payload):
                    calls.append(dict(payload))
                    if "kv_cache_quantization" in payload:
                        return False, 422, "unknown field"
                    return True, 200, json.dumps({"load_config": payload})

                with patch.object(lms_load_optimized, "_post_rest_payload", side_effect=_fake_post):
                    ok, _ = lms_load_optimized.load_model_optimized(
                        model=self.MODEL,
                        context=16384,
                        eval_batch_size=1024,
                        flash_attention=True,
                        offload_kv_cache_to_gpu=True,
                        ttl=600,
                        kv_cache_quantization="q8_0",
                        power_profile="speed",
                    )
                    self.assertTrue(ok)
                    self.assertEqual(len(calls), 2)
                    self.assertEqual(calls[0]["ttl"], 600)
                    self.assertEqual(calls[0]["kv_cache_quantization"], "q8_0")
                    self.assertNotIn("kv_cache_quantization", calls[1])
                    self.assertEqual(calls[1]["ttl"], 600)

                receipt_path = os.path.join(tmpdir, "logs", "last_load_config.json")
                self.assertTrue(os.path.isfile(receipt_path))
                with open(receipt_path, encoding="utf-8") as rf:
                    receipt = json.load(rf)
                self.assertEqual(receipt["method"], "rest_ttl_fallback")
                self.assertEqual(receipt["requested"]["ttl"], 600)
                self.assertEqual(receipt["requested"]["kv_cache_quantization"], "q8_0")

    def test_auto_tune_selects_safe_profile_for_hardware(self):
        with patch.object(studio_engine.model_discovery, "detect_hardware_profile", return_value={"ram_total_gb": 16.0, "ram_available_gb": 7.0}):
            with patch.object(studio_engine, "_detect_metal_wired_limit_gb", return_value=(10.7, False)):
                tuned = studio_engine.auto_tune_for_model(self.MODEL)
                self.assertIn(tuned["recommended_profile"], ("ultra_low_ram", "balanced"))
                self.assertTrue(tuned["fits_safely"])
        with patch.object(studio_engine.model_discovery, "detect_hardware_profile", return_value={"ram_total_gb": 36.0, "ram_available_gb": 24.0}):
            with patch.object(studio_engine, "_detect_metal_wired_limit_gb", return_value=(27.0, False)):
                tuned = studio_engine.auto_tune_for_model(self.MODEL)
                self.assertEqual(tuned["recommended_profile"], "quality")
                self.assertTrue(tuned["fits_safely"])


if __name__ == "__main__":
    unittest.main()

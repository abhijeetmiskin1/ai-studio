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

    def test_estimate_capability_forwards_kv_cache_quantization(self):
        q4 = model_estimation.estimate_capability(
            "model_load", self.MODEL,
            {"context": 32768, "low_ram": False, "power_profile": "balanced", "kv_cache_quantization": "q4_0"},
        )
        q8 = model_estimation.estimate_capability(
            "model_load", self.MODEL,
            {"context": 32768, "low_ram": False, "power_profile": "balanced", "kv_cache_quantization": "q8_0"},
        )
        fp16 = model_estimation.estimate_capability(
            "model_load", self.MODEL,
            {"context": 32768, "low_ram": False, "power_profile": "balanced", "kv_cache_quantization": "fp16"},
        )
        self.assertLess(q4, q8)
        self.assertLess(q8, fp16)

    def test_gateway_mem_falls_back_when_memjson_missing_or_stale(self):
        fallback = {"total_mb": 16384, "admission_mb": 6144, "free_pct": 45, "at": gateway.utc()}
        with tempfile.TemporaryDirectory() as tmpdir:
            missing_path = os.path.join(tmpdir, "missing.json")
            with patch.object(gateway, "MEMJSON", missing_path), \
                 patch.object(gateway, "_probe_macos_memory_fallback", return_value=fallback) as mock_probe:
                res = gateway.mem(force=True)
                self.assertEqual(res["admission_mb"], 6144)
                mock_probe.assert_called_once()

            stale_path = os.path.join(tmpdir, "stale.json")
            with open(stale_path, "w", encoding="utf-8") as f:
                json.dump({"total_mb": 16384, "admission_mb": 100, "free_pct": 1, "at": "2020-01-01T00:00:00Z"}, f)
            with patch.object(gateway, "MEMJSON", stale_path), \
                 patch.object(gateway, "_probe_macos_memory_fallback", return_value=fallback) as mock_probe2:
                gateway._MEM_CACHE["at"] = -10.0
                gateway._MEM_CACHE["val"] = {}
                res2 = gateway.mem()
                self.assertEqual(res2["admission_mb"], 6144)
                mock_probe2.assert_called_once()

    def test_gateway_evict_other_unleased_models_respects_active_leases(self):
        import sqlite3
        with tempfile.TemporaryDirectory() as tmpdir:
            db_path = os.path.join(tmpdir, "studio.db")
            conn = sqlite3.connect(db_path)
            conn.execute(
                "CREATE TABLE model_leases (id TEXT, model TEXT, state TEXT, expires_at TEXT)"
            )
            conn.execute(
                "INSERT INTO model_leases VALUES ('l1', 'leased-model', 'active', '2099-01-01T00:00:00Z')"
            )
            conn.commit()
            conn.close()

            loaded = {
                "target-model": "not-loaded",
                "leased-model": "loaded",
                "idle-model": "loaded",
            }
            fake_proc = unittest.mock.Mock(returncode=0)
            with patch.object(gateway, "DB", db_path), \
                 patch.object(gateway, "_lms_bin", return_value="/usr/local/bin/lms"), \
                 patch.object(gateway.subprocess, "run", return_value=fake_proc) as mock_run:
                evicted = gateway._evict_other_unleased_models("target-model", loaded)
                self.assertEqual(evicted, ["idle-model"])
                mock_run.assert_called_once_with(
                    ["/usr/local/bin/lms", "unload", "idle-model"],
                    capture_output=True, text=True, timeout=20,
                )

    def test_studio_api_lms_models_uses_loaded_context_and_active_profile(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cfg_path = os.path.join(tmpdir, "studio.json")
            with open(cfg_path, "w", encoding="utf-8") as f:
                json.dump({"mode": "power", "optimization_profile": "quality"}, f)
            sample = [
                {"id": self.MODEL, "state": "loaded", "loaded_context_length": 32768},
                {"id": "qwen3-4b-q4", "state": "not-loaded"},
            ]
            fake_resp = unittest.mock.Mock(status=200)
            fake_resp.read.return_value = json.dumps({"data": sample}).encode("utf-8")
            fake_conn = unittest.mock.Mock()
            fake_conn.getresponse.return_value = fake_resp
            with patch.object(studio_api, "CONFIG", cfg_path), \
                 patch.object(studio_api.http.client, "HTTPConnection", return_value=fake_conn), \
                 patch.object(studio_api, "_discover_disk_models", return_value=[]):
                models = studio_api.lms_models(force=True)
                by_id = {m["id"]: m for m in models}
                exp_loaded = model_estimation.estimate_model(
                    self.MODEL, 32768, 1, flash_attention=True, low_ram=False, power_profile="quality", kv_quant="fp16"
                )["estimate_mb"]
                exp_rec_ctx = model_estimation.recommended_context_for_model(
                    "qwen3-4b-q4", low_ram=False, power_profile="quality"
                )
                exp_unloaded = model_estimation.estimate_model(
                    "qwen3-4b-q4", exp_rec_ctx, 1, flash_attention=True, low_ram=False, power_profile="quality", kv_quant="fp16"
                )["estimate_mb"]
                self.assertEqual(by_id[self.MODEL]["estimated_mb"], exp_loaded)
                self.assertEqual(by_id["qwen3-4b-q4"]["estimated_mb"], exp_unloaded)

    def test_studio_engine_load_evicts_others_in_low_ram_mode(self):
        fake_proc = unittest.mock.Mock(returncode=0)
        with patch.object(studio_engine, "_lms_bin", return_value="/usr/local/bin/lms"), \
             patch.object(studio_engine, "loaded_models", return_value=["other-model", self.MODEL]), \
             patch.object(studio_engine.subprocess, "run", return_value=fake_proc) as mock_run, \
             patch.object(studio_engine.lms_load_optimized, "load_model_optimized", return_value=(True, "ok")) as mock_load:
            ok, code, _ = studio_engine.engine_action("load", self.MODEL, "ultra_low_ram")
            self.assertTrue(ok)
            self.assertEqual(code, 0)
            mock_run.assert_called_once_with(
                ["/usr/local/bin/lms", "unload", "other-model"],
                capture_output=True, text=True, timeout=20,
            )
            mock_load.assert_called_once()

    def test_studio_api_probe_macos_memory_applies_reserve_mb(self):
        vm_out = (
            "Mach Virtual Memory Statistics: (page size of 16384 bytes)\n"
            "Pages free: 100000.\n"
            "Pages active: 200000.\n"
            "Pages inactive: 200000.\n"
            "Pages speculative: 50000.\n"
            "Pages purgeable: 50000.\n"
            "Pages wired down: 100000.\n"
            "Pages occupied by compressor: 50000.\n"
        )
        fake_vm = unittest.mock.Mock(returncode=0, stdout=vm_out)
        fake_sw = unittest.mock.Mock(returncode=0, stdout="total = 2048.00M  used = 512.00M  free = 1536.00M")
        with patch.object(studio_api, "_HW_MEMSIZE_BYTES", 24 * 1024 * 1024 * 1024), \
             patch.object(studio_api.subprocess, "run", side_effect=[fake_vm, fake_sw]):
            res = studio_api._probe_macos_memory()
            self.assertEqual(res["reserve_mb"], 3072)
            self.assertEqual(res["purgeable_mb"], int(round((50000 * 16384) / (1024 * 1024))))
            self.assertEqual(res["admission_mb"], max(0, res["headroom_mb"] - 3072))

    def test_gateway_fit_context_caps_max_tokens_on_fast_and_small_contexts(self):
        # Fast path: prompt fits easily in 4096, but client asks for max_tokens=32768
        fast_req = {
            "model": self.MODEL,
            "messages": [{"role": "user", "content": "Hello world"}],
            "max_tokens": 32768,
        }
        fitted, compacted = gateway.fit_openai_request_to_context(fast_req, 4096, aggressive=False)
        self.assertFalse(compacted)
        self.assertLess(fitted["max_tokens"], 4096)

        # Compacted path on small 2048 context: remaining_for_out must not jump to 2048
        big_req = {
            "model": self.MODEL,
            "messages": [{"role": "user", "content": "x" * 12000}],
            "max_tokens": 32768,
        }
        fitted2, compacted2 = gateway.fit_openai_request_to_context(big_req, 2048, aggressive=False)
        self.assertTrue(compacted2)
        self.assertLess(fitted2["max_tokens"], 2048)

    def test_lms_load_optimized_falls_back_to_cli_when_rest_fails(self):
        import lms_load_optimized
        with tempfile.TemporaryDirectory() as tmpdir:
            fake_proc = unittest.mock.Mock(returncode=0, stdout="loaded ok", stderr="")
            with patch.object(lms_load_optimized, "STUDIO", tmpdir), \
                 patch.object(lms_load_optimized, "_try_rest_load", return_value=(False, "conn refused")), \
                 patch.object(lms_load_optimized, "_resolve_lms_exec", return_value="/usr/local/bin/lms"), \
                 patch.object(lms_load_optimized.subprocess, "run", return_value=fake_proc) as mock_run:
                ok, detail = lms_load_optimized.load_model_optimized(
                    model=self.MODEL,
                    context=4096,
                    ttl=120,
                    power_profile="ultra_low_ram",
                )
                self.assertTrue(ok)
                self.assertIn("loaded ok", detail)
                mock_run.assert_called_once()
                receipt_path = os.path.join(tmpdir, "logs", "last_load_config.json")
                self.assertTrue(os.path.isfile(receipt_path))
                with open(receipt_path, encoding="utf-8") as rf:
                    receipt = json.load(rf)
                self.assertEqual(receipt["method"], "lms_cli_fallback")

    def test_router_profile_aware_estimate_and_smallest_fitting_fallback(self):
        import router as studio_router
        eco_est = studio_router.estimate(self.MODEL, 16384, mode="eco")
        pwr_est = studio_router.estimate(self.MODEL, 16384, mode="power")
        self.assertLessEqual(eco_est, pwr_est)

        # Under tight admission_mb where qwen3.8-9b-distill doesn't fit but lfm3-1.7b does
        lfm_est = studio_router.estimate("lfm3-1.7b", 4096, mode="eco")
        tight_admission = lfm_est + studio_router.MARGIN + 256
        decision = studio_router.route(
            "write a short greeting",
            admission_mb=tight_admission,
            mode="eco",
            installed_models=["qwen3.8-9b-distill", "lfm3-1.7b"],
            resident_models=[],
        )
        self.assertEqual(decision["model"], "lfm3-1.7b")
        self.assertTrue(decision["fallback"])

    def test_model_discovery_ttl_cache_and_live_ram_downgrade(self):
        import model_discovery
        model_discovery._HW_PROFILE_CACHE["at"] = 0.0
        model_discovery._HW_PROFILE_CACHE["data"] = None
        p1 = model_discovery.detect_hardware_profile()
        with patch.object(model_discovery, "_run_cmd_short", side_effect=AssertionError("should use TTL cache")):
            p2 = model_discovery.detect_hardware_profile()
        self.assertEqual(p1["ram_total_gb"], p2["ram_total_gb"])

        sample_model = {"size_gb": 5.0, "category": "llm", "engines": ["lmstudio"], "min_ram_gb": 8}
        hw_tight = {
            "ram_total_gb": 24.0,
            "ram_available_gb": 3.0,
            "disk_free_gb": 100.0,
            "apple_silicon": True,
            "accelerators": ["Metal", "MLX"],
            "runtimes": {"lmstudio": {"available": True}},
        }
        compat = model_discovery.evaluate_compatibility(sample_model, hw_tight, context_k=8)
        self.assertEqual(compat["state"], "Good fit")
        self.assertFalse(compat["multitask_friendly"])
        self.assertEqual(compat["live_ram_available_gb"], 3.0)
        self.assertIn("immediately free", compat["explanation"])

    def test_muse_glimmer_14gb_stays_under_15gb_in_low_ram(self):
        for mid in ("muse-glimmer-1.5-30b-ud-q3-k-xl", "Muse-Glimmer-1.5-30B-IQ3_M"):
            ulr_ctx = model_estimation.recommended_context_for_model(mid, low_ram=True, power_profile="ultra_low_ram")
            ulr = model_estimation.estimate_model(
                mid, ulr_ctx, 1, flash_attention=True, low_ram=True, power_profile="ultra_low_ram", kv_quant="q4_0"
            )
            self.assertEqual(ulr["source"], "quant-aware-fallback")
            self.assertLess(ulr["estimate_mb"], 15360, f"{mid} ultra_low_ram exceeded 15 GiB: {ulr}")

        for sz_bytes in (14_000_000_000, 14 * 1024 * 1024 * 1024):
            ulr = model_estimation.estimate_model(
                "muse-glimmer-1.5-30b", 4096, 1,
                flash_attention=True, low_ram=True, power_profile="ultra_low_ram",
                kv_quant="q4_0", size_bytes=sz_bytes,
            )
            self.assertEqual(ulr["source"], "disk-weights+overhead")
            self.assertLess(ulr["estimate_mb"], 15360, f"14GB disk model exceeded 15 GiB: {ulr}")

        with tempfile.TemporaryDirectory() as tmpdir:
            model_dir = os.path.join(tmpdir, "unsloth", "Muse-Glimmer-1.5-30B-GGUF")
            os.makedirs(model_dir, exist_ok=True)
            gguf_path = os.path.join(model_dir, "Muse-Glimmer-1.5-30B-Q3_K_XL.gguf")
            with open(gguf_path, "wb") as gf:
                gf.truncate(14_000_000_000)
            model_estimation._DISK_SIZE_CACHE["at"] = 0.0
            model_estimation._DISK_SIZE_CACHE["by_key"] = {}
            model_estimation._DISK_SIZE_CACHE["entries"] = []
            with patch.dict(os.environ, {"LMSTUDIO_MODELS_DIR": tmpdir}):
                # Exact/normalized match
                est = model_estimation.estimate_model(
                    "muse-glimmer-1.5-30b-q3-k-xl", 4096, 1,
                    flash_attention=True, low_ram=True, power_profile="ultra_low_ram", kv_quant="q4_0",
                )
                # Fuzzy prefix match when LM Studio ID omits the Q3 suffix
                est_no_suffix = model_estimation.estimate_model(
                    "muse-glimmer-1.5-30b", 4096, 1,
                    flash_attention=True, low_ram=True, power_profile="ultra_low_ram", kv_quant="q4_0",
                )
            model_estimation._DISK_SIZE_CACHE["at"] = 0.0
            model_estimation._DISK_SIZE_CACHE["by_key"] = {}
            model_estimation._DISK_SIZE_CACHE["entries"] = []
            self.assertEqual(est["source"], "disk-weights+overhead")
            self.assertLess(est["estimate_mb"], 15000)
            self.assertEqual(est_no_suffix["source"], "disk-weights+overhead")
            self.assertLess(est_no_suffix["estimate_mb"], 15000)

        # Live LM Studio quantization metadata fallback when ID omits Q3 and disk is absent
        est_meta = model_estimation.estimate_model(
            "muse-glimmer-1.5-30b", 4096, 1,
            flash_attention=True, low_ram=True, power_profile="ultra_low_ram",
            kv_quant="q4_0", quantization="Q3_K_XL",
        )
        self.assertLess(est_meta["estimate_mb"], 15360)

    def test_lms_load_optimized_resolves_auto_kv_quant_by_profile(self):
        import lms_load_optimized
        ext_ulr, _ = lms_load_optimized._build_rest_payloads(
            self.MODEL, 4096, 64, True, True, ttl=120, kv_cache_quantization="auto", power_profile="ultra_low_ram"
        )
        ext_bal, _ = lms_load_optimized._build_rest_payloads(
            self.MODEL, 16384, 256, True, True, ttl=300, kv_cache_quantization="auto", power_profile="balanced"
        )
        ext_qual, _ = lms_load_optimized._build_rest_payloads(
            self.MODEL, 32768, 512, True, True, ttl=900, kv_cache_quantization="auto", power_profile="quality"
        )
        self.assertEqual(ext_ulr["kv_cache_quantization"], "q4_0")
        self.assertEqual(ext_bal["kv_cache_quantization"], "q8_0")
        self.assertEqual(ext_qual["kv_cache_quantization"], "fp16")


if __name__ == "__main__":
    unittest.main()

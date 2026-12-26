"""Unit tests for scripts/advanced_inference.py."""

import unittest

from scripts import advanced_inference


class TestAdvancedInference(unittest.TestCase):
    def test_native_engine_adapter_schema(self):
        mag = advanced_inference.StudioNativeEngineAdapter().detect_installation()
        self.assertEqual(mag["id"], "studio_native_engine")
        self.assertEqual(mag["license"], "Built-in")
        self.assertIn("low_ram_memory_saver", mag["capabilities"])
        self.assertIsInstance(mag["supported_architectures"], list)
        self.assertGreaterEqual(len(mag["supported_architectures"]), 6)

    def test_apple_silicon_capability_matrix(self):
        matrix = advanced_inference.get_backend_capability_matrix()
        ids = {b["id"] for b in matrix}
        for required in ("lm_studio", "mlx", "gmlx", "llama_cpp", "studio_native_engine", "ollama"):
            self.assertIn(required, ids)
        for entry in matrix:
            self.assertIn("license", entry)
            self.assertIn("supported_quantizations", entry)
            self.assertIn("known_limitations", entry)

    def test_hardware_gated_optimization_registry(self):
        apple_hw = {"arch": "arm64", "os": "Darwin", "ram_total_gb": 24.0}
        reg = advanced_inference.get_optimization_registry(apple_hw)
        by_id = {r["id"]: r for r in reg}
        self.assertTrue(by_id["download_prequant_gguf_mlx"]["supported_on_this_device"])
        self.assertTrue(by_id["mlx_convert_quantize"]["supported_on_this_device"])
        self.assertFalse(by_id["nvidia_model_optimizer"]["supported_on_this_device"])
        self.assertFalse(by_id["vllm_llm_compressor"]["supported_on_this_device"])
        self.assertFalse(by_id["intel_neural_compressor"]["supported_on_this_device"])

    def test_backend_recommendation_and_manual_override(self):
        apple_hw = {
            "arch": "arm64",
            "os": "Darwin",
            "macos_version": "26.3",
            "ram_total_gb": 24.0,
            "runtimes": [{"id": "lm_studio", "available": True}],
        }
        rec = advanced_inference.recommend_backend_for_model("gemma-4-12b-q4", hw=apple_hw)
        self.assertEqual(rec["selection_mode"], "recommended")
        self.assertIn("recommended_backend", rec)
        self.assertGreaterEqual(len(rec["candidates"]), 5)

        manual = advanced_inference.recommend_backend_for_model(
            "gemma-4-12b-q4", hw=apple_hw, manual_override="llama_cpp"
        )
        self.assertEqual(manual["selection_mode"], "manual")
        self.assertEqual(manual["selected_backend"], "llama_cpp")

    def test_moe_catalog_and_trending_repos(self):
        self.assertGreaterEqual(len(advanced_inference.MOE_CATALOG), 4)
        for m in advanced_inference.MOE_CATALOG:
            self.assertGreater(m["total_params_b"], m["active_params_b"])
            self.assertGreater(m["num_experts"], m["active_experts_per_token"])
        self.assertGreaterEqual(len(advanced_inference.TRENDING_REPOS), 8)
        for repo in advanced_inference.TRENDING_REPOS:
            self.assertFalse(repo["auto_install"])


if __name__ == "__main__":
    unittest.main()

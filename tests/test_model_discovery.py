#!/usr/bin/env python3
"""Unit tests for scripts/model_discovery.py (Phase 1, 2, 3, 8, 9)."""
import json
import os
import sys
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS_DIR = os.path.join(REPO_ROOT, "scripts")
if SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, SCRIPTS_DIR)

import model_discovery as md


class TestModelDiscovery(unittest.TestCase):
    def test_eleven_size_buckets_defined_and_ordered(self):
        self.assertEqual(len(md.SIZE_BUCKETS), 11)
        prev_max = 0.0
        for b in md.SIZE_BUCKETS:
            self.assertEqual(b["min_gb"], prev_max)
            self.assertGreater(b["max_gb"], b["min_gb"])
            prev_max = b["max_gb"]
        self.assertEqual(md.size_bucket_for_gb(1.2), "0-2")
        self.assertEqual(md.size_bucket_for_gb(3.8), "2-5")
        self.assertEqual(md.size_bucket_for_gb(6.0), "5-7")
        self.assertEqual(md.size_bucket_for_gb(8.5), "7-10")
        self.assertEqual(md.size_bucket_for_gb(12.0), "10-14")
        self.assertEqual(md.size_bucket_for_gb(18.0), "14-20")
        self.assertEqual(md.size_bucket_for_gb(22.0), "20-24")
        self.assertEqual(md.size_bucket_for_gb(28.0), "24-32")
        self.assertEqual(md.size_bucket_for_gb(40.0), "32-48")
        self.assertEqual(md.size_bucket_for_gb(55.0), "48-64")
        self.assertEqual(md.size_bucket_for_gb(72.0), "64+")

    def test_hardware_detection_schema(self):
        hw = md.detect_hardware_profile()
        for key in (
            "os", "arch", "cpu_model", "physical_cores", "ram_total_gb",
            "ram_available_gb", "disk_free_gb", "tier_label", "accelerators", "runtimes"
        ):
            self.assertIn(key, hw)
        self.assertGreater(hw["ram_total_gb"], 0)
        self.assertIsInstance(hw["runtimes"], dict)
        self.assertIn("mlx", hw["runtimes"])
        self.assertIn("llama.cpp", hw["runtimes"])

    def test_compatibility_six_states(self):
        hw_8 = {"ram_total_gb": 8.0, "apple_silicon": True, "runtimes": {"mlx": {"available": True}, "llama.cpp": {"available": True}}}
        hw_24 = {"ram_total_gb": 24.0, "apple_silicon": True, "runtimes": {"mlx": {"available": True}, "llama.cpp": {"available": True}}}
        hw_intel = {"ram_total_gb": 32.0, "apple_silicon": False, "runtimes": {"mlx": {"available": False}, "llama.cpp": {"available": True}}}

        small_model = {
            "id": "test-small",
            "size_gb": 2.5,
            "min_ram_gb": 8,
            "recommended_ram_gb": 8,
            "engines": ["llama.cpp", "mlx"],
        }
        large_model = {
            "id": "test-large",
            "size_gb": 40.0,
            "min_ram_gb": 48,
            "recommended_ram_gb": 64,
            "engines": ["llama.cpp", "mlx"],
        }
        mlx_only = {
            "id": "test-mlx-only",
            "size_gb": 4.0,
            "min_ram_gb": 8,
            "recommended_ram_gb": 8,
            "engines": ["mlx"],
        }

        c1 = md.evaluate_compatibility(small_model, hw_24)
        self.assertEqual(c1["state"], "Excellent fit")
        self.assertTrue(c1["can_load"])

        c2 = md.evaluate_compatibility(large_model, hw_8)
        self.assertIn(c2["state"], ("Not recommended", "Memory constrained"))

        c3 = md.evaluate_compatibility(mlx_only, hw_intel)
        self.assertEqual(c3["state"], "Unsupported")
        self.assertFalse(c3["can_load"])

    def test_catalog_payload_and_pareto_frontier(self):
        payload = md.get_catalog_payload()
        self.assertIn("hardware", payload)
        self.assertIn("size_buckets", payload)
        self.assertIn("models", payload)
        self.assertIn("pareto", payload)
        self.assertEqual(len(payload["size_buckets"]), 11)
        self.assertGreaterEqual(len(payload["models"]), 30)

        allowed_sources = {
            "Official",
            "Independent",
            "Community",
            "Vendor-reported",
            "Provisional",
            "AI Studio local",
            "Estimated",
            "Not evaluated",
        }
        for m in payload["models"]:
            self.assertIn("compatibility", m)
            self.assertIn("size_bucket", m)
            self.assertIn("size_gb", m)
            self.assertIn("params_total_b", m)
            self.assertIn("params_active_b", m)
            for bname, binfo in (m.get("benchmarks") or {}).items():
                self.assertIn("score", binfo)
                self.assertIn("source_type", binfo)
                self.assertIn(binfo["source_type"], allowed_sources)
                self.assertIn("source_name", binfo)
                self.assertIn("date", binfo)

        self.assertGreater(len(payload["pareto"].get("mmlu_pro_vs_size", [])), 0)
        self.assertGreater(len(payload["pareto"].get("gpqa_vs_size", [])), 0)
        self.assertGreater(len(payload["pareto"].get("local_llm_index_vs_size", [])), 0)

    def test_catalog_serializes_to_json(self):
        payload = md.get_catalog_payload()
        raw = json.dumps(payload)
        self.assertGreater(len(raw), 10000)


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Unit tests for Phase B: Memory, Speed & Coding-Agent UX."""
import os
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import advanced_inference as ai
import gateway as gw
import model_discovery as md


class TestPhaseBAgentUX(unittest.TestCase):
    def test_prune_stale_tool_outputs_preserves_recent_and_shrinks_old(self):
        big_old = "line\n" * 400
        big_recent_1 = "recent1\n" * 300
        big_recent_2 = "recent2\n" * 300
        msgs = [
            {"role": "user", "content": "Inspect the repo"},
            {"role": "assistant", "content": None, "tool_calls": [{"id": "c1", "type": "function", "function": {"name": "read", "arguments": "{}"}}]},
            {"role": "tool", "tool_call_id": "c1", "content": big_old},
            {"role": "assistant", "content": None, "tool_calls": [{"id": "c2", "type": "function", "function": {"name": "grep", "arguments": "{}"}}]},
            {"role": "tool", "tool_call_id": "c2", "content": big_recent_1},
            {"role": "assistant", "content": None, "tool_calls": [{"id": "c3", "type": "function", "function": {"name": "bash", "arguments": "{}"}}]},
            {"role": "tool", "tool_call_id": "c3", "content": big_recent_2},
        ]
        pruned, count, saved = gw.prune_stale_tool_outputs(msgs, protect_recent_tool_turns=2, min_prune_chars=600)
        self.assertEqual(count, 1)
        self.assertGreater(saved, 400)
        self.assertIn("Old tool output pruned", pruned[2]["content"])
        self.assertEqual(pruned[4]["content"], big_recent_1)
        self.assertEqual(pruned[6]["content"], big_recent_2)

    def test_fit_context_prunes_before_dropping_turns(self):
        old_blob = "X" * 12000
        req = {
            "model": "local",
            "max_tokens": 512,
            "messages": [
                {"role": "system", "content": "You are a coding agent."},
                {"role": "user", "content": "Check git status and tests"},
                {"role": "assistant", "content": None, "tool_calls": [{"id": "c1", "type": "function", "function": {"name": "bash", "arguments": "{}"}}]},
                {"role": "tool", "tool_call_id": "c1", "content": old_blob},
                {"role": "assistant", "content": "Step 1 done."},
                {"role": "tool", "tool_call_id": "c2", "content": "ok2"},
                {"role": "tool", "tool_call_id": "c3", "content": "ok3"},
                {"role": "user", "content": "Now summarize what failed."},
            ],
        }
        fitted, compacted = gw.fit_openai_request_to_context(req, n_ctx=4096, aggressive=False)
        self.assertTrue(compacted)
        # All 8 messages should survive because Stage-1 pruning freed enough tokens without dropping turns
        self.assertEqual(len(fitted["messages"]), 8)
        self.assertIn("Old tool output pruned", fitted["messages"][3]["content"])

    def test_route_tools_for_turn_prioritizes_query_relevant_tools(self):
        tools = [
            {"type": "function", "function": {"name": "alpha_calendar_sync", "description": "Sync calendar events", "parameters": {"type": "object", "properties": {"x": {"type": "string"}}}}},
            {"type": "function", "function": {"name": "beta_weather_check", "description": "Check weather forecast", "parameters": {"type": "object", "properties": {"y": {"type": "string"}}}}},
            {"type": "function", "function": {"name": "sqlite_schema_migrate", "description": "Run SQLite database migration", "parameters": {"type": "object", "properties": {"db": {"type": "string"}}}}},
            {"type": "function", "function": {"name": "gamma_music_play", "description": "Play background audio", "parameters": {"type": "object", "properties": {"z": {"type": "string"}}}}},
        ]
        msgs = [{"role": "user", "content": "Please run the sqlite migration on our database"}]
        # Tight token budget that only fits 1-2 tools
        routed = gw.route_tools_for_turn(tools, msgs, max_tokens=70)
        names = [t["function"]["name"] for t in routed]
        self.assertTrue(len(names) >= 1)
        self.assertEqual(names[0], "sqlite_schema_migrate")

    def test_ssd_kv_cache_backends_and_bounded_disk_policy(self):
        fake_hw = {
            "os": "macOS 26.3",
            "arch": "arm64",
            "apple_silicon": True,
            "ram_total_gb": 24.0,
            "disk_total_gb": 500.0,
            "disk_free_gb": 120.0,
            "runtimes": {},
        }
        ssd = ai.detect_ssd_kv_cache_backends(fake_hw)
        self.assertEqual(ssd["policy"]["max_disk_fraction"], 0.10)
        self.assertEqual(ssd["policy"]["min_free_disk_fraction"], 0.05)
        self.assertEqual(ssd["policy"]["ttl_hours"], 24)
        # 10% of 500 GB = 50 GB, and 120 - 25 (5% reserve) = 95 GB -> cap is 50.0 GB
        self.assertEqual(ssd["recommended_ssd_cap_gb"], 50.0)
        self.assertTrue(ssd["disk_safe"])

        matrix = ai.get_backend_capability_matrix(fake_hw)
        ids = {b["id"] for b in matrix}
        self.assertIn("omlx", ids)
        self.assertIn("vllm_mlx", ids)
        omlx = next(b for b in matrix if b["id"] == "omlx")
        self.assertTrue(omlx["ssd_kv_cache"])
        self.assertEqual(omlx["ssd_kv_cache_cap_gb"], 50.0)

    def test_hf_download_diagnostics_2x_disk_margin_and_env_recommendations(self):
        diag_small = md.hf_download_diagnostics(target_size_gb=15.0)
        self.assertEqual(diag_small["required_free_gb_2x"], 30.0)
        self.assertEqual(diag_small["recommended_env"]["HF_HUB_DOWNLOAD_TIMEOUT"], "60")
        self.assertEqual(diag_small["recommended_env"]["HF_HUB_ETAG_TIMEOUT"], "900")
        self.assertEqual(diag_small["recommended_env"].get("HF_HUB_DISABLE_XET"), "1")

        # Huge impossible model should fail disk_safe with warning
        diag_huge = md.hf_download_diagnostics(target_size_gb=999999.0)
        self.assertFalse(diag_huge["disk_safe"])
        self.assertFalse(diag_huge["ok"])
        self.assertTrue(any("2x safety margin" in w for w in diag_huge["warnings"]))


if __name__ == "__main__":
    unittest.main()

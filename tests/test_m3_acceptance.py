import json
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "scripts"))

import advanced_inference as ai
import model_discovery as md


class TestM3Acceptance(unittest.TestCase):
    def test_catalog_all_models_have_provenance_and_verified_repos(self):
        payload = md.get_catalog_payload()
        self.assertGreaterEqual(payload["count"], 40)
        by_id = {m["id"]: m for m in payload["models"]}
        self.assertEqual(by_id["muse-glimmer-1.5-30b-nvfp4"]["repo_id"], "meta-models/Muse-Glimmer-1.5-30B-NVFP4")
        self.assertIn("qwen3.5-35b-a3b-q4", by_id)
        self.assertIn("phi-4-mini-instruct-q4", by_id)
        self.assertIn("qwen3.5-4b-q4", by_id)
        for m in payload["models"]:
            self.assertTrue(m.get("benchmark_source"), f"Missing benchmark_source on {m['id']}")
            self.assertTrue(m.get("license"), f"Missing license on {m['id']}")
            self.assertTrue(m.get("repo_id"), f"Missing repo_id on {m['id']}")
            self.assertGreater(m.get("runtime_ram_gb", 0), m.get("size_gb", 0), f"runtime_ram_gb must exceed size_gb on {m['id']}")
            self.assertTrue(m.get("recommendation_label"), f"Missing recommendation_label on {m['id']}")

    def test_m3_correction_ui_cleanup_and_optimization_wiring(self):
        cv = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/App/ContentView.swift").read_text(encoding="utf-8")
        self.assertNotIn("[.overview, .liveModels, .intelligence,", cv)
        mv = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Features/ManagementViews.swift").read_text(encoding="utf-8")
        self.assertIn("TopHFRecommendationsSection()", mv)
        ol = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Features/OptimizationLabView.swift").read_text(encoding="utf-8")
        self.assertIn("@EnvironmentObject private var state: AppState", ol)
        self.assertIn("Apply & Load", ol)
        self.assertIn("launchOptimizedModel", ol)

    def test_advanced_inference_cli_snapshot_and_manual_override(self):
        p = subprocess.run(
            [sys.executable, str(REPO_ROOT / "scripts/advanced_inference.py"), "snapshot", "gemma-4-12b-q4", "mlx"],
            capture_output=True, text=True, check=True, timeout=15
        )
        data = json.loads(p.stdout)
        self.assertEqual(data["recommendation"]["selected_backend"], "mlx")
        self.assertEqual(data["recommendation"]["selection_mode"], "manual")
        self.assertGreaterEqual(len(data["backends"]), 6)
        self.assertGreaterEqual(len(data["optimizers"]), 7)
        self.assertGreaterEqual(len(data["moe_models"]), 4)
        self.assertGreaterEqual(len(data["trending"]), 8)
        for repo in data["trending"]:
            self.assertFalse(repo["auto_install"], f"auto_install must be False for {repo['repo']}")

    def test_packaged_zip_security_and_structure(self):
        zp = REPO_ROOT / "dist/AI-Studio-macOS.zip"
        if not zp.exists():
            self.skipTest("dist/AI-Studio-macOS.zip not built yet")
        with zipfile.ZipFile(zp, "r") as zf:
            names = zf.namelist()
            self.assertTrue(any("Contents/MacOS/AIStudio" in n for n in names))
            self.assertFalse(any(n.startswith("/") or ".." in n for n in names), "Path traversal detected in ZIP")
            self.assertFalse(any("api_token" in n or n.endswith(".env") for n in names), "Credentials leaked in ZIP")
            self.assertFalse(any(n.endswith(".db") or n.endswith(".sqlite") for n in names), "User DB leaked in ZIP")

    def test_no_shell_true_or_secret_leaks_in_new_scripts(self):
        for rel in ("scripts/model_discovery.py", "scripts/advanced_inference.py"):
            txt = (REPO_ROOT / rel).read_text(encoding="utf-8")
            self.assertNotIn("shell=True", txt, f"shell=True found in {rel}")
            self.assertNotIn("/Users/abhijeetmiskin", txt, f"Personal path hardcoded in {rel}")

    def test_apple_silicon_detection_and_gmlx_macos_26_compatibility(self):
        hw = {
            "os": "macOS 26.3",
            "arch": "arm64",
            "apple_silicon": True,
            "ram_total_gb": 24.0,
            "runtimes": {
                "lmstudio": {"available": True},
                "llama.cpp": {"available": True},
                "mlx": {"available": False},
            },
        }
        backends = {b["id"]: b for b in ai.get_backend_capability_matrix(hw)}
        self.assertTrue(backends["gmlx"]["os_compatible_here"])
        self.assertTrue(backends["lm_studio"]["installed"])
        self.assertTrue(backends["llama_cpp"]["installed"])

        opts = {o["id"]: o for o in ai.get_optimization_registry(hw)}
        self.assertTrue(opts["mlx_convert_quantize"]["supported_on_this_device"])
        self.assertTrue(opts["gmlx_lora_distill_rlvr"]["supported_on_this_device"])
        self.assertFalse(opts["nvidia_model_optimizer"]["supported_on_this_device"])
        self.assertFalse(opts["vllm_llm_compressor"]["supported_on_this_device"])
        self.assertFalse(opts["intel_neural_compressor"]["supported_on_this_device"])

    def test_recommend_backend_reads_real_size_and_moe_flags(self):
        hw = {
            "os": "macOS 26.3",
            "arch": "arm64",
            "apple_silicon": True,
            "ram_total_gb": 24.0,
            "runtimes": {"lmstudio": {"available": True}},
        }
        small = ai.recommend_backend_for_model("qwen3.5-4b-q4", hw=hw)
        self.assertLess(small["model_size_gb"], 4.0)
        self.assertFalse(small["is_moe"])
        self.assertFalse(small["exceeds_comfortable_ram"])

        big_moe = ai.recommend_backend_for_model("deepseek-v4.1-flash-ud-q2", hw=hw)
        self.assertGreater(big_moe["model_size_gb"], 50.0)
        self.assertTrue(big_moe["is_moe"])
        self.assertTrue(big_moe["exceeds_comfortable_ram"])
        self.assertIn(big_moe["recommended_backend"], ("studio_native_engine", "gmlx"))

    def test_benchmark_cli_accepts_port_arg_for_native_engine(self):
        p = subprocess.run(
            [sys.executable, str(REPO_ROOT / "scripts/advanced_inference.py"), "benchmark", "", "1", "10100"],
            capture_output=True, text=True, check=True, timeout=15
        )
        res = json.loads(p.stdout)
        self.assertIn(res["status"], ("BLOCKED", "PASS", "FAIL"))
        if res["status"] == "BLOCKED":
            self.assertIn("10100", res["reason"])

    def test_top_hf_recommendations_wired_to_one_click_downloader(self):
        src = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Features/TopHFRecommendationsSection.swift").read_text(encoding="utf-8")
        self.assertIn("SectionModelDownloader.shared", src)
        self.assertIn("downloader.download(", src)
        self.assertIn("selectedCategory", src)
        for key in ('"llm"', '"coding"', '"reasoning"', '"image"', '"video"', '"voice"', '"transcription"', '"music"', '"embedding"', '"threed"'):
            self.assertIn(key, src, f"Missing exact category key {key} in TopHFRecommendationsSection.swift")

    def test_dec_2026_champions_present_across_all_modalities(self):
        payload = md.get_catalog_payload()
        self.assertGreaterEqual(payload["count"], 80)
        by_id = {m["id"]: m for m in payload["models"]}
        for mid in (
            "lfm3-1.7b-q4", "lfm3-vl-2b-mlx-5bit", "lfm3-audio-2b-mlx-4bit", "lfm3-omni-2b-mlx-4bit",
            "bonsai-27b-1bit", "bonsai-27b-ternary",
            "muse-glimmer-1.5-30b-ud-q4-k-xl", "muse-glimmer-1.5-30b-ud-iq4-xs", "muse-glimmer-1.5-30b-ud-q3-k-xl",
            "inkling-2-mini-q4-k-m",
            "muse-glimmer-1.5-30b-unbound-int4", "gemma-4-31b-heretic-q4", "gemma-4-26b-a4b-heretic-iq4-xs", "qwen3.5-9b-heretic-q4",
            "qwen3.5-4b-q4", "gemma-4-e4b-q4", "phi-4-mini-instruct-q4",
            "qwen3.5-9b-q4", "deepseek-r1-0528-qwen3-8b-q4", "gemma-4-12b-unified-q4",
            "muse-glimmer-1.5-30b-iq3-s-rco", "gpt-oss-20b-q4", "qwen4-35b-a3b-nvfp4",
            "qwen-image-2512", "flux2-klein-4b-q4", "hidream-i1-full-q4", "glm-image-16b",
            "ltx-2.5-22b", "hunyuanvideo-1.5",
            "chatterbox-tts", "qwen3-tts-1.7b-4bit", "orpheus-tts-3b", "pocket-tts-100m",
            "qwen3-asr-1.7b", "parakeet-tdt-0.6b-v2",
            "acestep-v15-xl-turbo", "yue2-3b-gguf",
            "trellis-2", "hunyuan3d-2.1", "step1x-3d",
        ):
            self.assertIn(mid, by_id, f"Missing Dec 25 2026 champion {mid} in model_discovery.py")
        self.assertEqual(by_id["muse-glimmer-1.5-30b-unbound-int4"]["category"], "uncensored")
        src = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Features/TopHFRecommendationsSection.swift").read_text(encoding="utf-8")
        self.assertIn('"uncensored"', src)
        dl = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Core/SectionModelDownloader.swift").read_text(encoding="utf-8")
        self.assertIn("case uncensored", dl)
        self.assertIn("prism-ml/Ternary-Bonsai-27B-gguf", dl)
        self.assertIn("InterpreticAI/Inkling-2-Mini-GGUF", dl)
        self.assertIn("LiquidAI/LFM3-1.7B-GGUF", dl)

    def test_category_wise_rankings_complete_and_valid(self):
        payload = md.get_catalog_payload()
        by_id = {m["id"]: m for m in payload["models"]}
        rankings = payload.get("category_rankings") or []
        self.assertGreaterEqual(len(rankings), 14)
        rank_by_id = {r["id"]: r for r in rankings}
        for req in (
            "coding", "reasoning", "tool_calling", "uncensored", "math",
            "multimodal", "fast_compact", "image", "video", "voice",
            "transcription", "music", "embedding", "threed",
        ):
            self.assertIn(req, rank_by_id, f"Missing category ranking {req}")
            mids = rank_by_id[req]["ranked_model_ids"]
            self.assertGreaterEqual(len(mids), 3, f"Category {req} should have >=3 ranked models")
            self.assertEqual(len(mids), len(set(mids)), f"Duplicate model IDs in category {req}")
            for mid in mids:
                self.assertIn(mid, by_id, f"Category {req} references unknown model ID {mid}")
        for mid in rank_by_id["uncensored"]["ranked_model_ids"]:
            self.assertEqual(by_id[mid]["category"], "uncensored", f"Non-uncensored model {mid} in uncensored ranking")
        dl = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Core/SectionModelDownloader.swift").read_text(encoding="utf-8")
        for case_name in ("case reasoning", "case toolCalling", "case math", "case multimodal"):
            self.assertIn(case_name, dl)
        src = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Features/TopHFRecommendationsSection.swift").read_text(encoding="utf-8")
        self.assertIn("By Category Rank", src)
        self.assertIn("By Size Range", src)

    def test_modality_sub_rankings_complete_and_valid(self):
        payload = md.get_catalog_payload()
        by_id = {m["id"]: m for m in payload["models"]}
        sub_map = payload.get("modality_sub_rankings") or {}
        for mod in ("image", "video", "threed", "voice", "transcription", "music", "embedding"):
            self.assertIn(mod, sub_map, f"Missing modality_sub_rankings for {mod}")
            subs = sub_map[mod]
            self.assertGreaterEqual(len(subs), 2, f"Modality {mod} should have >=2 sub-rankings")
            for sub in subs:
                mids = sub.get("ranked_model_ids") or []
                self.assertGreaterEqual(len(mids), 2, f"Sub-ranking {sub['id']} should have >=2 models")
                self.assertEqual(len(mids), len(set(mids)), f"Duplicate IDs in sub-ranking {sub['id']}")
                for mid in mids:
                    self.assertIn(mid, by_id, f"Sub-ranking {sub['id']} references unknown model ID {mid}")
        dl = (REPO_ROOT / "native/AIStudio/Sources/AIStudio/Core/SectionModelDownloader.swift").read_text(encoding="utf-8")
        self.assertIn("struct ModalitySubRank", dl)
        for sub_id in ("image_quality", "image_text", "video_av", "video_mlx", "threed_pbr", "voice_cloning", "asr_multilingual", "music_vocals"):
            self.assertIn(f'"{sub_id}"', dl, f"Missing ModalitySubRank {sub_id} in SectionModelDownloader.swift")


if __name__ == "__main__":
    unittest.main()

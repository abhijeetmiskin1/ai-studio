import importlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import local_mlx_train_runner as runner  # noqa: E402
import training_dataset as td  # noqa: E402


class TestTrainingPipeline(unittest.TestCase):
    def test_resolve_data_root_and_train_python_env_override(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            fake_py = tmp_path / "environments" / "training" / "bin" / "python"
            fake_py.parent.mkdir(parents=True, exist_ok=True)
            fake_py.write_text("#!/bin/sh\n", encoding="utf-8")
            old_root = os.environ.get("AI_STUDIO_ROOT")
            old_py = os.environ.get("AI_STUDIO_TRAIN_PYTHON")
            try:
                os.environ["AI_STUDIO_ROOT"] = str(tmp_path)
                os.environ.pop("AI_STUDIO_TRAIN_PYTHON", None)
                resolved_root = runner._resolve_data_root()
                self.assertEqual(resolved_root, tmp_path)
                resolved_py = runner._resolve_train_python(resolved_root)
                self.assertEqual(resolved_py, fake_py)
            finally:
                if old_root is None:
                    os.environ.pop("AI_STUDIO_ROOT", None)
                else:
                    os.environ["AI_STUDIO_ROOT"] = old_root
                if old_py is None:
                    os.environ.pop("AI_STUDIO_TRAIN_PYTHON", None)
                else:
                    os.environ["AI_STUDIO_TRAIN_PYTHON"] = old_py

    def test_small_dataset_min_valid_respects_batch_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            ds_file = tmp_path / "small.jsonl"
            rows = [
                {"instruction": f"Question {i}", "output": f"Answer {i}"}
                for i in range(10)
            ]
            ds_file.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")
            work_dir = tmp_path / "work"
            report = runner.prepare_and_repair_datasets(
                ds_file, work_dir, split_ratio=0.9, seed=42, max_rows=0, min_valid=4
            )
            self.assertTrue(report["ok"])
            self.assertGreaterEqual(report["valid_rows"], 4)
            self.assertGreaterEqual(report["train_rows"], 4)
            self.assertTrue((work_dir / "train.jsonl").is_file())
            self.assertTrue((work_dir / "valid.jsonl").is_file())
            first = json.loads((work_dir / "train.jsonl").read_text(encoding="utf-8").splitlines()[0])
            self.assertIn("messages", first)

    def test_build_lora_command_flags_and_resume(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            resume_file = tmp_path / "adapters.safetensors"
            resume_file.write_bytes(b"stub")
            cmd = runner.build_lora_command(
                train_py=Path("/usr/bin/python3"),
                model="mlx-community/gemma-4-e4b-it-4bit",
                data_dir=tmp_path / "data",
                adapter_dir=tmp_path / "adapters",
                iters=50,
                batch_size=2,
                lr=2e-5,
                lora_layers=8,
                save_every=25,
                seed=7,
                fine_tune_type="full",
                max_seq_length=1024,
                grad_accumulation_steps=2,
                resume_adapter_file=resume_file,
            )
            self.assertIn("--grad-checkpoint", cmd)
            self.assertIn("--fine-tune-type", cmd)
            self.assertEqual(cmd[cmd.index("--fine-tune-type") + 1], "full")
            self.assertEqual(cmd[cmd.index("--max-seq-length") + 1], "1024")
            self.assertEqual(cmd[cmd.index("--grad-accumulation-steps") + 1], "2")
            self.assertIn("--resume-adapter-file", cmd)
            self.assertEqual(cmd[cmd.index("--resume-adapter-file") + 1], str(resume_file))

    def test_resolve_mlx_trainable_model_gguf_and_heretic(self):
        heretic = runner.resolve_mlx_trainable_model("nurdich/Qwen3.8-9B-Distill-uncensored-heretic")
        self.assertTrue(heretic["trainable"])
        self.assertEqual(heretic["source_repo"], runner.HERETIC_9B_REPO)

        generic_gguf = runner.resolve_mlx_trainable_model("/tmp/some-random-model-Q4_K_M.gguf")
        self.assertFalse(generic_gguf["trainable"])
        self.assertIn("inference-only", generic_gguf["error"])

    def test_training_dataset_normalizes_instruction_to_messages(self):
        row = {"instruction": "Explain LoRA", "input": "In one sentence", "output": "LoRA adapts low-rank matrices."}
        norm = td.normalize(row, "instruction")
        self.assertIn("messages", norm)
        self.assertEqual(norm["messages"][0]["role"], "user")
        self.assertIn("In one sentence", norm["messages"][0]["content"])
        self.assertEqual(norm["messages"][1]["role"], "assistant")

    def test_training_workflow_self_test(self):
        pr = subprocess.run(
            [sys.executable, str(SCRIPTS_DIR / "training_workflow.py"), "--self-test"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(pr.returncode, 0, msg=pr.stderr or pr.stdout)


if __name__ == "__main__":
    unittest.main()

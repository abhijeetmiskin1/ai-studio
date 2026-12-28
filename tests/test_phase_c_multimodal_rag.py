#!/usr/bin/env python3
"""Unit tests for Phase C: Multimodal & RAG Modernization."""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import rag
import studio_diagnostics as sd


class TestPhaseCMultimodalRAG(unittest.TestCase):
    def test_rag_ingest_query_status_and_remove_with_mocked_embeddings(self):
        with tempfile.TemporaryDirectory(dir=str(Path.home())) as tmpdir:
            db_file = os.path.join(tmpdir, "test_rag.db")
            doc_file = os.path.join(tmpdir, "notes.txt")
            with open(doc_file, "w", encoding="utf-8") as f:
                f.write("Apple Silicon MLX runs Qwen3 and Gemma 4 locally with unified memory.\n")
                f.write("sqlite-vec accelerates hybrid BM25 and dense vector search inside studio.db.\n")

            orig_db = rag.DB
            try:
                rag.DB = db_file
                with mock.patch.object(rag, "embed", side_effect=lambda texts: [[0.5, 0.5, 0.5, 0.5] for _ in texts]):
                    buf = io.StringIO()
                    with redirect_stdout(buf):
                        rc = rag.cmd_ingest(doc_file, "phase_c_test")
                    self.assertEqual(rc, 0)
                    ing = json.loads(buf.getvalue())
                    self.assertTrue(ing["ok"])
                    self.assertEqual(ing["index_mode"], "hybrid_vector_fts5")
                    self.assertIn(ing["vector_backend"], ("sqlite-vec", "pure-python-cosine"))

                    hits, mode = rag.retrieve("sqlite-vec hybrid search", "phase_c_test", 3, mode="hybrid")
                    self.assertEqual(mode, "hybrid_rrf")
                    self.assertGreaterEqual(len(hits), 1)
                    self.assertIn("sqlite-vec", hits[0]["row"]["text"])

                    sbuf = io.StringIO()
                    with redirect_stdout(sbuf):
                        src = rag.cmd_status()
                    self.assertEqual(src, 0)
                    st = json.loads(sbuf.getvalue())
                    self.assertTrue(st["ok"])
                    self.assertEqual(st["documents"], 1)
                    self.assertGreaterEqual(st["chunks"], 1)

                    rbuf = io.StringIO()
                    with redirect_stdout(rbuf):
                        rrc = rag.cmd_remove(ing["doc_id"])
                    self.assertEqual(rrc, 0)
                    self.assertTrue(json.loads(rbuf.getvalue())["ok"])
            finally:
                rag.DB = orig_db

    def test_studio_diagnostics_schema_1_2_multimodal_rag(self):
        bundle = sd.collect_diagnostics(probe_services=False)
        self.assertEqual(bundle["schema_version"], "1.2")
        mm = bundle["multimodal_rag"]
        self.assertEqual(mm["mflux"]["target_version"], "0.25.0")
        self.assertEqual(mm["mlx_audio"]["target_version"], "0.6.12")
        self.assertTrue(mm["kokoro_mlx"]["torch_free"])
        self.assertIn("sqlite-vec", mm["sqlite_vec"]["install_command"])

    def test_job_worker_syntax_and_kokoro_mlx_preference(self):
        jw = ROOT / "scripts" / "job-worker"
        res = subprocess.run(["bash", "-n", str(jw)], capture_output=True, text=True, timeout=5)
        self.assertEqual(res.returncode, 0, res.stderr)
        text = jw.read_text(encoding="utf-8")
        self.assertIn("kokoro-mlx", text)
        self.assertIn("mlx_audio.tts.generate", text)


if __name__ == "__main__":
    unittest.main()

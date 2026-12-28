#!/usr/bin/env python3
"""Part 5 Intelligence & Diagnostics verification test suite.

Covers:
1. RAG hybrid FTS5 BM25 + dense cosine Reciprocal Rank Fusion (RRF k=60),
   offline BM25 fallback, WAL pragma, and quantitative eval harness (Recall@k, MRR, p50_ms).
2. Inventory-aware & resident-aware intelligent model routing with explainability,
   privacy boundary attribution, manual override precedence, and headroom downgrade.
3. Privacy-redacted self-diagnostics engine (secret scrubbing, DB integrity, 0o600 export).
"""
import contextlib
import importlib
import io
import json
import os
import shutil
import sqlite3
import stat
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "scripts")
if SCRIPTS not in sys.path:
    sys.path.insert(0, SCRIPTS)


class TestPart5RAG(unittest.TestCase):
    def setUp(self):
        # Create test docs inside $HOME (outside protected studio subdirs) so safe_path() permits them
        self.tmp_dir = tempfile.mkdtemp(prefix="aistudio_p5_rag_", dir=os.path.expanduser("~"))
        self.db_path = os.path.join(self.tmp_dir, "rag_test.db")
        os.environ["AI_STUDIO_DB"] = self.db_path
        import rag
        self.rag = importlib.reload(rag)

    def tearDown(self):
        os.environ.pop("AI_STUDIO_DB", None)
        shutil.rmtree(self.tmp_dir, ignore_errors=True)

    def _write_doc(self, name: str, text: str) -> str:
        p = os.path.join(self.tmp_dir, name)
        with open(p, "w", encoding="utf-8") as f:
            f.write(text)
        return p

    def test_offline_ingest_and_bm25_fallback_and_wal(self):
        d1 = self._write_doc("mlx.md", "Apple Silicon MLX unified memory achieves zero-copy tensor sharing on M5 Pro.")
        d2 = self._write_doc("mcp.md", "Model Context Protocol 2026-07-28 requires _meta clientCapabilities on server/discover.")
        d3 = self._write_doc("sql.md", "SQLite WAL mode with synchronous NORMAL eliminates write-lock contention for job queues.")

        with mock.patch.object(self.rag, "embed", side_effect=OSError("Connection refused")):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(self.rag.cmd_ingest(d1, "docs"), 0)
                self.assertEqual(self.rag.cmd_ingest(d2, "docs"), 0)
                self.assertEqual(self.rag.cmd_ingest(d3, "docs"), 0)
            hits, eff_mode = self.rag.retrieve("SQLite WAL synchronous NORMAL", "docs", k=3, mode="hybrid")

        self.assertEqual(eff_mode, "bm25_fallback")
        self.assertGreaterEqual(len(hits), 1)
        self.assertIn("sql.md", hits[0]["row"]["path"])

        c = sqlite3.connect(self.db_path)
        jm = c.execute("PRAGMA journal_mode").fetchone()[0]
        c.close()
        self.assertEqual(jm.lower(), "wal")

    def test_hybrid_rrf_fuses_bm25_and_dense_vectors_and_eval_harness(self):
        d1 = self._write_doc("alpha.txt", "Quantum error correction surface code threshold with stabilizer measurements.")
        d2 = self._write_doc("beta.txt", "Reciprocal Rank Fusion combines BM25 lexical ranking and dense cosine embeddings.")
        d3 = self._write_doc("gamma.txt", "Adaptive idle polling backoff cuts background worker wakeups by eighty five percent.")

        def fake_embed(texts):
            out = []
            for t in texts:
                tl = t.lower()
                v = [
                    1.0 if ("quantum" in tl or "stabilizer" in tl) else 0.05,
                    1.0 if ("fusion" in tl or "bm25" in tl or "hybrid" in tl) else 0.05,
                    1.0 if ("backoff" in tl or "wakeups" in tl or "polling" in tl) else 0.05,
                ]
                out.append(v)
            return out

        with mock.patch.object(self.rag, "embed", side_effect=fake_embed):
            with contextlib.redirect_stdout(io.StringIO()):
                self.rag.cmd_ingest(d1, "eval_col")
                self.rag.cmd_ingest(d2, "eval_col")
                self.rag.cmd_ingest(d3, "eval_col")

            hits, eff_mode = self.rag.retrieve("hybrid BM25 fusion", "eval_col", k=3, mode="hybrid")
            self.assertEqual(eff_mode, "hybrid_rrf")
            self.assertIn("beta.txt", hits[0]["row"]["path"])
            self.assertGreater(hits[0]["score"], 0.0)

            ds_path = os.path.join(self.tmp_dir, "eval_set.json")
            with open(ds_path, "w", encoding="utf-8") as f:
                json.dump([
                    {"query": "stabilizer surface code", "expected_substring": "Quantum error correction"},
                    {"query": "Reciprocal Rank Fusion BM25", "expected_substring": "dense cosine embeddings"},
                    {"query": "adaptive idle polling backoff", "expected_substring": "eighty five percent"},
                ], f)

            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                rc = self.rag.cmd_eval(ds_path, "eval_col", k=3, mode="hybrid")
            self.assertEqual(rc, 0)
            metrics = json.loads(buf.getvalue())
            self.assertEqual(metrics["cases"], 3)
            self.assertEqual(metrics["recall_at_3"], 1.0)
            self.assertEqual(metrics["mrr"], 1.0)
            self.assertGreaterEqual(metrics["p50_ms"], 0.0)


class TestPart5Router(unittest.TestCase):
    def setUp(self):
        import router
        self.router = importlib.reload(router)

    def test_resident_reuse_and_manual_override_and_explainability(self):
        installed = ["lfm3-1.7b", "qwen3.8-9b-distill", "qwen3.8-27b-mlx"]
        # Resident reuse for everyday prompt in balanced mode avoids cold-load latency
        dec = self.router.route(
            "summarize this meeting note",
            admission_mb=16000,
            mode="balanced",
            installed_models=installed,
            resident_models=["lfm3-1.7b"],
            prefer_resident=True,
        )
        self.assertEqual(dec["model"], "lfm3-1.7b")
        self.assertTrue(dec["resident_hit"])
        self.assertEqual(dec["privacy_boundary"], "local_only")
        self.assertIn("explanation", dec)
        self.assertIn("local-only", dec["explanation"])
        self.assertIsInstance(dec.get("candidates_considered"), list)

        # Manual override must strictly supersede resident reuse
        ovr = self.router.route(
            "summarize this meeting note",
            admission_mb=16000,
            mode="balanced",
            override="qwen3.8-27b-mlx",
            installed_models=installed,
            resident_models=["lfm3-1.7b"],
            prefer_resident=True,
        )
        self.assertEqual(ovr["model"], "qwen3.8-27b-mlx")
        self.assertEqual(ovr["reason"], "manual selection")
        self.assertFalse(ovr["resident_hit"])

    def test_headroom_downgrade_and_installed_fallback(self):
        # Deep reasoning chooses qwen3.8-27b-mlx (~18GB), must downgrade to fallback when admission_mb=10000
        dec = self.router.route(
            "write a formal proof of this theorem",
            admission_mb=10000,
            mode="balanced",
            installed_models=["qwen3.8-27b-mlx", "qwen3.8-9b-distill"],
            resident_models=[],
        )
        self.assertEqual(dec["model"], "qwen3.8-9b-distill")
        self.assertTrue(dec["fallback"])
        self.assertEqual(dec["privacy_boundary"], "local_only")


class TestPart5Diagnostics(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        import studio_diagnostics
        self.diag = importlib.reload(studio_diagnostics)

    def tearDown(self):
        self.tmp.cleanup()

    def test_secret_redaction_and_export_0600(self):
        raw = "Failed auth Bearer eyJhbGciOi.secret12345 key=sk-abcdef1234567890 ghp_1234567890abcdef1234 api_token=my_secret_tok password=hunter2"
        clean = self.diag.redact_text(raw)
        for leaked in ("eyJhbGciOi", "sk-abcdef1234567890", "ghp_1234567890abcdef1234", "my_secret_tok", "hunter2"):
            self.assertNotIn(leaked, clean)

        db_dir = os.path.join(self.tmp.name, "registry")
        os.makedirs(db_dir, exist_ok=True)
        dbp = os.path.join(db_dir, "studio.db")
        c = sqlite3.connect(dbp)
        c.execute("PRAGMA journal_mode=WAL")
        c.execute("CREATE TABLE jobs (id TEXT, capability TEXT, model TEXT, state TEXT, updated_at TEXT, error TEXT)")
        c.execute("CREATE TABLE model_leases (id TEXT, state TEXT, expires_at TEXT)")
        c.execute("CREATE TABLE mcp_servers (id TEXT, approved INTEGER)")
        c.execute("INSERT INTO jobs VALUES ('j1','chat','m1','FAILED','2026-12-15T17:00:00Z','Bearer super_secret_token_99999')")
        c.execute("INSERT INTO mcp_servers VALUES ('s1', 1), ('s2', 1)")
        c.commit()
        c.close()

        bundle = self.diag.collect_diagnostics(studio_root=self.tmp.name, db_path=dbp, probe_services=False)
        self.assertIn(bundle["schema_version"], ("1.0", "1.1", "1.2"))
        self.assertTrue(bundle["privacy_redacted"])
        self.assertEqual(bundle["health_status"], "healthy")
        self.assertEqual(bundle["database"]["integrity"], "ok")
        self.assertEqual(bundle["database"]["journal_mode"].lower(), "wal")
        self.assertEqual(bundle["database"]["mcp_governance"]["approved"], 2)
        self.assertNotIn("super_secret_token_99999", json.dumps(bundle))

        out_path = self.diag.export_diagnostics(bundle, studio_root=self.tmp.name)
        self.assertTrue(os.path.isfile(out_path))
        mode = stat.S_IMODE(os.stat(out_path).st_mode)
        self.assertEqual(mode, 0o600)


if __name__ == "__main__":
    unittest.main()

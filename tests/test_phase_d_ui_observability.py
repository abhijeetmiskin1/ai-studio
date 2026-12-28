#!/usr/bin/env python3
"""Unit tests for Phase D: Native UI Smoothness & Observability."""
import os
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import otel_spans
import studio_diagnostics as sd


class TestPhaseDUIObservability(unittest.TestCase):
    def test_otel_phase_spans_record_query_summarize_and_otlp_export(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            db_path = os.path.join(tmpdir, "studio_otel.db")
            c = sqlite3.connect(db_path)
            res = otel_spans.record_phase_spans(
                c,
                job_id="gw_test_01",
                model="qwen3.8-9b-distill",
                runtime="mlx",
                client="claude-code",
                status="COMPLETED",
                started_at="2026-12-28T03:00:00Z",
                ended_at="2026-12-28T03:00:02Z",
                total_ms=2000,
                ttft_ms=180,
                load_ms=420,
                input_tokens=512,
                output_tokens=128,
            )
            c.commit()
            c.close()

            self.assertEqual(res["spans_written"], 4)
            spans = otel_spans.query_recent_spans(db_path=db_path, limit=10)
            self.assertEqual(len(spans), 4)
            phases = {s["phase"] for s in spans}
            self.assertEqual(phases, {"total_request", "model_load", "prefill_ttft", "decode"})

            summary = otel_spans.summarize_spans(db_path=db_path)
            self.assertTrue(summary["ok"])
            self.assertEqual(summary["total_spans"], 4)
            self.assertEqual(summary["phases"]["prefill_ttft"]["p50_ms"], 180)
            self.assertEqual(summary["phases"]["decode"]["p50_ms"], 1820)

            otlp = otel_spans.export_otlp_json(db_path=db_path, limit=10)
            exported_spans = otlp["resourceSpans"][0]["scopeSpans"][0]["spans"]
            self.assertEqual(len(exported_spans), 4)

    def test_diagnostics_and_api_wire_observability(self):
        bundle = sd.collect_diagnostics(probe_services=False)
        self.assertTrue(bundle["observability"]["otel_spans_enabled"])
        self.assertEqual(bundle["observability"]["schema"], "otel-genai-1.0")

        api_src = (ROOT / "scripts" / "studio_api.py").read_text(encoding="utf-8")
        self.assertIn("/api/telemetry/spans", api_src)
        self.assertIn("/api/telemetry/summary", api_src)
        self.assertIn("/api/telemetry/otlp", api_src)

        gw_src = (ROOT / "scripts" / "gateway.py").read_text(encoding="utf-8")
        self.assertIn("otel_spans.record_phase_spans", gw_src)

    def test_native_streaming_markdown_textview_and_chatview_wiring(self):
        sm_path = ROOT / "native" / "AIStudio" / "Sources" / "AIStudio" / "Features" / "StreamingMarkdownTextView.swift"
        self.assertTrue(sm_path.is_file())
        sm_src = sm_path.read_text(encoding="utf-8")
        self.assertIn("@Observable", sm_src)
        self.assertIn("NSTextView", sm_src)
        self.assertIn("text.hasPrefix(coordinator.lastRenderedText)", sm_src)

        chat_src = (ROOT / "native" / "AIStudio" / "Sources" / "AIStudio" / "Features" / "ChatView.swift").read_text(encoding="utf-8")
        self.assertIn("StreamingMarkdownTextView(text: message.content)", chat_src)


if __name__ == "__main__":
    unittest.main()

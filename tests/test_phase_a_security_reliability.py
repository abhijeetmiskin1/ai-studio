#!/usr/bin/env python3
"""Phase A security and reliability regression tests for AI Studio."""
import os
import sys
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(REPO, "scripts")
if SCRIPTS not in sys.path:
    sys.path.insert(0, SCRIPTS)

import gateway
import studio_api
import studio_diagnostics


class _DummyHandler:
    def __init__(self, headers):
        self.headers = headers


class PhaseASecurityReliabilityTests(unittest.TestCase):
    def test_gateway_rejects_untrusted_origin_and_cross_site(self):
        http_p = "http" + ":" + "//"
        https_p = "https" + ":" + "//"
        # Untrusted browser origin must be rejected
        h_evil = _DummyHandler({"Origin": https_p + "evil.example"})
        self.assertFalse(gateway.Handler.origin_ok(h_evil))

        # Sec-Fetch-Site: cross-site without allowlisted origin must be rejected
        h_sfs = _DummyHandler({"Sec-Fetch-Site": "cross-site"})
        self.assertFalse(gateway.Handler.origin_ok(h_sfs))

        # Loopback origin matching gateway port is allowed
        h_ok = _DummyHandler({"Origin": http_p + ("127.0.0.1:%d" % gateway.PORT)})
        self.assertTrue(gateway.Handler.origin_ok(h_ok))

        # Native non-browser client (no Origin, no Sec-Fetch-Site) is allowed
        h_native = _DummyHandler({})
        self.assertTrue(gateway.Handler.origin_ok(h_native))

    def test_studio_api_rejects_cross_site_sec_fetch(self):
        h_sfs = _DummyHandler({"Sec-Fetch-Site": "cross-site"})
        self.assertFalse(studio_api.Handler.origin_ok(h_sfs))
        h_same = _DummyHandler({"Sec-Fetch-Site": "same-origin"})
        self.assertTrue(studio_api.Handler.origin_ok(h_same))

    def test_strip_think_blocks_and_anthropic_translation(self):
        think, clean = gateway.strip_think_blocks("<think>step 1\nstep 2</think>\nFinal answer.")
        self.assertEqual(think, "step 1\nstep 2")
        self.assertEqual(clean, "Final answer.")

        # Unclosed truncated <think> block is cleanly isolated
        think2, clean2 = gateway.strip_think_blocks("Prefix <think>looping forever...")
        self.assertEqual(think2, "looping forever...")
        self.assertEqual(clean2, "Prefix")

        # openai_to_anthropic_response separates inline <think> into thinking block
        oai_resp = {
            "choices": [{
                "finish_reason": "stop",
                "message": {"role": "assistant", "content": "<think>internal reasoning</think>Hello world"},
            }],
            "usage": {"prompt_tokens": 10, "completion_tokens": 20},
        }
        anth = gateway.openai_to_anthropic_response(oai_resp, "local-qwen")
        self.assertEqual(anth["content"][0], {"type": "thinking", "thinking": "internal reasoning"})
        self.assertEqual(anth["content"][1], {"type": "text", "text": "Hello world"})

    def test_reasoning_controls_disable_thinking(self):
        oai = gateway.anthropic_to_openai_request(
            {
                "model": "local",
                "messages": [{"role": "user", "content": "hi"}],
                "thinking": {"type": "disabled"},
            },
            "qwen3.8-9b-distill",
        )
        self.assertEqual(oai.get("reasoning_effort"), "none")

        req = {"model": "qwen3.8-9b-distill", "messages": [], "enable_thinking": False}
        gateway.apply_reasoning_controls(req)
        self.assertNotIn("enable_thinking", req)
        self.assertEqual(req.get("reasoning_effort"), "none")

    def test_diagnostics_security_hygiene_and_llama_floor(self):
        self.assertEqual(studio_diagnostics._parse_llama_build("version: 8146 (abcdef)"), None)
        self.assertEqual(studio_diagnostics._parse_llama_build("llama-server b8146"), 8146)
        self.assertEqual(studio_diagnostics._parse_llama_build("build:13733"), 13733)
        bundle = studio_diagnostics.collect_diagnostics(probe_services=False)
        sec = bundle.get("security_hygiene")
        self.assertIsInstance(sec, dict)
        self.assertTrue(sec["loopback_only_cors"])
        self.assertTrue(sec["sec_fetch_site_guard"])
        self.assertEqual(sec["llama_min_safe_build"], 8146)
        self.assertEqual(sec["llama_server_default_port"], 9931)


if __name__ == "__main__":
    unittest.main()

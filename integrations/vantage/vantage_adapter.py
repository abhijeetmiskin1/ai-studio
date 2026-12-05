#!/usr/bin/env python3
"""Vantage integration adapter for Local AI Studio.

A thin, dependency-free client of the studio API. Import it or copy it into a
Vantage integration module; it performs no privileged action itself. Every
generative call only *queues* a job and returns its id, so Vantage keeps its own
approval and verification boundaries.

Usage:
    from vantage_adapter import StudioClient
    s = StudioClient()
    job = s.generate_image("a robot on a bench", 512, 512)
    s.wait(job["id"])
    print(s.job(job["id"])["output_path"])
"""
import http.client
import json
import time

HOST = "127.0.0.1"
PORT = 17801
TOKEN_FILE = "/Users/abhijeetmiskin/AI-Studio/config/api_token"


class StudioError(RuntimeError):
    pass


class StudioClient:
    def __init__(self, token=None, timeout=30):
        self.timeout = timeout
        self._token = token or self._read_token()

    @staticmethod
    def _read_token():
        try:
            with open(TOKEN_FILE, "r", encoding="utf-8") as f:
                return f.read().strip()
        except Exception:
            return ""

    def _call(self, method, path, body=None):
        conn = http.client.HTTPConnection(HOST, PORT, timeout=self.timeout)
        headers = {"Authorization": "Bearer " + self._token}
        payload = None
        if body is not None:
            payload = json.dumps(body)
            headers["Content-Type"] = "application/json"
            headers["X-Studio-Request"] = "1"
        conn.request(method, path, body=payload, headers=headers)
        resp = conn.getresponse()
        raw = resp.read()
        conn.close()
        try:
            data = json.loads(raw)
        except Exception:
            raise StudioError("invalid response from studio API")
        if not data.get("ok", False):
            raise StudioError(data.get("error", "studio error"))
        return data

    # ------------------------------------------------------------ discovery
    def status(self):
        return self._call("GET", "/api/status")["status"]

    def capabilities(self):
        return self._call("GET", "/api/capabilities")

    def models(self):
        return self._call("GET", "/api/models")["models"]

    # ------------------------------------------------------------ jobs
    def submit(self, capability, model="", payload=None):
        return self._call("POST", "/api/jobs",
                          {"capability": capability, "model": model,
                           "payload": payload or {}})

    def job(self, job_id):
        return self._call("GET", "/api/jobs/" + job_id)["job"]

    def cancel(self, job_id):
        return self._call("POST", "/api/jobs/%s/cancel" % job_id, {})

    def wait(self, job_id, timeout=1800, interval=2):
        end = time.time() + timeout
        while time.time() < end:
            j = self.job(job_id)
            if j["state"] in ("COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"):
                return j
            time.sleep(interval)
        raise StudioError("job timeout")

    # ------------------------------------------------------------ capabilities
    def calculate(self, expr=None, **request):
        """Exact deterministic computation. Returns the verified result."""
        if expr is not None and "op" not in request:
            request = {"op": "eval", "expr": expr}
        return self._call("POST", "/api/calc", request)

    def chat(self, messages, model="qwen3.8-9b-distill", max_tokens=512):
        return self.submit("chat", model,
                           {"messages": messages, "max_tokens": max_tokens,
                            "reasoning_effort": "none"})

    def generate_image(self, prompt, width=512, height=512, steps=8, seed=42):
        return self.submit("image", "z-image-turbo",
                           {"prompt": prompt, "width": width, "height": height,
                            "steps": steps, "seed": seed})

    def edit_image(self, image_path, prompt, steps=8, seed=42):
        return self.submit("image_edit", "flux2-klein-4b",
                           {"image": image_path, "prompt": prompt,
                            "steps": steps, "seed": seed})

    def speak(self, text, voice="serena", lang_code="en"):
        return self.submit("tts", "qwen3-tts",
                           {"text": text, "voice": voice, "lang_code": lang_code})

    def transcribe(self, audio_path, language="en"):
        return self.submit("stt", "whisper",
                           {"audio": audio_path, "language": language})

    def ingest(self, path, collection="default"):
        return self.submit("rag_ingest", "", {"path": path, "collection": collection})

    def search(self, query, collection="default", k=5):
        return self.submit("rag_query", "", {"query": query,
                                            "collection": collection, "k": k})

    def load_model(self, model, context=8192):
        return self.submit("model_load", model,
                           {"context": context, "parallel": 1, "ttl": 600})

    def unload_models(self):
        return self.submit("model_unload", "", {})

    # ------------------------------------------------------------ receipts
    def receipt(self, job_id):
        j = self.job(job_id)
        path = j.get("receipt_file")
        if not path:
            return None
        try:
            with open(path, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return None

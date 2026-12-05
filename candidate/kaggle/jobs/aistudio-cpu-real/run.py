import json, os, platform
from pathlib import Path
job = "aistudio-cpu-real"; challenge = "real-cpu-challenge-2026-12-03"
result = {"ok": True, "job_id": job, "challenge": challenge,
          "os": platform.system(), "machine": platform.machine(),
          "cpu_count": os.cpu_count(), "workload": "cpu_smoke"}
Path("/kaggle/working").mkdir(parents=True, exist_ok=True)
Path("/kaggle/working/result.json").write_text(json.dumps(result, indent=2))

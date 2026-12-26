import json, os, platform
from pathlib import Path
job = "aistudio-411abc01-e62"; challenge = "FE31F46E-7EB6-4573-AEAD-1D61E7712E8B"
result = {"ok": True, "job_id": job, "challenge": challenge,
          "os": platform.system(), "machine": platform.machine(),
          "cpu_count": os.cpu_count(), "workload": "cpu_smoke"}
Path("/kaggle/working").mkdir(parents=True, exist_ok=True)
Path("/kaggle/working/result.json").write_text(json.dumps(result, indent=2))
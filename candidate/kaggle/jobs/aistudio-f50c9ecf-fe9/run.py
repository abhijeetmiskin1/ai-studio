import json, os, platform
from pathlib import Path
job = "aistudio-f50c9ecf-fe9"; challenge = "00637292-66DF-4203-80DF-25FB922FDB54"
result = {"ok": True, "job_id": job, "challenge": challenge,
          "os": platform.system(), "machine": platform.machine(),
          "cpu_count": os.cpu_count(), "workload": "cpu_smoke"}
Path("/kaggle/working").mkdir(parents=True, exist_ok=True)
Path("/kaggle/working/result.json").write_text(json.dumps(result, indent=2))
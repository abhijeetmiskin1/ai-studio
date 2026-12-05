import json, time, platform
from pathlib import Path
import torch
job = "aistudiogpureal2"; challenge = "c8291fe277a7a2005ff55d8e5fe5ad60"; schema = "ai-studio.gpu-smoke/1"
assert torch.cuda.is_available(), "CUDA unavailable"
devices = []
for i in range(torch.cuda.device_count()):
    device = torch.device(f"cuda:{i}")
    props = torch.cuda.get_device_properties(i)
    a = torch.ones((256, 256), device=device)
    b = torch.ones((256, 256), device=device)
    torch.cuda.synchronize(device)
    start = time.perf_counter()
    c = a @ b
    torch.cuda.synchronize(device)
    elapsed = time.perf_counter() - start
    assert c.is_cuda
    assert torch.all(c == 256).item()
    devices.append({"index": i, "name": props.name, "vram_bytes": props.total_memory,
                    "compute_capability": [props.major, props.minor],
                    "allocated_bytes": torch.cuda.memory_allocated(device),
                    "execution_seconds": elapsed, "numerical_verification": True})
result = {"ok": True, "schema": schema, "job_id": job, "challenge": challenge,
          "cuda": True, "device_count": len(devices), "devices": devices,
          "torch_version": torch.__version__, "cuda_version": torch.version.cuda,
          "platform": platform.platform()}
out = Path("/kaggle/working"); out.mkdir(parents=True, exist_ok=True)
(out / "result.json").write_text(json.dumps(result, indent=2))

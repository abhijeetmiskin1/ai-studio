#!/usr/bin/env python3
"""AI Studio remote doctor (Directive 02 / Worker B).

Read-only environment probe. No subprocesses, no installs, no network.

Prints one JSON report covering: OS/Python, CPU, RAM, persistent mount,
storage, GPU toolchain presence (nvidia-smi / rocm-smi), optional package
availability, and CUDA runtime visibility where a torch install exists.
"""
import importlib.util
import json
import os
import platform
import shutil
import sys

WORKSPACE_ROOT = "/mnt/workspace"
PERSISTENT_MOUNT = os.path.join(WORKSPACE_ROOT, "ai-studio")
PROBE_PACKAGES = ("numpy", "torch", "tensorflow", "jax", "pandas", "PIL")


def _memory_bytes():
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("MemTotal:"):
                    return int(line.split()[1]) * 1024
    except Exception:
        pass
    try:
        return os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
    except Exception:
        return None


def _storage(path):
    try:
        st = os.statvfs(path)
        return {
            "path": path,
            "free_bytes": st.f_bavail * st.f_frsize,
            "total_bytes": st.f_blocks * st.f_frsize,
        }
    except Exception:
        return None


def _packages():
    out = {}
    for name in PROBE_PACKAGES:
        try:
            out[name] = importlib.util.find_spec(name) is not None
        except Exception:
            out[name] = False
    return out


def _cuda_runtime():
    """Best-effort CUDA visibility via torch, without importing it if absent."""
    info = {"torch_installed": False, "cuda_available": False, "device_count": 0}
    try:
        if importlib.util.find_spec("torch") is None:
            return info
    except Exception:
        return info
    info["torch_installed"] = True
    try:
        import torch

        info["torch_version"] = torch.__version__
        info["cuda_available"] = bool(torch.cuda.is_available())
        info["device_count"] = int(torch.cuda.device_count()) if info["cuda_available"] else 0
    except Exception as exc:  # pragma: no cover - hardware dependent
        info["error"] = str(exc)
    return info


def main():
    mount = PERSISTENT_MOUNT if os.path.isdir(WORKSPACE_ROOT) else None
    gpu = {
        "nvidia_smi": bool(shutil.which("nvidia-smi")),
        "rocm_smi": bool(shutil.which("rocm-smi")),
    }
    gpu["vendor"] = "nvidia" if gpu["nvidia_smi"] else ("amd" if gpu["rocm_smi"] else "unknown")

    report = {
        "ok": True,
        "os": platform.system(),
        "os_release": platform.release(),
        "machine": platform.machine(),
        "python": sys.version.split()[0],
        "cpu_count": os.cpu_count(),
        "memory_bytes": _memory_bytes(),
        "persistent_mount": mount,
        "storage": _storage(mount or "."),
        "gpu": gpu,
        "cuda_runtime": _cuda_runtime(),
        "packages": _packages(),
        "runtimes": {
            "python3": bool(shutil.which("python3")),
            "vllm": bool(shutil.which("vllm")),
            "llama_server": bool(shutil.which("llama-server")),
        },
    }
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
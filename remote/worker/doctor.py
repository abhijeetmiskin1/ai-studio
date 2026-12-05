#!/usr/bin/env python3
"""Portable AI Studio remote doctor. Read-only; no subprocesses or installs."""
import json, os, platform, shutil, sys

def main():
    gpu = {"vendor": "unknown", "nvidia_smi": bool(shutil.which("nvidia-smi")),
           "rocm_smi": bool(shutil.which("rocm-smi"))}
    if gpu["nvidia_smi"]:
        gpu["vendor"] = "nvidia"
    elif gpu["rocm_smi"]:
        gpu["vendor"] = "amd"
    mem = None
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    mem = int(line.split()[1]) * 1024
                    break
    except Exception:
        pass
    if mem is None:
        try:
            mem = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
        except Exception:
            mem = None
    storage = None
    try:
        st = os.statvfs("/mnt/workspace" if os.path.isdir("/mnt/workspace") else ".")
        storage = {"free_bytes": st.f_bavail * st.f_frsize, "total_bytes": st.f_blocks * st.f_frsize}
    except Exception:
        pass
    report = {"ok": True, "os": platform.system(), "os_release": platform.release(),
              "machine": platform.machine(), "python": sys.version.split()[0],
              "cpu_count": os.cpu_count(), "memory_bytes": mem, "gpu": gpu,
              "storage": storage, "persistent_mount": "/mnt/workspace" if os.path.isdir("/mnt/workspace") else None,
              "runtimes": {"vllm": bool(shutil.which("vllm")), "llama_server": bool(shutil.which("llama-server")),
                           "python3": bool(shutil.which("python3"))}}
    print(json.dumps(report, indent=2))
    return 0

if __name__ == "__main__":
    sys.exit(main())
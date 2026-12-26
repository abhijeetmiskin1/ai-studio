#!/usr/bin/env python3
"""AI Studio remote worker (Directive 02 / Worker B).

Typed jobs only. No shell, no network, no arbitrary code, no model downloads.

Reads exactly one JSON job object from stdin and writes exactly one JSON result
object to stdout. The job object has the shape:

    {"capability": "<name>", "payload": {...}}

Capabilities:
    resource_discovery  CPU/RAM/OS/Python facts, persistent mount, package probe
    dataset             deterministic text transforms (no I/O)
    evaluation          equality / numeric comparison of two values
    gpu_smoke           CUDA availability, device identity, VRAM, a deterministic
                        tensor op, CPU-vs-GPU comparison, peak memory, manifest

gpu_smoke never downloads models and never touches the network. When no CUDA
device is present it reports available=false and still returns a CPU baseline so
the caller can verify the harness end to end.
"""
import json
import os
import platform
import sys

CAPABILITIES = ("resource_discovery", "dataset", "evaluation", "gpu_smoke")
WORKER_VERSION = "1.3.0"
PROTOCOL_VERSION = "ai-studio.remote/1"

# Persistent mount contract: only used when the workspace root actually exists.
WORKSPACE_ROOT = "/mnt/workspace"
PERSISTENT_MOUNT = os.path.join(WORKSPACE_ROOT, "ai-studio")


def _persistent_mount():
    """Return the persistent mount path iff the workspace root exists."""
    if os.path.isdir(WORKSPACE_ROOT):
        return PERSISTENT_MOUNT
    return None


def _memory_bytes():
    """Best-effort total physical memory in bytes (Linux, then portable)."""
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


def _package_probe(names):
    """Report which optional packages import, without importing heavy ones twice."""
    import importlib.util

    found = {}
    for name in names:
        try:
            found[name] = importlib.util.find_spec(name) is not None
        except Exception:
            found[name] = False
    return found


# --------------------------------------------------------------------------- #
# resource_discovery
# --------------------------------------------------------------------------- #
def resource_discovery(payload):
    packages = payload.get("packages") or [
        "numpy",
        "torch",
        "tensorflow",
        "jax",
        "pandas",
        "PIL",
    ]
    if not isinstance(packages, list):
        packages = [str(packages)]
    return {
        "ok": True,
        "os": platform.system(),
        "os_release": platform.release(),
        "machine": platform.machine(),
        "python": sys.version.split()[0],
        "cpu_count": os.cpu_count(),
        "memory_bytes": _memory_bytes(),
        "persistent_mount": _persistent_mount(),
        "packages": _package_probe([str(p) for p in packages]),
    }


# --------------------------------------------------------------------------- #
# dataset
# --------------------------------------------------------------------------- #
def dataset(payload):
    text = payload.get("text")
    if text is None:
        text = ""
    if not isinstance(text, str):
        text = str(text)
    op = str(payload.get("operation") or "wordcount")
    if op == "upper":
        result = text.upper()
    elif op == "lower":
        result = text.lower()
    elif op == "reverse":
        result = text[::-1]
    elif op == "length":
        result = len(text)
    else:  # wordcount
        result = len(text.split())
    return {"ok": True, "operation": op, "result": result}


# --------------------------------------------------------------------------- #
# evaluation
# --------------------------------------------------------------------------- #
def evaluation(payload):
    if "expected" not in payload or "actual" not in payload:
        return {"ok": False, "error": "expected and actual are required"}
    expected = payload.get("expected")
    actual = payload.get("actual")
    return {"ok": actual == expected, "expected": expected, "actual": actual}


# --------------------------------------------------------------------------- #
# gpu_smoke
# --------------------------------------------------------------------------- #
def _cpu_reference(n):
    """Deterministic CPU tensor op: sum of 0..n-1 computed two ways."""
    total = 0
    for i in range(n):
        total += i
    closed_form = (n * (n - 1)) // 2
    return {"total": total, "closed_form": closed_form, "match": total == closed_form}


def gpu_smoke(payload):
    n = payload.get("n")
    try:
        n = int(n)
    except Exception:
        n = 1_000_000
    if n <= 0:
        n = 1
    n = min(n, 10_000_000)

    manifest = {
        "capability": "gpu_smoke",
        "n": n,
        "persistent_mount": _persistent_mount(),
    }

    # CPU baseline always runs.
    cpu = _cpu_reference(n)
    manifest["cpu"] = cpu

    cuda = {"available": False, "devices": [], "peak_memory_bytes": None}

    torch = None
    try:
        import torch  # noqa: F401  (optional; may be absent)
    except Exception:
        torch = None

    if torch is not None:
        try:
            cuda["available"] = bool(torch.cuda.is_available())
            cuda["torch_version"] = torch.__version__
            cuda["cuda_version"] = getattr(torch.version, "cuda", None)
            if cuda["available"]:
                count = torch.cuda.device_count()
                for idx in range(count):
                    props = torch.cuda.get_device_properties(idx)
                    cuda["devices"].append(
                        {
                            "index": idx,
                            "name": props.name,
                            "total_memory_bytes": int(props.total_memory),
                            "major": props.major,
                            "minor": props.minor,
                        }
                    )
                # Deterministic tensor op on GPU: sum 0..n-1 via torch.arange.
                torch.cuda.reset_peak_memory_stats()
                t = torch.arange(n, dtype=torch.int64, device="cuda")
                gpu_total = int(t.sum().item())
                cuda["gpu_total"] = gpu_total
                cuda["gpu_matches_cpu"] = gpu_total == cpu["total"]
                cuda["peak_memory_bytes"] = int(torch.cuda.max_memory_allocated())
                del t
                torch.cuda.empty_cache()
        except Exception as exc:  # pragma: no cover - hardware dependent
            cuda["error"] = str(exc)

    manifest["cuda"] = cuda
    manifest["ok"] = True
    if cuda["available"]:
        manifest["ok"] = bool(cuda.get("gpu_matches_cpu", False))
    return manifest


HANDLERS = {
    "resource_discovery": resource_discovery,
    "dataset": dataset,
    "evaluation": evaluation,
    "gpu_smoke": gpu_smoke,
}


def _fail(error, state="FAILED"):
    print(json.dumps({"ok": False, "state": state, "error": error}))
    return 1


def main():
    raw = sys.stdin.read()
    if not raw.strip():
        return _fail("empty stdin")
    try:
        job = json.loads(raw)
    except Exception:
        return _fail("bad job json")
    if not isinstance(job, dict):
        return _fail("job must be a JSON object")

    cap = str(job.get("capability") or "")
    handler = HANDLERS.get(cap)
    if handler is None:
        return _fail("unsupported capability: %r" % cap)

    payload = job.get("payload")
    if not isinstance(payload, dict):
        payload = {}

    try:
        result = handler(payload)
    except Exception as exc:  # never leak a traceback to stdout
        result = {"ok": False, "error": str(exc)}

    ok = bool(result.get("ok"))
    print(json.dumps({"ok": True, "state": "COMPLETED",
                      "worker_version": WORKER_VERSION,
                      "protocol_version": PROTOCOL_VERSION,
                      "result": result}, indent=2))
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())
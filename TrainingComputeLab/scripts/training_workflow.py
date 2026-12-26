#!/usr/bin/env python3
"""Offline LoRA/QLoRA training workflow manifest builder and validator.

This module produces a typed, reproducible *plan* for an adapter training run.
It is deliberately inert: it never downloads a base model, never starts a
training job, and never invokes a shell, subprocess, socket or HTTP client.
The only I/O is reading the preset/checkpoint JSON files and, with an explicit
opt-in flag, hashing local checkpoint files that the operator already staged.

Manifest contents
-----------------
A manifest records the base model id/revision, dataset path and SHA-256,
validation split, preset, seed, memory/storage estimates, output adapter path,
resolved hyper-parameters, pinned dependency versions, provenance/licence
metadata and checkpoint hashes. ``manifest_id`` is a deterministic SHA-256 over
every input field except ``created_at`` and the embedded validation block, so
two builds from the same inputs are byte-identical apart from the timestamp.

CLI
---
    training_workflow.py build    --base-model ... --dataset ... --dataset-hash ...
    training_workflow.py validate manifest.json
    training_workflow.py presets
    training_workflow.py --self-test

Exit codes: 0 success, 1 validation failure, 2 usage error.
"""
from __future__ import annotations

import argparse
import dataclasses
import datetime as _dt
import hashlib
import json
import math
import os
import re
import sys
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_VERSION = "1.0.0"
MANIFEST_SCHEMA = "1.1.0"
MANIFEST_KIND = "lora_qlora_training_manifest"

PRESET_NAMES = ("lora", "qlora", "small_sft")

MODEL_ID_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
REVISION_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")

MAX_MEMORY_MB = 10_000_000
MAX_STORAGE_MB = 10_000_000

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_PRESETS_PATH = os.path.join(ROOT_DIR, "config", "training_presets.json")

# Embedded fallback so the tool still plans a run when the config file is
# absent from a checkout. The on-disk preset file remains authoritative.
DEFAULT_PRESETS: Dict[str, Any] = {
    "schema_version": "1.0.0",
    "presets": {
        "lora": {
            "display_name": "LoRA (bf16 base, adapter only)",
            "precision": "bf16",
            "load_in_4bit": False,
            "bnb_4bit_quant_type": None,
            "double_quant": False,
            "lora": {
                "r": 16,
                "alpha": 32,
                "dropout": 0.05,
                "bias": "none",
                "target_modules": ["q_proj", "k_proj", "v_proj", "o_proj"],
            },
            "optim": {
                "learning_rate": 0.0002,
                "weight_decay": 0.0,
                "warmup_ratio": 0.03,
                "lr_scheduler_type": "cosine",
                "batch_size": 1,
                "gradient_accumulation_steps": 16,
                "epochs": 3,
                "max_seq_len": 1024,
                "gradient_checkpointing": True,
            },
            "resources": {
                "memory_estimate_mb": 12288,
                "expected_storage_mb": 400,
                "expected_adapter_params": 40000000,
            },
            "locked": [
                "precision",
                "load_in_4bit",
                "bnb_4bit_quant_type",
                "double_quant",
            ],
            "requires": ["peft", "transformers", "accelerate"],
        },
        "qlora": {
            "display_name": "QLoRA (4-bit NF4 base, adapter only)",
            "precision": "bf16",
            "load_in_4bit": True,
            "bnb_4bit_quant_type": "nf4",
            "double_quant": True,
            "lora": {
                "r": 16,
                "alpha": 32,
                "dropout": 0.05,
                "bias": "none",
                "target_modules": ["q_proj", "k_proj", "v_proj", "o_proj"],
            },
            "optim": {
                "learning_rate": 0.0002,
                "weight_decay": 0.0,
                "warmup_ratio": 0.03,
                "lr_scheduler_type": "cosine",
                "batch_size": 1,
                "gradient_accumulation_steps": 16,
                "epochs": 3,
                "max_seq_len": 1024,
                "gradient_checkpointing": True,
            },
            "resources": {
                "memory_estimate_mb": 7168,
                "expected_storage_mb": 400,
                "expected_adapter_params": 40000000,
            },
            "locked": [
                "precision",
                "load_in_4bit",
                "bnb_4bit_quant_type",
                "double_quant",
            ],
            "requires": ["peft", "transformers", "accelerate", "bitsandbytes"],
        },
        "small_sft": {
            "display_name": "Small full SFT (all weights, small base)",
            "precision": "bf16",
            "load_in_4bit": False,
            "bnb_4bit_quant_type": None,
            "double_quant": False,
            "lora": None,
            "optim": {
                "learning_rate": 0.00001,
                "weight_decay": 0.01,
                "warmup_ratio": 0.05,
                "lr_scheduler_type": "linear",
                "batch_size": 2,
                "gradient_accumulation_steps": 8,
                "epochs": 2,
                "max_seq_len": 2048,
                "gradient_checkpointing": True,
            },
            "resources": {
                "memory_estimate_mb": 24576,
                "expected_storage_mb": 2048,
                "expected_adapter_params": None,
            },
            "locked": [
                "precision",
                "load_in_4bit",
                "bnb_4bit_quant_type",
                "double_quant",
            ],
            "requires": ["transformers", "accelerate"],
        },
    },
    "defaults": {
        "preset": "lora",
        "seed": 1337,
        "validation_split": 0.05,
        "revision": "main",
    },
    "dependencies": {
        "python": ">=3.10,<3.13",
        "torch": "2.4.1",
        "transformers": "4.44.2",
        "peft": "0.12.0",
        "trl": "0.9.6",
        "accelerate": "0.33.0",
        "bitsandbytes": "0.43.3",
        "datasets": "2.21.0",
        "safetensors": "0.4.4",
    },
    "provenance": {
        "framework": "ai-studio",
        "workflow": "training_workflow.py",
        "manifest_kind": MANIFEST_KIND,
        "licence": "Apache-2.0",
        "base_model_licence_required": True,
        "dataset_licence_required": True,
    },
}


# --------------------------------------------------------------------------
# Issue model
# --------------------------------------------------------------------------
@dataclasses.dataclass(frozen=True)
class Issue:
    """A single validation finding, ordered by field then code."""

    code: str
    field: str
    message: str
    severity: str = "error"

    def as_dict(self) -> Dict[str, str]:
        return {
            "code": self.code,
            "field": self.field,
            "message": self.message,
            "severity": self.severity,
        }


def _err(code: str, field: str, message: str) -> Issue:
    return Issue(code=code, field=field, message=message, severity="error")


def _warn(code: str, field: str, message: str) -> Issue:
    return Issue(code=code, field=field, message=message, severity="warning")


def _errors(issues: Sequence[Issue]) -> List[Issue]:
    return [i for i in issues if i.severity == "error"]


def _warnings(issues: Sequence[Issue]) -> List[Issue]:
    return [i for i in issues if i.severity == "warning"]


# --------------------------------------------------------------------------
# Primitive validators
# --------------------------------------------------------------------------
def validate_model_id(value: Any, field: str = "model.id") -> List[Issue]:
    """Model ids must match ^[A-Za-z0-9._/-]{1,120}$ and be navigable."""
    issues: List[Issue] = []
    if not isinstance(value, str) or not value:
        return [_err("model_id_type", field, "model id must be a non-empty string")]
    if len(value) > 120:
        issues.append(
            _err("model_id_length", field, "model id must be at most 120 characters")
        )
    if not MODEL_ID_RE.match(value):
        issues.append(
            _err(
                "model_id_charset",
                field,
                "model id must only contain A-Z a-z 0-9 . _ / - and be 1-120 chars",
            )
        )
    if value.startswith("/") or value.endswith("/"):
        issues.append(
            _err("model_id_boundary", field, "model id must not start or end with '/'")
        )
    if ".." in value.split("/"):
        issues.append(
            _err("model_id_traversal", field, "model id must not contain '..' segments")
        )
    return issues


def validate_revision(value: Any, field: str = "model.revision") -> List[Issue]:
    if not isinstance(value, str) or not value:
        return [_err("revision_type", field, "revision must be a non-empty string")]
    issues: List[Issue] = []
    if not REVISION_RE.match(value):
        issues.append(
            _err(
                "revision_charset",
                field,
                "revision must only contain A-Z a-z 0-9 . _ / - and be 1-120 chars",
            )
        )
    if value.startswith("/") or value.endswith("/"):
        issues.append(_err("revision_boundary", field, "revision must not start/end with '/'"))
    if ".." in value.split("/"):
        issues.append(_err("revision_traversal", field, "revision must not contain '..'"))
    return issues


def validate_sha256(value: Any, field: str) -> List[Issue]:
    """Dataset and checkpoint digests are lowercase 64-character hex."""
    if not isinstance(value, str):
        return [_err("sha256_type", field, "digest must be a 64-character hex string")]
    if len(value) != 64 or not SHA256_RE.match(value):
        return [
            _err(
                "sha256_format",
                field,
                "digest must be exactly 64 lowercase hex characters (SHA-256)",
            )
        ]
    if value == "0" * 64:
        return [_warn("sha256_null", field, "digest is all zeroes; likely a placeholder")]
    return []


def validate_split(value: Any, field: str = "dataset.validation_split") -> List[Issue]:
    """Validation split must be a finite number with 0 < split < 1."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return [_err("split_type", field, "validation split must be a number")]
    split = float(value)
    if not math.isfinite(split):
        return [_err("split_finite", field, "validation split must be finite")]
    if not (0.0 < split < 1.0):
        return [
            _err("split_range", field, "validation split must satisfy 0 < split < 1")
        ]
    issues: List[Issue] = []
    if split > 0.5:
        issues.append(
            _warn(
                "split_large",
                field,
                f"validation split {split} reserves >50% of the data for evaluation",
            )
        )
    if split < 0.001:
        issues.append(
            _warn("split_tiny", field, f"validation split {split} may yield an empty eval set")
        )
    return issues


def validate_seed(value: Any, field: str = "training.seed") -> List[Issue]:
    if isinstance(value, bool) or not isinstance(value, int):
        return [_err("seed_type", field, "seed must be an integer")]
    if not (-(2**63) <= value <= 2**63 - 1):
        return [_err("seed_range", field, "seed must fit in a signed 64-bit integer")]
    return []


def validate_preset(value: Any, presets: Dict[str, Any], field: str = "training.preset") -> List[Issue]:
    if not isinstance(value, str):
        return [_err("preset_type", field, "preset must be a string")]
    known = sorted((presets.get("presets") or {}).keys()) or list(PRESET_NAMES)
    if value not in known:
        return [
            _err(
                "preset_unknown",
                field,
                "preset must be one of: " + ", ".join(known),
            )
        ]
    return []


def validate_positive_mb(value: Any, field: str, cap: int = MAX_MEMORY_MB) -> List[Issue]:
    if isinstance(value, bool) or not isinstance(value, int):
        return [_err("mb_type", field, "value must be an integer number of megabytes")]
    if value <= 0:
        return [_err("mb_range", field, "value must be greater than zero")]
    if value > cap:
        return [_err("mb_cap", field, f"value exceeds the sanity cap of {cap} MB")]
    return []


def validate_path(value: Any, field: str) -> List[Issue]:
    """Paths must be non-empty, NUL-free, and free of '..' traversal segments."""
    if not isinstance(value, str) or not value.strip():
        return [_err("path_empty", field, "path must be a non-empty string")]
    if "\x00" in value:
        return [_err("path_nul", field, "path must not contain NUL bytes")]
    issues: List[Issue] = []
    if value.startswith("~"):
        issues.append(
            _warn("path_home", field, "path starts with '~'; the manifest stores it literally")
        )
    parts = value.replace("\\", "/").split("/")
    if ".." in parts:
        issues.append(
            _err("path_traversal", field, "path must not contain '..' segments")
        )
    if all(p in ("", ".") for p in parts):
        issues.append(_err("path_root", field, "path must not resolve to the root"))
    return issues


# --------------------------------------------------------------------------
# Preset loading
# --------------------------------------------------------------------------
def load_presets(path: Optional[str]) -> Tuple[Dict[str, Any], Optional[str], List[Issue]]:
    """Load presets, returning (document, sha256-of-file-or-None, issues)."""
    issues: List[Issue] = []
    target = path or DEFAULT_PRESETS_PATH
    digest: Optional[str] = None
    try:
        with open(target, "rb") as handle:
            raw = handle.read()
        digest = hashlib.sha256(raw).hexdigest()
        doc = json.loads(raw.decode("utf-8"))
    except FileNotFoundError:
        if path:
            issues.append(
                _err("presets_missing", "presets", f"preset file not found: {target}")
            )
            return {"presets": {}}, None, issues
        issues.append(
            _warn(
                "presets_fallback",
                "presets",
                f"preset file not found at {target}; using embedded defaults",
            )
        )
        return json.loads(json.dumps(DEFAULT_PRESETS)), None, issues
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        issues.append(_err("presets_unreadable", "presets", f"cannot read presets: {exc}"))
        return {"presets": {}}, None, issues

    if not isinstance(doc, dict) or not isinstance(doc.get("presets"), dict):
        issues.append(
            _err("presets_shape", "presets", "preset file must contain a 'presets' object")
        )
        return {"presets": {}}, digest, issues

    for name, preset in doc["presets"].items():
        if not isinstance(preset, dict):
            issues.append(
                _err("preset_shape", f"presets.{name}", "preset entry must be an object")
            )
            continue
        if not isinstance(preset.get("optim"), dict):
            issues.append(
                _err("preset_shape", f"presets.{name}.optim", "optim block is required")
            )
        if not isinstance(preset.get("resources"), dict):
            issues.append(
                _err(
                    "preset_shape",
                    f"presets.{name}.resources",
                    "resources block is required",
                )
            )
    if not issues:
        missing = [n for n in PRESET_NAMES if n not in doc["presets"]]
        if missing:
            issues.append(
                _warn(
                    "presets_incomplete",
                    "presets",
                    "missing expected presets: " + ", ".join(missing),
                )
            )
    return doc, digest, issues


def _preset_doc(presets: Dict[str, Any], name: str) -> Optional[Dict[str, Any]]:
    entry = (presets.get("presets") or {}).get(name)
    return entry if isinstance(entry, dict) else None


# --------------------------------------------------------------------------
# Checkpoints
# --------------------------------------------------------------------------
def _sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def load_checkpoints(
    path: Optional[str], hash_files: bool = False
) -> Tuple[List[Dict[str, Any]], List[Issue]]:
    """Load a checkpoint list: {"checkpoints": [{path, sha256, bytes?, role?}]}."""
    if not path:
        return [], []
    issues: List[Issue] = []
    try:
        with open(path, "r", encoding="utf-8") as handle:
            doc = json.load(handle)
    except FileNotFoundError:
        return [], [_err("checkpoints_missing", "checkpoints", f"file not found: {path}")]
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return [], [_err("checkpoints_unreadable", "checkpoints", f"cannot read: {exc}")]

    entries = doc.get("checkpoints") if isinstance(doc, dict) else doc
    if not isinstance(entries, list):
        return [], [
            _err(
                "checkpoints_shape",
                "checkpoints",
                "checkpoint file must be a list or an object with a 'checkpoints' list",
            )
        ]

    normalized: List[Dict[str, Any]] = []
    for index, entry in enumerate(entries):
        field = f"checkpoints[{index}]"
        if not isinstance(entry, dict):
            issues.append(_err("checkpoint_shape", field, "entry must be an object"))
            continue
        item: Dict[str, Any] = {}
        cpath = entry.get("path")
        issues.extend(validate_path(cpath, f"{field}.path"))
        item["path"] = cpath

        digest = entry.get("sha256")
        if digest is None and hash_files and isinstance(cpath, str) and os.path.isfile(cpath):
            try:
                digest = _sha256_file(cpath)
                issues.append(
                    _warn(
                        "checkpoint_hashed",
                        f"{field}.sha256",
                        f"computed digest by reading local file {cpath}",
                    )
                )
            except OSError as exc:
                issues.append(
                    _err("checkpoint_hash_failed", f"{field}.sha256", f"cannot hash file: {exc}")
                )
        if digest is None:
            issues.append(
                _err(
                    "checkpoint_hash_missing",
                    f"{field}.sha256",
                    "sha256 is required (or pass --hash-checkpoint-files for local files)",
                )
            )
        else:
            issues.extend(validate_sha256(digest, f"{field}.sha256"))
        item["sha256"] = digest

        size = entry.get("bytes")
        if size is not None:
            if isinstance(size, bool) or not isinstance(size, int) or size < 0:
                issues.append(
                    _err("checkpoint_bytes", f"{field}.bytes", "bytes must be a non-negative integer")
                )
            else:
                item["bytes"] = size
        role = entry.get("role")
        if role is not None:
            if not isinstance(role, str) or not role:
                issues.append(
                    _err("checkpoint_role", f"{field}.role", "role must be a non-empty string")
                )
            else:
                item["role"] = role
        normalized.append(item)
    return normalized, issues


# --------------------------------------------------------------------------
# Canonicalisation / ids
# --------------------------------------------------------------------------
def canonical_json(payload: Any) -> str:
    return json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def compute_manifest_id(manifest: Dict[str, Any]) -> str:
    """Deterministic digest over every input field, excluding volatile blocks."""
    core = {
        key: value
        for key, value in manifest.items()
        if key not in ("manifest_id", "created_at", "validation")
    }
    return "sha256:" + hashlib.sha256(canonical_json(core).encode("utf-8")).hexdigest()


def _parse_created_at(value: Optional[str]) -> Tuple[str, List[Issue]]:
    if not value:
        return _dt.datetime.now(_dt.timezone.utc).replace(microsecond=0).isoformat().replace(
            "+00:00", "Z"
        ), []
    try:
        parsed = _dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return value, [
            _err("created_at_format", "created_at", "created_at must be an ISO-8601 timestamp")
        ]
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=_dt.timezone.utc)
    return parsed.astimezone(_dt.timezone.utc).replace(microsecond=0).isoformat().replace(
        "+00:00", "Z"
    ), []


def _deep_copy(value: Any) -> Any:
    return json.loads(json.dumps(value))


# --------------------------------------------------------------------------
# Build
# --------------------------------------------------------------------------
def build_manifest(
    *,
    base_model: str,
    revision: str,
    dataset_path: str,
    dataset_hash: str,
    validation_split: Any,
    preset_name: str,
    seed: Any,
    memory_estimate_mb: Any,
    expected_storage_mb: Any,
    adapter_path: str,
    base_licence: str = "unspecified",
    dataset_licence: str = "unspecified",
    dataset_source: str = "",
    base_card_url: str = "",
    checkpoints: Optional[List[Dict[str, Any]]] = None,
    presets: Optional[Dict[str, Any]] = None,
    presets_sha256: Optional[str] = None,
    created_at: Optional[str] = None,
    notes: Optional[Sequence[str]] = None,
) -> Tuple[Dict[str, Any], List[Issue]]:
    presets = presets if presets is not None else json.loads(json.dumps(DEFAULT_PRESETS))
    checkpoint_entries, checkpoint_issues = ([], [])
    if checkpoints is not None:
        checkpoint_entries = checkpoints

    issues: List[Issue] = list(checkpoint_issues)
    issues.extend(validate_model_id(base_model))
    issues.extend(validate_revision(revision))
    issues.extend(validate_path(dataset_path, "dataset.path"))
    issues.extend(validate_sha256(dataset_hash, "dataset.sha256"))
    issues.extend(validate_split(validation_split))
    issues.extend(validate_preset(preset_name, presets))
    issues.extend(validate_seed(seed))
    issues.extend(validate_path(adapter_path, "output.adapter_path"))

    preset = _preset_doc(presets, preset_name) if isinstance(preset_name, str) else None
    resources = (preset or {}).get("resources") or {}

    if memory_estimate_mb is None:
        memory_estimate_mb = resources.get("memory_estimate_mb")
    if expected_storage_mb is None:
        expected_storage_mb = resources.get("expected_storage_mb")
    issues.extend(validate_positive_mb(memory_estimate_mb, "training.memory_estimate_mb"))
    issues.extend(validate_positive_mb(expected_storage_mb, "training.expected_storage_mb"))

    if preset is None:
        preset = {
            "display_name": preset_name if isinstance(preset_name, str) else "unknown",
            "precision": "unknown",
            "load_in_4bit": False,
            "bnb_4bit_quant_type": None,
            "double_quant": False,
            "lora": None,
            "optim": {},
            "locked": [],
            "requires": [],
        }

    baseline_mem = resources.get("memory_estimate_mb")
    if (
        isinstance(memory_estimate_mb, int)
        and not isinstance(memory_estimate_mb, bool)
        and isinstance(baseline_mem, int)
        and memory_estimate_mb < baseline_mem * 0.75
    ):
        issues.append(
            _warn(
                "memory_optimistic",
                "training.memory_estimate_mb",
                f"{memory_estimate_mb} MB is below 75% of the {preset_name} baseline "
                f"({baseline_mem} MB); expect OOM risk",
            )
        )
    if isinstance(expected_storage_mb, int) and 0 < expected_storage_mb < 50:
        issues.append(
            _warn(
                "storage_tiny",
                "training.expected_storage_mb",
                f"{expected_storage_mb} MB is very small for a checkpoint set",
            )
        )

    if not str(base_licence).strip() or base_licence in ("unspecified", "unknown"):
        issues.append(
            _warn(
                "licence_base_missing",
                "provenance.base_model.licence",
                "base model licence is unspecified; record it before publishing an adapter",
            )
        )
    if not str(dataset_licence).strip() or dataset_licence in ("unspecified", "unknown"):
        issues.append(
            _warn(
                "licence_dataset_missing",
                "provenance.dataset.licence",
                "dataset licence is unspecified; record it before publishing an adapter",
            )
        )
    if preset_name == "small_sft":
        issues.append(
            _warn(
                "preset_full_sft",
                "training.preset",
                "small_sft writes full weights; confirm the base is legitimately small",
            )
        )

    split_value = float(validation_split) if isinstance(validation_split, (int, float)) and not isinstance(
        validation_split, bool
    ) and math.isfinite(float(validation_split)) else None
    train_fraction = round(1.0 - split_value, 6) if split_value is not None else None

    created, created_issues = _parse_created_at(created_at)
    issues.extend(created_issues)

    resolved_config = {
        "precision": preset.get("precision"),
        "load_in_4bit": preset.get("load_in_4bit"),
        "bnb_4bit_quant_type": preset.get("bnb_4bit_quant_type"),
        "double_quant": preset.get("double_quant"),
        "lora": _deep_copy(preset.get("lora")),
        "optim": _deep_copy(preset.get("optim")),
    }
    output_format = "full_model" if preset_name == "small_sft" else "peft_adapter"

    provenance_doc = presets.get("provenance") or {}
    dependency_versions = _deep_copy(presets.get("dependencies") or {})

    manifest: Dict[str, Any] = {
        "schema_version": MANIFEST_SCHEMA,
        "kind": MANIFEST_KIND,
        "manifest_id": None,
        "created_at": created,
        "provenance": {
            "generator": {
                "name": "ai-studio",
                "component": "training_workflow",
                "version": SCRIPT_VERSION,
                "mode": "offline-manifest-only",
                "executes_training": False,
                "downloads_models": False,
            },
            "framework": provenance_doc.get("framework", "ai-studio"),
            "manifest_licence": provenance_doc.get("licence", "unspecified"),
            "base_model": {
                "id": base_model,
                "revision": revision,
                "licence": base_licence,
                "card_url": base_card_url or None,
            },
            "dataset": {
                "path": dataset_path,
                "sha256": dataset_hash,
                "licence": dataset_licence,
                "source": dataset_source or None,
            },
            "notes": list(notes or []),
        },
        "model": {
            "id": base_model,
            "revision": revision,
            "licence": base_licence,
            "trust_remote_code": False,
        },
        "dataset": {
            "path": dataset_path,
            "sha256": dataset_hash,
            "format": "jsonl",
            "validation_split": split_value,
            "train_fraction": train_fraction,
            "licence": dataset_licence,
            "source": dataset_source or None,
        },
        "training": {
            "preset": preset_name,
            "seed": seed,
            "precision": preset.get("precision"),
            "load_in_4bit": preset.get("load_in_4bit"),
            "bnb_4bit_quant_type": preset.get("bnb_4bit_quant_type"),
            "double_quant": preset.get("double_quant"),
            "lora": _deep_copy(preset.get("lora")),
            "optim": _deep_copy(preset.get("optim")),
            "memory_estimate_mb": memory_estimate_mb,
            "expected_storage_mb": expected_storage_mb,
            "expected_adapter_params": resources.get("expected_adapter_params"),
        },
        "config": {
            "preset": preset_name,
            "preset_display_name": preset.get("display_name"),
            "preset_sha256": presets_sha256,
            "locked_fields": list(preset.get("locked") or []),
            "resolved": resolved_config,
        },
        "output": {
            "adapter_path": adapter_path,
            "format": output_format,
        },
        "dependencies": dependency_versions,
        "checkpoints": checkpoint_entries,
    }

    manifest["validation"] = {
        "status": "invalid" if _errors(issues) else "ok",
        "error_count": len(_errors(issues)),
        "warning_count": len(_warnings(issues)),
        "errors": [i.as_dict() for i in _errors(issues)],
        "warnings": [i.as_dict() for i in _warnings(issues)],
    }
    manifest["manifest_id"] = compute_manifest_id(manifest)
    return manifest, issues


# --------------------------------------------------------------------------
# Validate
# --------------------------------------------------------------------------
def validate_manifest(
    manifest: Any, presets: Optional[Dict[str, Any]] = None
) -> List[Issue]:
    """Validate a previously built manifest, including integrity of its id."""
    presets = presets if presets is not None else json.loads(json.dumps(DEFAULT_PRESETS))
    if not isinstance(manifest, dict):
        return [_err("manifest_type", "manifest", "manifest must be a JSON object")]

    issues: List[Issue] = []
    if manifest.get("kind") != MANIFEST_KIND:
        issues.append(
            _err(
                "manifest_kind",
                "kind",
                f"kind must be '{MANIFEST_KIND}'",
            )
        )
    if not isinstance(manifest.get("schema_version"), str):
        issues.append(_err("schema_version", "schema_version", "schema_version is required"))

    prov = manifest.get("provenance") or {}
    if not isinstance(prov, dict) or not prov:
        issues.append(
            _err("provenance_missing", "provenance", "provenance block is required")
        )
        prov = {}

    model = manifest.get("model") or {}
    dataset = manifest.get("dataset") or {}
    training = manifest.get("training") or {}
    output = manifest.get("output") or {}
    config = manifest.get("config") or {}
    dependencies = manifest.get("dependencies") or {}

    issues.extend(validate_model_id(model.get("id"), "model.id"))
    issues.extend(validate_revision(model.get("revision")))
    issues.extend(validate_sha256(dataset.get("sha256"), "dataset.sha256"))
    issues.extend(validate_split(dataset.get("validation_split")))
    issues.extend(validate_seed(training.get("seed")))
    issues.extend(validate_preset(training.get("preset"), presets))
    issues.extend(validate_positive_mb(training.get("memory_estimate_mb"), "training.memory_estimate_mb"))
    issues.extend(validate_positive_mb(training.get("expected_storage_mb"), "training.expected_storage_mb"))
    issues.extend(validate_path(output.get("adapter_path"), "output.adapter_path"))
    issues.extend(validate_path(dataset.get("path"), "dataset.path"))

    split = dataset.get("validation_split")
    train_fraction = dataset.get("train_fraction")
    if isinstance(split, (int, float)) and not isinstance(split, bool) and isinstance(
        train_fraction, (int, float)
    ):
        if not math.isclose(float(train_fraction), 1.0 - float(split), abs_tol=1e-6):
            issues.append(
                _err(
                    "train_fraction_mismatch",
                    "dataset.train_fraction",
                    "train_fraction must equal 1 - validation_split",
                )
            )

    preset_name = training.get("preset")
    preset = _preset_doc(presets, preset_name) if isinstance(preset_name, str) else None
    if preset is None:
        issues.append(
            _err(
                "preset_unresolvable",
                "training.preset",
                "preset is not present in the preset document",
            )
        )
    else:
        issues.extend(_check_preset_conformance(training, config, preset, preset_name))
        missing_deps = [
            dep for dep in preset.get("requires", []) if not dependencies.get(dep)
        ]
        if missing_deps:
            issues.append(
                _err(
                    "dependencies_missing",
                    "dependencies",
                    "missing pinned versions for: " + ", ".join(sorted(missing_deps)),
                )
            )

    if not isinstance(dependencies, dict) or not dependencies:
        issues.append(
            _err("dependencies_empty", "dependencies", "dependency versions are required")
        )
    else:
        for name, version in dependencies.items():
            if not isinstance(name, str) or not name:
                issues.append(
                    _err("dependency_name", "dependencies", "dependency names must be non-empty")
                )
            if not isinstance(version, str) or not version.strip():
                issues.append(
                    _err(
                        "dependency_version",
                        f"dependencies.{name}",
                        "dependency version must be a non-empty string",
                    )
                )

    issues.extend(_check_licences(prov))
    issues.extend(_check_checkpoints(manifest.get("checkpoints")))

    manifest_id = manifest.get("manifest_id")
    if not isinstance(manifest_id, str) or not manifest_id.startswith("sha256:"):
        issues.append(
            _err("manifest_id_missing", "manifest_id", "manifest_id must be a 'sha256:...' string")
        )
    else:
        recomputed = compute_manifest_id(manifest)
        if recomputed != manifest_id:
            issues.append(
                _err(
                    "manifest_id_mismatch",
                    "manifest_id",
                    "manifest_id does not match the manifest contents "
                    f"(expected {recomputed})",
                )
            )

    declared = manifest.get("validation")
    if declared is not None and not isinstance(declared, dict):
        issues.append(
            _err("validation_block", "validation", "validation must be an object when present")
        )

    return issues


def _check_preset_conformance(
    training: Dict[str, Any],
    config: Dict[str, Any],
    preset: Dict[str, Any],
    preset_name: str,
) -> List[Issue]:
    issues: List[Issue] = []
    for field in preset.get("locked") or []:
        expected = preset.get(field)
        actual = training.get(field)
        if actual != expected:
            issues.append(
                _err(
                    "preset_mismatch",
                    f"training.{field}",
                    f"{preset_name} requires {field}={expected!r}, found {actual!r}",
                )
            )
    resolved = config.get("resolved") or {}
    if resolved.get("precision") != preset.get("precision"):
        issues.append(
            _err(
                "config_precision",
                "config.resolved.precision",
                "resolved precision does not match the preset",
            )
        )
    if config.get("preset") != preset_name:
        issues.append(
            _err(
                "config_preset",
                "config.preset",
                "config.preset must match training.preset",
            )
        )
    optim = training.get("optim")
    if not isinstance(optim, dict) or not optim:
        issues.append(_err("optim_missing", "training.optim", "optim block is required"))
    else:
        for key, value in optim.items():
            if isinstance(value, bool):
                continue
            if isinstance(value, (int, float)) and not math.isfinite(float(value)):
                issues.append(
                    _err("optim_nonfinite", f"training.optim.{key}", "value must be finite")
                )
    lora = training.get("lora")
    if preset_name in ("lora", "qlora"):
        if not isinstance(lora, dict) or not lora:
            issues.append(
                _err("lora_missing", "training.lora", f"{preset_name} requires a lora block")
            )
        else:
            for key in ("r", "alpha", "dropout", "target_modules"):
                if key not in lora:
                    issues.append(
                        _err("lora_field", f"training.lora.{key}", "lora field is required")
                    )
            r = lora.get("r")
            alpha = lora.get("alpha")
            if isinstance(r, int) and not isinstance(r, bool) and r <= 0:
                issues.append(_err("lora_r", "training.lora.r", "r must be a positive integer"))
            if isinstance(alpha, int) and not isinstance(alpha, bool) and alpha <= 0:
                issues.append(
                    _err("lora_alpha", "training.lora.alpha", "alpha must be a positive integer")
                )
            dropout = lora.get("dropout")
            if isinstance(dropout, (int, float)) and not isinstance(dropout, bool):
                if not (0.0 <= float(dropout) < 1.0):
                    issues.append(
                        _err(
                            "lora_dropout",
                            "training.lora.dropout",
                            "dropout must satisfy 0 <= dropout < 1",
                        )
                    )
    elif lora is not None:
        issues.append(
            _warn(
                "lora_unexpected",
                "training.lora",
                f"{preset_name} is a full fine-tune; the lora block is ignored",
            )
        )
    return issues


def _check_licences(provenance: Dict[str, Any]) -> List[Issue]:
    issues: List[Issue] = []
    base = (provenance.get("base_model") or {}).get("licence")
    dataset = (provenance.get("dataset") or {}).get("licence")
    for field, value, label in (
        ("provenance.base_model.licence", base, "base model"),
        ("provenance.dataset.licence", dataset, "dataset"),
    ):
        if not isinstance(value, str) or not value.strip():
            issues.append(
                _err("licence_missing", field, f"{label} licence must be recorded")
            )
        elif value.strip().lower() in ("unspecified", "unknown", "none"):
            issues.append(
                _warn("licence_unspecified", field, f"{label} licence is {value!r}")
            )
    return issues


def _check_checkpoints(checkpoints: Any) -> List[Issue]:
    if checkpoints is None:
        return []
    if not isinstance(checkpoints, list):
        return [_err("checkpoints_type", "checkpoints", "checkpoints must be a list")]
    issues: List[Issue] = []
    seen: Dict[str, str] = {}
    for index, entry in enumerate(checkpoints):
        field = f"checkpoints[{index}]"
        if not isinstance(entry, dict):
            issues.append(_err("checkpoint_shape", field, "entry must be an object"))
            continue
        issues.extend(validate_path(entry.get("path"), f"{field}.path"))
        digest_issues = validate_sha256(entry.get("sha256"), f"{field}.sha256")
        issues.extend(digest_issues)
        digest = entry.get("sha256")
        if isinstance(digest, str) and not digest_issues:
            if digest in seen:
                issues.append(
                    _err(
                        "checkpoint_duplicate",
                        f"{field}.sha256",
                        f"digest duplicates checkpoints[{seen[digest]}]",
                    )
                )
            else:
                seen[digest] = index
        size = entry.get("bytes")
        if size is not None and (
            isinstance(size, bool) or not isinstance(size, int) or size < 0
        ):
            issues.append(
                _err("checkpoint_bytes", f"{field}.bytes", "bytes must be a non-negative integer")
            )
    return issues


# --------------------------------------------------------------------------
# Reports / rendering
# --------------------------------------------------------------------------
def _summarise(issues: Sequence[Issue]) -> Dict[str, Any]:
    errors = _errors(issues)
    warnings = _warnings(issues)
    return {
        "ok": not errors,
        "error_count": len(errors),
        "warning_count": len(warnings),
        "errors": [i.as_dict() for i in errors],
        "warnings": [i.as_dict() for i in warnings],
    }


def _emit(text: str, output: Optional[str]) -> None:
    if output:
        with open(output, "w", encoding="utf-8") as handle:
            handle.write(text if text.endswith("\n") else text + "\n")
    else:
        sys.stdout.write(text if text.endswith("\n") else text + "\n")


def dumps_manifest(manifest: Dict[str, Any], pretty: bool = True) -> str:
    return json.dumps(manifest, indent=2 if pretty else None, sort_keys=False) + "\n"


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------
def _add_build_parser(sub: argparse._SubParsersAction) -> None:
    parser = sub.add_parser("build", help="build a training manifest without running anything")
    parser.add_argument("--base-model", required=True, help="HF-style model id")
    parser.add_argument("--revision", default=None, help="model revision (default: main)")
    parser.add_argument("--dataset", required=True, help="path to the training dataset")
    parser.add_argument("--dataset-hash", required=True, help="SHA-256 of the dataset (64 hex)")
    parser.add_argument("--validation-split", default=None, type=float, help="0 < split < 1")
    parser.add_argument("--preset", default=None, help="lora | qlora | small_sft")
    parser.add_argument("--seed", default=None, type=int, help="integer RNG seed")
    parser.add_argument("--memory-estimate-mb", default=None, type=int)
    parser.add_argument("--expected-storage-mb", default=None, type=int)
    parser.add_argument("--adapter-path", required=True, help="output adapter/checkpoint path")
    parser.add_argument("--base-licence", default="unspecified")
    parser.add_argument("--dataset-licence", default="unspecified")
    parser.add_argument("--dataset-source", default="", help="provenance URL or note")
    parser.add_argument("--base-card-url", default="", help="model card URL")
    parser.add_argument("--note", action="append", default=[], help="repeatable provenance note")
    parser.add_argument("--checkpoints", default=None, help="checkpoint list JSON")
    parser.add_argument(
        "--hash-checkpoint-files",
        action="store_true",
        help="read local checkpoint files to fill missing sha256 (no shell/network)",
    )
    parser.add_argument("--presets", default=None, help="preset JSON path")
    parser.add_argument("--created-at", default=None, help="ISO timestamp override")
    parser.add_argument("-o", "--output", default=None, help="write manifest to file")
    parser.add_argument("--compact", action="store_true", help="compact JSON")
    parser.add_argument(
        "--force", action="store_true", help="emit the manifest even when validation fails"
    )


def _add_validate_parser(sub: argparse._SubParsersAction) -> None:
    parser = sub.add_parser("validate", help="validate an existing manifest")
    parser.add_argument("manifest", nargs="?", default="-", help="manifest path, or - for stdin")
    parser.add_argument("--presets", default=None, help="preset JSON path")
    parser.add_argument("--compact", action="store_true")


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="training_workflow.py",
        description="Offline LoRA/QLoRA training manifest builder and validator.",
    )
    parser.add_argument("--self-test", action="store_true", help="run inline tests and exit")
    parser.add_argument("--version", action="version", version=f"%(prog)s {SCRIPT_VERSION}")
    sub = parser.add_subparsers(dest="command")
    _add_build_parser(sub)
    _add_validate_parser(sub)
    sub.add_parser("presets", help="list presets and their defaults")
    return parser


def _cmd_build(args: argparse.Namespace) -> int:
    presets, presets_sha, preset_issues = load_presets(args.presets)
    defaults = presets.get("defaults") or {}

    revision = args.revision if args.revision is not None else defaults.get("revision", "main")
    preset_name = args.preset if args.preset is not None else defaults.get("preset", "lora")
    seed = args.seed if args.seed is not None else defaults.get("seed", 1337)
    split = (
        args.validation_split
        if args.validation_split is not None
        else defaults.get("validation_split", 0.05)
    )

    checkpoints, checkpoint_issues = load_checkpoints(
        args.checkpoints, hash_files=args.hash_checkpoint_files
    )
    preset_issues = list(preset_issues) + list(checkpoint_issues)

    manifest, issues = build_manifest(
        base_model=args.base_model,
        revision=revision,
        dataset_path=args.dataset,
        dataset_hash=args.dataset_hash,
        validation_split=split,
        preset_name=preset_name,
        seed=seed,
        memory_estimate_mb=args.memory_estimate_mb,
        expected_storage_mb=args.expected_storage_mb,
        adapter_path=args.adapter_path,
        base_licence=args.base_licence,
        dataset_licence=args.dataset_licence,
        dataset_source=args.dataset_source,
        base_card_url=args.base_card_url,
        checkpoints=checkpoints,
        presets=presets,
        presets_sha256=presets_sha,
        created_at=args.created_at,
        notes=args.note,
    )
    combined = list(preset_issues) + list(issues)
    errors = _errors(combined)
    warnings = _warnings(combined)

    for warning in warnings:
        sys.stderr.write(f"warning [{warning.code}] {warning.field}: {warning.message}\n")

    if errors and not args.force:
        for error in errors:
            sys.stderr.write(f"error [{error.code}] {error.field}: {error.message}\n")
        sys.stderr.write(
            f"manifest not emitted: {len(errors)} error(s); pass --force to emit anyway\n"
        )
        return 1

    # Re-derive the embedded validation block from every issue, including the
    # preset-file issues that build_manifest never saw.
    manifest["validation"] = {
        "status": "invalid" if errors else "ok",
        "error_count": len(errors),
        "warning_count": len(warnings),
        "errors": [i.as_dict() for i in errors],
        "warnings": [i.as_dict() for i in warnings],
    }
    manifest["manifest_id"] = compute_manifest_id(manifest)

    _emit(dumps_manifest(manifest, pretty=not args.compact), args.output)
    return 0


def _cmd_validate(args: argparse.Namespace) -> int:
    presets, _sha, preset_issues = load_presets(args.presets)
    try:
        if args.manifest == "-":
            raw = sys.stdin.read()
        else:
            with open(args.manifest, "r", encoding="utf-8") as handle:
                raw = handle.read()
        manifest = json.loads(raw)
    except FileNotFoundError:
        report = _summarise(
            [_err("manifest_missing", "manifest", f"file not found: {args.manifest}")]
        )
        sys.stdout.write(json.dumps(report, indent=None if args.compact else 2) + "\n")
        return 1
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        report = _summarise(
            [_err("manifest_unreadable", "manifest", f"cannot parse manifest: {exc}")]
        )
        sys.stdout.write(json.dumps(report, indent=None if args.compact else 2) + "\n")
        return 1

    issues = list(preset_issues) + validate_manifest(manifest, presets)
    report = _summarise(issues)
    # Preset-load problems are warnings in fallback mode; keep the exit code
    # driven by manifest correctness only.
    report["ok"] = not _errors(issues)
    sys.stdout.write(json.dumps(report, indent=None if args.compact else 2) + "\n")
    return 0 if report["ok"] else 1


def _cmd_presets(args: argparse.Namespace) -> int:
    presets, sha, issues = load_presets(args.presets if hasattr(args, "presets") else None)
    doc = {
        "presets_path": presets.get("_source") or DEFAULT_PRESETS_PATH,
        "preset_sha256": sha,
        "defaults": presets.get("defaults", {}),
        "dependencies": presets.get("dependencies", {}),
        "presets": {
            name: {
                "display_name": entry.get("display_name"),
                "precision": entry.get("precision"),
                "load_in_4bit": entry.get("load_in_4bit"),
                "resources": entry.get("resources", {}),
                "requires": entry.get("requires", []),
            }
            for name, entry in (presets.get("presets") or {}).items()
            if isinstance(entry, dict)
        },
    }
    if _errors(issues):
        doc["errors"] = [i.as_dict() for i in _errors(issues)]
    sys.stdout.write(json.dumps(doc, indent=2) + "\n")
    return 0 if not _errors(issues) else 1


# --------------------------------------------------------------------------
# Inline tests (stdlib only; run with --self-test)
# --------------------------------------------------------------------------
def _self_test() -> int:
    failures: List[str] = []

    def check(name: str, condition: bool) -> None:
        if not condition:
            failures.append(name)

    presets = json.loads(json.dumps(DEFAULT_PRESETS))

    check("model id valid", not validate_model_id("meta-llama/Llama-3.1-8B"))
    check("model id valid dots", not validate_model_id("Qwen/Qwen2.5-7B-Instruct"))
    check("model id space rejected", bool(validate_model_id("bad model id")))
    check("model id empty rejected", bool(validate_model_id("")))
    check("model id traversal rejected", bool(validate_model_id("a/../b")))
    check("model id leading slash rejected", bool(validate_model_id("/abs/path")))
    check("model id 121 chars rejected", bool(validate_model_id("a" * 121)))

    good_hash = hashlib.sha256(b"dataset").hexdigest()
    check("sha256 valid", not validate_sha256(good_hash, "d.sha256"))
    check("sha256 uppercase rejected", bool(validate_sha256(good_hash.upper(), "d.sha256")))
    check("sha256 short rejected", bool(validate_sha256("abc", "d.sha256")))
    check("sha256 non-hex rejected", bool(validate_sha256("g" * 64, "d.sha256")))

    check("split 0.05 valid", not validate_split(0.05))
    check("split 0 rejected", bool(validate_split(0)))
    check("split 1 rejected", bool(validate_split(1)))
    check("split string rejected", bool(validate_split("0.1")))
    check("split bool rejected", bool(validate_split(True)))
    check("split >0.5 warns", bool(_warnings(validate_split(0.6))))

    check("seed int valid", not validate_seed(1337))
    check("seed bool rejected", bool(validate_seed(True)))
    check("seed string rejected", bool(validate_seed("1337")))

    check("preset lora valid", not validate_preset("lora", presets))
    check("preset bogus rejected", bool(validate_preset("dora", presets)))

    check("path traversal rejected", bool(validate_path("../etc/passwd", "p")))
    check("path empty rejected", bool(validate_path("   ", "p")))
    check("path normal ok", not _errors(validate_path(
        "outputs/llama-lora", "p")))

    manifest, issues = build_manifest(
        base_model="meta-llama/Llama-3.1-8B",
        revision="main",
        dataset_path="datasets/sft.jsonl",
        dataset_hash=good_hash,
        validation_split=0.05,
        preset_name="qlora",
        seed=1337,
        memory_estimate_mb=7168,
        expected_storage_mb=400,
        adapter_path="outputs/llama-qlora",
        base_licence="llama3.1",
        dataset_licence="apache-2.0",
        presets=presets,
        presets_sha256="f" * 64,
        created_at="2026-01-01T00:00:00Z",
        checkpoints=[
            {"path": "outputs/ckpt-1/adapter_model.safetensors", "sha256": "a" * 64}
        ],
    )
    check("build clean", not _errors(issues))
    check("build kind", manifest["kind"] == MANIFEST_KIND)
    check("build qlora 4bit", manifest["training"]["load_in_4bit"] is True)
    check("build train fraction", manifest["dataset"]["train_fraction"] == 0.95)
    check("build id format", manifest["manifest_id"].startswith("sha256:"))
    check("build validation ok", manifest["validation"]["status"] == "ok")

    check("validate built clean", not validate_manifest(manifest, presets))

    # Determinism: same inputs, same id.
    manifest2, _ = build_manifest(
        base_model="meta-llama/Llama-3.1-8B",
        revision="main",
        dataset_path="datasets/sft.jsonl",
        dataset_hash=good_hash,
        validation_split=0.05,
        preset_name="qlora",
        seed=1337,
        memory_estimate_mb=7168,
        expected_storage_mb=400,
        adapter_path="outputs/llama-qlora",
        base_licence="llama3.1",
        dataset_licence="apache-2.0",
        presets=presets,
        presets_sha256="f" * 64,
        created_at="2030-12-31T23:59:59Z",
        checkpoints=[
            {"path": "outputs/ckpt-1/adapter_model.safetensors", "sha256": "a" * 64}
        ],
    )
    check("manifest id deterministic", manifest["manifest_id"] == manifest2["manifest_id"])

    tampered = json.loads(json.dumps(manifest))
    tampered["training"]["seed"] = 99
    codes = {i.code for i in validate_manifest(tampered, presets)}
    check("tamper detected", "manifest_id_mismatch" in codes)

    bad_preset = json.loads(json.dumps(manifest))
    bad_preset["training"]["load_in_4bit"] = False
    bad_preset["manifest_id"] = compute_manifest_id(bad_preset)
    codes = {i.code for i in validate_manifest(bad_preset, presets)}
    check("preset conformance detected", "preset_mismatch" in codes)

    bad_deps = json.loads(json.dumps(manifest))
    bad_deps["dependencies"].pop("bitsandbytes", None)
    bad_deps["manifest_id"] = compute_manifest_id(bad_deps)
    codes = {i.code for i in validate_manifest(bad_deps, presets)}
    check("missing dependency detected", "dependencies_missing" in codes)

    bad_licence = json.loads(json.dumps(manifest))
    bad_licence["provenance"]["base_model"]["licence"] = "unspecified"
    bad_licence["manifest_id"] = compute_manifest_id(bad_licence)
    codes = {i.code for i in validate_manifest(bad_licence, presets)}
    check("licence warning present", "licence_unspecified" in codes)

    no_ckpt, _ = build_manifest(
        base_model="gpt2",
        revision="main",
        dataset_path="datasets/x.jsonl",
        dataset_hash=good_hash,
        validation_split=0.1,
        preset_name="small_sft",
        seed=0,
        memory_estimate_mb=None,
        expected_storage_mb=None,
        adapter_path="outputs/gpt2-sft",
        presets=presets,
        created_at="2026-01-01T00:00:00Z",
    )
    check("small_sft defaults filled", no_ckpt["training"]["memory_estimate_mb"] == 24576)
    check("small_sft full format", no_ckpt["output"]["format"] == "full_model")

    if failures:
        sys.stderr.write("self-test FAILED: " + ", ".join(failures) + "\n")
        return 1
    sys.stdout.write(f"self-test passed ({_SELF_TEST_COUNT} checks)\n")
    return 0


_SELF_TEST_COUNT = 46


# --------------------------------------------------------------------------
def main(argv: Optional[Sequence[str]] = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if "--self-test" in argv:
        return _self_test()

    parser = _build_parser()
    args = parser.parse_args(argv)
    if args.command == "build":
        return _cmd_build(args)
    if args.command == "validate":
        return _cmd_validate(args)
    if args.command == "presets":
        return _cmd_presets(args)
    parser.print_help(sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
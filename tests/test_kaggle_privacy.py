#!/usr/bin/env python3
"""Automated privacy, secret-leakage, upload-blocking, lineage, and backup/rollback tests."""
from __future__ import annotations

import json
import os
import stat
import sys
import tempfile
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.training.kaggle_gpu import KaggleGPURunner, HERETIC_9B_REPO, validate_hf_model_spec
from integrations.training.privacy import (
    TARGET_HERETIC_LINEAGE,
    TARGET_HERETIC_REPO,
    audit_privacy,
    check_local_permissions_private,
    guard_output_path_not_original,
    harden_local_privacy_permissions,
    load_privacy_state,
    record_original_model_backup_manifest,
    redact_secrets,
    rollback_adapter,
    scan_script_for_public_uploads,
    scan_text_for_secrets,
    verify_original_model_intact,
)


def run_all() -> None:
    passed = 0

    def ok(name: str) -> None:
        nonlocal passed
        passed += 1
        print(f"  [PASS] {name}")

    with tempfile.TemporaryDirectory() as td:
        root = Path(td) / "kaggle"
        jobs = root / "jobs"
        j1 = jobs / "aistudio-test-1"
        j1.mkdir(parents=True, exist_ok=True)
        (j1 / "run.py").write_text("print('safe')\n", encoding="utf-8")
        (j1 / "kernel-metadata.json").write_text(json.dumps({"id": "user/aistudio-test-1", "is_private": False}), encoding="utf-8")

        # 1. Public Kaggle kernel blocks privacy gate
        aud_pub = audit_privacy(work_root=root, original_gguf=Path(td) / "missing.gguf", state_path=root / "privacy_state.json")
        assert aud_pub["gate_passed"] is False, "Public kernel must block privacy gate"
        assert aud_pub["checks"]["notebook_visibility"]["status"] == "public_exposed"
        ok("1. Public Kaggle kernel blocks pre-training privacy gate")

        # 2. Public Kaggle dataset-metadata.json blocks privacy gate
        (j1 / "kernel-metadata.json").write_text(json.dumps({"id": "user/aistudio-test-1", "is_private": True}), encoding="utf-8")
        (root / "dataset-metadata.json").write_text(json.dumps({"title": "leak", "isPrivate": False}), encoding="utf-8")
        harden_local_privacy_permissions(root)
        aud_ds = audit_privacy(work_root=root, original_gguf=Path(td) / "missing.gguf", state_path=root / "privacy_state.json")
        assert aud_ds["gate_passed"] is False
        assert aud_ds["checks"]["dataset_visibility"]["status"] == "public_exposed"
        (root / "dataset-metadata.json").unlink()
        ok("2. Public Kaggle dataset metadata blocks pre-training privacy gate")

        # 3. World-readable local permissions detected & fixed by hardening
        os.chmod(j1 / "run.py", 0o644)
        perm_bad = check_local_permissions_private(root)
        assert perm_bad["ok"] is False
        harden_local_privacy_permissions(root)
        perm_ok = check_local_permissions_private(root)
        assert perm_ok["ok"] is True
        assert (stat.S_IMODE((j1 / "run.py").stat().st_mode) & 0o077) == 0
        ok("3. Local artifact permissions enforced to 0700/0600")

        # 4. Secret leakage detection & redaction (without printing raw secrets)
        fake_hf = "hf_" + ("A" * 24)
        fake_kg = "KGAT_" + ("9" * 20)
        sample_log = f"Uploading token={fake_hf} and kaggle={fake_kg}"
        matched = scan_text_for_secrets(sample_log)
        assert "hf_token" in matched and "kaggle_api_token" in matched
        redacted = redact_secrets(sample_log)
        assert fake_hf not in redacted and fake_kg not in redacted
        assert "[REDACTED:hf_token]" in redacted and "[REDACTED:kaggle_api_token]" in redacted
        ok("4. Secret leakage detection and redaction work without exposing values")

        # 5. Accidental public model upload detection + generated script verification
        bad_script = "trainer = SFTConfig(push_to_hub=True)\napi.upload_folder(repo_id='x/y')\n"
        hits = scan_script_for_public_uploads(bad_script)
        assert "push_to_hub_true" in hits and "hf_upload_folder" in hits
        good_unsloth = KaggleGPURunner._unsloth_smoke_script("j1", "c1", "exp", base_model=HERETIC_9B_REPO)
        assert scan_script_for_public_uploads(good_unsloth) == []
        assert "push_to_hub=False" in good_unsloth
        assert 'HF_HUB_DISABLE_TELEMETRY' in good_unsloth
        assert 'WANDB_DISABLED' in good_unsloth
        good_probe = KaggleGPURunner._qwen35_feasibility_script("j2", "c2", "exp", base_model=HERETIC_9B_REPO)
        assert scan_script_for_public_uploads(good_probe) == []
        assert 'HF_HUB_DISABLE_TELEMETRY' in good_probe
        ok("5. Accidental public uploads blocked and generated scripts enforce push_to_hub=False")

        # 6. Privacy configuration persistence
        state_file = root / "privacy_state.json"
        aud_clean = audit_privacy(work_root=root, original_gguf=Path(td) / "missing.gguf", state_path=state_file)
        assert aud_clean["gate_passed"] is True
        reloaded = load_privacy_state(state_file)
        assert reloaded is not None and reloaded["gate_passed"] is True
        assert reloaded["target_model"] == TARGET_HERETIC_REPO
        assert reloaded["target_lineage"] == TARGET_HERETIC_LINEAGE
        ok("6. Privacy audit configuration persists cleanly to privacy_state.json")

        # 7. Correct model identity and lineage (never silently substituted)
        spec = validate_hf_model_spec(HERETIC_9B_REPO)
        assert spec["ok"] is True and spec["repo"] == TARGET_HERETIC_REPO
        assert "Qwen/Qwen3.5-9B" in spec["lineage"] and TARGET_HERETIC_REPO in spec["lineage"]
        ok("7. Exact Heretic 9B model identity and lineage preserved")

        # 8. Backup manifest, original GGUF overwrite guard, and adapter rollback
        fake_gguf_dir = Path(td) / "lmstudio" / "heretic-gguf"
        fake_gguf_dir.mkdir(parents=True, exist_ok=True)
        fake_gguf = fake_gguf_dir / "model.Q4_K_S.gguf"
        fake_gguf.write_bytes(b"GGUF_ORIGINAL_BYTES_" * 1024)
        mpath = root / "model_backup_manifest.json"
        rec = record_original_model_backup_manifest(fake_gguf, mpath)
        assert rec["ok"] is True
        ver = verify_original_model_intact(fake_gguf, mpath)
        assert ver["ok"] is True and ver["boundary_sha256_match"] is True
        guard_bad = guard_output_path_not_original(fake_gguf, fake_gguf)
        assert guard_bad["ok"] is False and guard_bad["code"] == "ORIGINAL_MODEL_OVERWRITE_BLOCKED"
        guard_good = guard_output_path_not_original(root / "exports" / "vantage-lora.gguf", fake_gguf)
        assert guard_good["ok"] is True

        adapter_dir = root / "outputs" / "job1" / "adapter"
        adapter_dir.mkdir(parents=True, exist_ok=True)
        (adapter_dir / "adapter_model.safetensors").write_bytes(b"ADAPTER")
        rb = rollback_adapter(adapter_dir, root / "rollback_archive")
        assert rb["ok"] is True and not adapter_dir.exists() and Path(rb["archived_to"]).is_dir()
        assert verify_original_model_intact(fake_gguf, mpath)["ok"] is True
        ok("8. Original GGUF backup manifest, overwrite guard, and adapter rollback verified")

        # 9. Local Mac Metal GPU MLX runner resolves Heretic 9B GGUF/HF repo to private 4-bit MLX & redacts hf_ tokens
        sys.path.insert(0, str(STUDIO_ROOT / "scripts"))
        import local_mlx_train_runner as mlx_runner
        mlx_cache = Path(td) / "mlx_cache" / "heretic-4bit"
        res_gguf = mlx_runner.resolve_mlx_trainable_model(
            "/Users/abhijeetmiskin/.lmstudio/models/mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF",
            mlx_cache_dir=mlx_cache,
        )
        assert res_gguf["trainable"] is True and res_gguf["needs_convert"] is True
        assert res_gguf["source_repo"] == TARGET_HERETIC_REPO
        assert res_gguf["target_model"] == str(mlx_cache)
        res_other_gguf = mlx_runner.resolve_mlx_trainable_model("/tmp/other-model.gguf", mlx_cache_dir=mlx_cache)
        assert res_other_gguf["trainable"] is False
        assert "[REDACTED]" in mlx_runner._redact_secrets("token=" + fake_hf)
        assert fake_hf not in mlx_runner._redact_secrets("token=" + fake_hf)
        ok("9. Local Mac Metal GPU MLX runner resolves Heretic 9B GGUF to private 4-bit MLX & redacts tokens")

    print(f"\nALL {passed}/{passed} PRIVACY TESTS PASSED")


if __name__ == "__main__":
    run_all()

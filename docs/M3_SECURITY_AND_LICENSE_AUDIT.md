# AI Studio — M3 Security & License Audit

## 1. Security Verification

| Check | Method | Status | Evidence |
|---|---|---|---|
| Zero `shell=True` in discovery & inference scripts | `test_no_shell_true_or_secret_leaks_in_new_scripts` | **PASS** | Verified across `scripts/model_discovery.py` and `scripts/advanced_inference.py`. |
| Zero hardcoded personal paths (`/Users/abhijeetmiskin`) | `test_no_shell_true_or_secret_leaks_in_new_scripts` | **PASS** | Verified in new Python scripts; `StudioPaths.swift` uses dynamic user directories. |
| Zero auto-install of third-party repositories | `test_advanced_inference_cli_snapshot_and_manual_override` | **PASS** | Every item in Trending Repo Radar enforces `auto_install: false`. |
| Packaged ZIP hygiene (no path traversal, no `.env`, no `api_token`, no `.db`/`.sqlite`) | `test_packaged_zip_security_and_structure` | **PASS** | Verified against `dist/AI-Studio-macOS.zip` (`COPYFILE_DISABLE=1` clean archive). |
| Secret redaction & `0600` diagnostics export | `test_secret_redaction_and_export_0600` | **PASS** | Existing diagnostics security test passes. |
| Loopback-only binding (`127.0.0.1`) | Code inspection (`ContentView.swift`, `ManagementViews.swift`) | **PASS** | Studio API (`17802`), Managed Gateway (`17817`), and Magnitude (`10100`) bind to loopback only. |

## 2. License Hygiene
- **AI Studio Repository**: Open-source `LICENSE`, `THIRD_PARTY_NOTICES.md`, `SECURITY.md`, `PRIVACY.md`, `CONTRIBUTING.md`, and `CODE_OF_CONDUCT.md` present at repo root.
- **Model Catalog Licenses**: Every one of the 40 curated models explicitly declares its upstream license (`Apache 2.0`, `MIT`, `Llama 3.2 Community License`, `Gemma Terms of Use`, `NVIDIA OpenMDW-1.1`, `DeepSeek Model License`, or `Tencent Hunyuan3D Community License`) so users can filter/verify commercial terms before downloading.
- **No Unlicensed Scraping**: All benchmark figures carry explicit `source_type`, `source_name`, and `date` provenance; unverified models have empty `benchmarks: {}` rather than invented numbers.

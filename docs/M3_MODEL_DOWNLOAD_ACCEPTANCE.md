# AI Studio — M3 Model Download Acceptance

## Verification Matrix

| Test Case | Method | Status | Evidence / Notes |
|---|---|---|---|
| 40-model catalog serialization & schema integrity | `python3 -m unittest tests/test_model_discovery.py tests/test_m3_acceptance.py` | **PASS** | All 40 models serialize cleanly; `runtime_ram_gb > size_gb`, `recommendation_label`, `license`, `repo_id`, and `benchmark_source` verified on every entry. |
| 11 size buckets (`0–2 GB` through `64+ GB`) | `test_eleven_size_buckets_defined_and_ordered` | **PASS** | Ordered buckets verified in Python and matched 1:1 in `TopHFRecommendationsSection.swift` (`top`, `0-2`, `2-5`, `5-7`, `7-10`, `10-14`, `14-20`, `20-24`, `24-32`, `32-48`, `48-64`, `64+`). |
| Hardware-aware 6-state compatibility | `test_compatibility_six_states` | **PASS** | Correctly classifies Excellent fit, Good fit, Possible with reduced context, Memory constrained, Not recommended, and Unsupported (CUDA-only / MLX-only on non-Apple). |
| Integrated Recommendations in `DownloadsView` | `test_m3_correction_ui_cleanup_and_optimization_wiring` + Swift 6 release build | **PASS** | `TopHFRecommendationsSection()` renders inside `DownloadsView` above `AllModelsDownloadHubView`, with Copy Repo and hardware fit pills. |
| Live multi-GB Hugging Face file download inside offline CLI sandbox | Sandbox network restriction (`client:run_command` offline) | **BLOCKED** | Outbound download of multi-GB weights from `huggingface.co` is not executed inside the offline CLI sandbox; download manager code (`SectionModelDownloader.swift`, `scripts/model_discovery.py`) verified via unit tests and Swift 6 compilation. |

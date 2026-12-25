# Integration Availability Matrix (live-probed 2026-12-08 ~23:00 IST)
| Integration | Endpoint/CLI | Live state | Evidence | Classification |
|---|---|---|---|---|
| Studio API | 127.0.0.1:17802 | UP (401 /health, 200 root) | lsof PID1166, curl | AVAILABLE_AND_VERIFIED (display) |
| Calc service | 127.0.0.1:17809 | UP | lsof PID1102 | AVAILABLE_AND_VERIFIED (41/41 tests) |
| Compute fabric | 127.0.0.1:17810 | UP (401) | lsof PID1239 | AVAILABLE_AND_VERIFIED (display) |
| Managed gateway | 127.0.0.1:17817 | DOWN (conn fail) | curl 000 | CONFIGURED_BUT_OFFLINE |
| LM Studio | 127.0.0.1:1234 | UP 200, 0 models loaded | lsof PID892, curl /v1/models | AVAILABLE (empty) |
| ComfyUI | 127.0.0.1:8188 | DOWN (conn fail) | curl 000 | CONFIGURED_BUT_OFFLINE |
| Ollama | 127.0.0.1:11434 | absent, no client code | lsof + grep | NOT_CONFIGURED |
| Langfuse UI | 127.0.0.1:3000 | absent, zero code refs | grep | NOT_CONFIGURED |
| Kaggle CLI | candidate/environments/kaggle/bin/kaggle | artifacts downloaded | result.json x2 + checkpoints | AVAILABLE_AND_VERIFIED (remote, historical) |
| MLflow SDK/UI | :17812 / pip | ABSENT both Pythons | importlib False x2 | OPTIONAL_DEPENDENCY_MISSING (fallback works) |
| Inspect AI | CLI/module | ABSENT | which/import False | OPTIONAL_DEPENDENCY_MISSING (detect-only UI) |
| Promptfoo | CLI | ABSENT (npx present) | which False | OPTIONAL_DEPENDENCY_MISSING (detect-only UI) |
| HF datasets lib | module | ABSENT | import False | OPTIONAL_DEPENDENCY_MISSING (REST path coded) |
| pyarrow (parquet) | module | ABSENT | import False | OPTIONAL_DEPENDENCY_MISSING (clear error) |
| OTel SDK | module | ABSENT | import False | NOT_USED (hand-rolled ledger) |

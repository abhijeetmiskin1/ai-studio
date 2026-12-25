# Regression Requirements
1. Rerun SAFE suites after every fix: calc_cases (41), compute_scheduler_test (31), deep_regression (16), test_nextgen_integrations (30), test_kaggle_gpu_pipeline (11) = 129 checks, cwd repo root, logs preserved.
2. New native Swift tests REQUIRED (Package.swift has zero test targets): MCPRegistry round-trip incl. file perms; ChatToolRegistry mcp__* handling; MCPStdioClient chatty/slow/split-response mocks; Jobs table layout snapshot; Usage AX enumeration smoke.
3. Eval honesty: test that inspect_ai/promptfoo labels only asserted when actually invoked; mock artifacts written to tempdir only; timestamps present.
4. Port contract: test/lint that Swift hardcoded ports match service defaults or shared config; documented launcher env.
5. Registry: test local/main relationship (mirror or explicit namespace + load-precedence doc).
6. MLflow fallback bundles must carry prominent fallback marker + real sha or none.
7. NEVER run acceptance_v3/v4 or security_audit against canonical DB/live server in CI without isolation fixtures.

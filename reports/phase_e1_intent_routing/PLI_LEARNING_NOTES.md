# Phase E.1 PLI Learning Notes

Synchronized with `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` (Section 3).

## Key Engineering Lessons
1. **Narrow Regex Coupling (`QA-E-001`)**: Tightly coupled verb-noun regexes break on natural paraphrases (`"Research current local AI agent frameworks."`, `"Find recent news about Apple Silicon AI."`, `"Read the README in my project workspace."`). Normalizing whitespace and pairing bounded action-target patterns fixes recall without opening the door to arbitrary substring matches.
2. **Contextual CS Exclusion Guards**: Broadening positive patterns requires explicit conceptual CS guards (`_CONCEPTUAL_PREFIX_RE` + `_CONCEPTUAL_CS_TERMS_RE`) evaluated beforehand so academic queries (`"Explain binary search trees"`, `"Compare BFS and DFS"`, `"Explain OS workspace scheduling and file systems"`) stay at `0` tools.
3. **Router vs. Gateway Boundary**: `classify_intent_and_route` is advisory; `ToolGateway` remains the sole authority for permission checks (`PERMISSION_DENIED` / `TOOL_OUT_OF_SCOPE`) and audit logging.
4. **Strict JSON Reporting (`QA-E-002`)**: Counting process exit codes as `1/1` hides `41` individual test outcomes. `parse_calculator_json_output` enforces strict full-stdout JSON schema validation and rejects non-zero exit codes even on valid JSON.
5. **External Runtime Resolution (`QA-E-003`)**: Because the Swift `.app` invokes `$HOME/AppData/Ai studio/integrations/nextgen_cli.py` externally, Python fixes are immediately active without producing a redundant byte-identical `.app` bundle.

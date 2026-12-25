# Prioritized Bug List — AI Studio v1.5.35 QA (FINAL, 18 bugs)

## Critical
- None found.

## High (5)
- BUG-0001 Eval Lab: Inspect AI / Promptfoo detected-only, UI overstates binding (Reproduced)
- BUG-0002 Eval: all artifacts mock-generated; test pollutes shared reports/evals/ (Reproduced; observed 8→12 files during QA)
- BUG-0003 Native MCP chat path has no approval/audit/arg-validation (static; stack divergence)
- BUG-0004 Native MCP tools advertised but validate() rejects all mcp__* (static; dead path)
- BUG-0009 AX `entire contents` hangs on Usage screen (Reproduced x3)

## Medium (8)
- BUG-0005 MCPRegistry.saveLocked chmods directory not file (static)
- BUG-0006 edit_image/transcribe_audio weak path checks + stdio fragility (static)
- BUG-0007 Port-contract drift: UI assumes 17802/17809/17810/17817; Python defaults differ; live overrides unexplained by repo files (Reproduced)
- BUG-0008 Jobs JOB column wraps IDs vertically (Reproduced, UI-022)
- BUG-0010 Local vs main model registries disjoint (Reproduced)
- BUG-0011 MLflow bundles synthetic (Reproduced)
- BUG-0015 acceptance_artifacts.sh wrong path; acceptance_v4.sh writes canonical DB directly (Reproduced-static)
- BUG-0016 Sidebar ignores synthesized scroll; keyboard focus inconsistent (Reproduced)

## Low (5)
- BUG-0012 Schema scripts incomplete; user_version=0 (Reproduced)
- BUG-0013 Overview '24 Workspaces' vs 32 destinations (Unconfirmed)
- BUG-0014 training_runs started_at==ended_at (Reproduced)
- BUG-0017 Cmd+K palette invisible in REC-013 samples (Unconfirmed)
- BUG-0018 Latency-probe artifact (~14s flat = harness overhead, not app) (Unconfirmed)

## Status accounting
Reproduced: 0001, 0002, 0007, 0008, 0009, 0010, 0011, 0012, 0014, 0016 (10)
Static/Unconfirmed: 0003, 0004, 0005, 0006, 0013, 0015, 0017, 0018 (8)
Every report carries expected/actual/repro/evidence/observations/impact/Gemini guidance/regression/acceptance. Root-cause statements are labeled hypothesis where unverified.

# AI Studio — Deep Engineering Report

**Generated:** 2026-12-09 · Independent forensic QA + post-QA remediation audit
**Repo:** `/Users/abhijeetmiskin/AppData/Ai studio` · branch `main`
**QA baseline:** `738b4c2` → **current HEAD:** `df11261` (+4 remediation commits, working tree has further uncommitted platform work)
**App:** AI Studio v1.5.35 (build 1), `com.abhijeet.aistudio.native`, arm64, macOS 14+, Swift 6.3.3
**QA verdict:** PASS WITH LIMITATIONS (independent, read-only) · **Remediation verdict:** PASS WITH LIMITATIONS (Gemini, independent code review `SAFE_TO_MERGE_WITH_DOCUMENTED_LIMITATIONS`)

---

## 1. Executive summary

AI Studio is a local-first AI control plane for Apple Silicon: a native SwiftUI macOS app (32 workspaces, ~24,100 lines of Swift across 59 files) fronting a set of loopback Python services, a SQLite canonical store (`registry/studio.db`, 36 tables, schema v16 (working tree; v15 committed)), and remote GPU offload to Kaggle T4 via authenticated, challenge-verified result ingestion. Its defining engineering trait — unusually consistent across the codebase — is **honesty instrumentation**: capabilities that are detected but not executed, quota that is hardcoded, quotas unverified, engines stopped by default, and limitations listed in-app (Help screen) rather than hidden. The independent QA found 18 defects; all 17 real ones were remediated in commits `d4eb343`/`3afc817`/`df11261` with a new native Swift unit-test suite (`AIStudio --unit-tests`, 13/13) and an isolated Python remediation suite, bringing the runnable total to **152/152 checks passing** with zero canonical-state pollution. The working tree now goes further: a "central platform" layer (`integrations/platform/`, ~2,100 new lines) adds device pairing/auth, a unified model hub, a media asset service, and versioned `/api/v1/*` routes with SSE — extending the existing control plane instead of replacing it. The installed app (`~/Applications/AI Studio.app`) reports v1.5.35 and a candidate build exists; successive remediation manifests record different candidate SHA-256s (`915d77ef…`, `06db22c4…`, `cf440b89…`) as the tree kept changing — the live GUI spot-check after install remains the pending step (see §8).

## 2. System architecture

```
┌────────────────────────────── Native SwiftUI app (60 files, ~24.1k LOC) ──────────────────────────────┐
│ ContentView (NavigationSplitView, 32 destinations) · ChatRuntime/ChatToolRegistry · FloatingAssistant │
│ APIClient→:17802 · ComputeClient→:17810 · NextGenClient→CLI · KaggleClient · MCPToolBridge (stdio)    │
│ RegistryStore (main+local overlay) · StudioPortConfig (single port source) · TokenStore (Keychain)    │
└──────┬───────────────┬──────────────┬───────────────┬──────────────────┬──────────────────┬────────────┘
       │ HTTP loopback │ HTTP         │ JSON CLI      │ kaggle CLI       │ stdio            │ AX/HTTP
┌──────▼───────┐ ┌─────▼──────┐ ┌─────▼────────┐ ┌────▼─────────────┐ ┌▼──────────────┐ ┌───▼────────────┐
│ studio_api.py│ │ compute_   │ │ integrations/│ │ Kaggle T4 (2×)   │ │ gated hub.py  │ │ LM Studio    │
│ :17802 AUTH  │ │ fabric.py  │ │  nextgen_cli │ │ unsloth/trl QLoRA│ │ approval/HMAC │ │ :1234        │
│ + /api/v1/*  │ │ :17810     │ │  evals/obs/  │ │ result.json pull │ │ audit/redact  │ │ (external)   │
│ (platform/)  │ │            │ │  datasets/…  │ │ + challenge check│ │               │ │              │
└──────┬───────┘ └─────┬──────┘ └─────┬────────┘ └──────────────────┘ └───────────────┘ └──────────────┘
       │               │              │
┌──────▼───────────────▼──────────────▼───────────────────────────────────────────────────────────────┐
│ registry/studio.db (SQLite, 36 tables, WAL) · compute.db (4 tables) · reports/*.json registries       │
│ optional: gateway :17817 (DOWN), calc :17809 (UP), ComfyUI :8188 (DOWN), ACE-Step :8001 (opt-in)     │
└──────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**Design rules that hold everywhere (verified by probes, not just reading):**
- Everything binds `127.0.0.1` (lsof-proven live: 17802/17809/17810/1234 listening, all loopback). No wildcard binds found in any service.
- Telemetry is local-only by default (`STUDIO_OTLP_ENABLED=false` default; remote export hard-blocked unless loopback or explicit opt-in). No Langfuse/OTel SDK — a hand-rolled W3C trace ledger in SQLite.
- Secrets: API token file `0600`, client tokens SHA-256-hashed at rest, `hmac.compare_digest` comparisons, env-only cloud keys. QA grep found zero hardcoded secrets.
- Executing untrusted code: two narrow, hardened paths — `calc_engine` (AST allowlist, numeric literals only, SIGALRM 3s) and `job-worker` (bash arrays, `confine()` parent+basename, regex-validated model IDs, no `shell=True`/`eval` anywhere in `candidate/scripts`).

## 3. Component inventory (verified sizes)

| Layer | Content | Size |
|---|---|---|
| Swift app | 59 files: App shell, Core (API/Chat/MCP/Compute/Kaggle/Registry/Security), DesignSystem, 20 Feature views, MenuBar | **24,097 LOC** |
| Integrations (Python) | `mcp/hub.py`, `evals/runner.py`, `observability/telemetry.py`, `training/` (kaggle_gpu, unsloth, experiments), `datasets/dataset_lab.py`, `comfyui/service.py`, `core/schema.py`, **`platform/` (new: device_auth 385, media_service 472, models_hub 661, v1_routes 609)** | **7,189 LOC** |
| Backend scripts | `studio_api.py` (control plane), `compute_fabric.py`, `calc_service.py`, `gateway.py`, `job-worker`, schedulers | **16,966 LOC** |
| Tests | Python suites + new Swift `--unit-tests` + remediation/central/phase2 suites (working tree) | **2,763 LOC** Python |

**Data stores:** `studio.db` — models/jobs/events/approvals/documents/chunks(+FTS5)/gw_*/api_clients/usage/mcp_*/otel_*/eval_*/training_*/datasets/experiments/comfy_* (36 user tables incl. FTS shadows); `compute.db` — usage/quota/reservations/jobs. Registries: `reports/MODEL_REGISTRY.json` (16 primary: 4 runtimes + 12 models) + `MODEL_REGISTRY.local.json` (8-model experimental overlay, disjoint IDs, primary-wins merge after BUG-0010 fix) + `MODEL_INVENTORY.json` (8-model LLM subset).

## 4. The 32 workspaces (all captured & heading-verified in QA)

Control Center (13): Overview · Live Models · Usage · Observability Lab · Evaluation Lab · Compute Fabric · Training (MLX) · Experiments & Comfy · Dataset Lab · Workflows · Performance · Jobs · API Server. AI Workspace (12): Chat · Developer · Image Studio · Video Studio · 3D Studio · Library · Voice Studio · Transcription · Music Studio · Audio Editor · Knowledge · Calculator. Management (7): Model Library · Downloads · Runtimes · Integrations · Security · Settings · Help. Every destination was screenshot-verified (35 filed stills) and 7 genuine video tours recorded; navigation, empty states, and honest labels (e.g. Compute "GPU quota: hardcoded default, unverified"; Music "Engine STOPPED — starting loads several GB") are documented per-screen in the QA evidence.

## 5. Feature acceptance highlights (evidence-backed)

- **Calculator:** the one full functional PASS — deterministic AST engine, 41/41 conformance cases executed.
- **Kaggle/Unsloth:** real CUDA proof artifacts (2× Tesla T4, fp16 matmul verified, torch 2.11+cu130; 5-step QLoRA, loss 5.0159, checkpoint + optimizer state on disk). Client verifies `ok`+job_id+challenge and deletes stale outputs before polling. Unsloth engine correctly *refuses* Apple Silicon/CPU/P100/BF16-on-T4 with typed errors.
- **Eval Lab:** live path vs LM Studio is real, but Inspect AI/Promptfoo were detect-only (BUG-0001) and all 8 baseline artifacts were mock-generated with 0.0ms latency (BUG-0002). Remediation now records `execution_engine`, `is_mock`, timestamps, and isolates test artifacts.
- **MCP:** two stacks diverged — the gated Python hub (approval tokens bound to args hash, redacted audit, env allowlist, timeout+kill) was sound; the native Swift path had no gate and its `mcp__*` tools were advertised but always rejected (BUG-0003/0004) plus a chmod-the-directory persistence bug (BUG-0005). All fixed with approval UI + Swift unit tests (SWIFT-1..6).
- **Observability:** local-only ledger correct; not OTel SDK (hand-rolled W3C + manual OTLP/HTTP JSON) — labeled honestly in UI ("Local Only", 0 traces corroborated by DB).
- **ComfyUI / MLflow / HF / pyarrow:** correctly OPTIONAL — service offline with template seeding, MLflow falls back to portable bundles (now `*.fallback.mlflow.json` + `is_fallback_bundle`), Dataset Lab stdlib-complete except Parquet (explicit unsupported-format error). QA found the 5 baseline MLflow bundles were synthetic test artifacts (placeholder `dataset_sha256:"abc123"`, temp-dir paths) — now marked as fallbacks.
- **Central platform (working tree):** `models_hub` merges registries + live LM Studio probe with modality-safe routing; `media_service` does magic-byte-validated, SHA-256-hashed, ACL-scoped asset storage (100MB cap); `device_auth` does one-time hashed pairing codes, rotation/revocation, per-client RPM limiting, metadata-only request logs; `v1_routes` adds range-streaming + SSE. Schema v16 adds `device_pairings/client_devices/media_assets/request_logs`. This is additive and backward-compatible by design (legacy `/api/*` preserved).

## 6. Defect ledger (18 QA bugs → remediation status)

| Sev | Bug | Status after remediation |
|---|---|---|
| High | 0001 Eval detect-only + UI overstatement | Fixed (honest labeling + `execution_engine`/`is_mock`) |
| High | 0002 Mock eval artifacts + shared-dir pollution | Fixed (injectable dirs, isolation; 12 baseline files preserved) |
| High | 0003 Native MCP ungated | Fixed (`approved` flag, `isSafeCommand`, redacted audit, Approve UI) |
| High | 0004 `mcp__*` advertised-then-rejected | Fixed (validation branch + schema checks) |
| High | 0009 AX hang on Usage (500 eager rows) | Fixed (`LazyVStack`, 50-row cap, combined AX elements); live timing pending owner desktop |
| Med | 0005 chmod-dir persistence bug | Fixed (0o700 dir / 0o600 file / atomic / surfaced errors) |
| Med | 0006 Weak path checks + stdio fragility | Fixed (confinement, stderr drain, buffered ingest, SIGKILL escalation, `__` split) |
| Med | 0007 Port-contract drift | Fixed (`StudioPortConfig.swift`, env overrides, no force-unwraps) |
| Med | 0008 Jobs ID vertical wrap | Fixed (520pt pane, 140pt JOB column, middle truncation); visual recheck pending |
| Med | 0010 Registry disjointness | Fixed (primary-wins merge + `local_overlay` tag) |
| Med | 0011 Synthetic MLflow bundles | Fixed (`*.fallback.mlflow.json`, warning fields, isolation) |
| Med | 0015 Broken/dangerous acceptance scripts | Fixed (`acceptance_artifacts.sh` resolves root/port; v4 preserved untouched) |
| Med | 0016 Sidebar scroll/keyboard | Fixed (`ScrollViewReader` + `.id` + auto-scroll + arrow handling); live keyboard check pending |
| Low | 0012 Schema incomplete, user_version=0 | Fixed (canonical DDL (`CREATE TABLE` count 34 + FTS5 shadows/indexes → 36 tables), `user_version` now 16 in working tree) |
| Low | 0013 "24 Workspaces" | Fixed (dynamic count = 32) |
| Low | 0014 started==ended timestamps | Fixed (manifest timestamps parsed) |
| Low | 0017 Cmd+K invisible | Fixed (`.keyboardShortcut` + CommandMenu); live check pending |
| Low | 0018 14s "latency" | Not a defect — QA harness overhead; documented |

Plus 4 extra UI defects caught in the screenshot audit (hero blowout, Chat orb overlap, MLX mislabel/truncation, missing MCP approval control) — fixed in `df11261` + working tree.

## 7. Verification record

- **Independent QA:** 35 stills (32/32 destinations), 7 frame-verified tours, 129/129 checks (calc 41, scheduler 31, deep-regression 16, nextgen 30, kaggle-pipeline 11), DB integrity/FK on copies, lsof/curl/ps live probes, package-presence probes in both interpreters.
- **Remediation:** 152/152 (adds `test_qa_remediation.py` 10/10 + Swift unit tests 13/13), candidate builds clean (0 errors/0 warnings), `codesign --verify` PASS, canonical DB untouched (`integrity_check == ok`, 36 tables), `reports/evals/` still 12 files, `mlflow_bundles/` 6 files.
- **Git integrity (this report):** HEAD `df11261`; working tree carries the 5 pre-existing baseline modifications plus central-platform additions (20 modified files, +1453/−270 vs HEAD at inspection).

## 8. Risks, limitations & open items

1. **Installed build identity needs confirmation:** the installed app reports v1.5.35, but remediation was verified against candidate builds whose SHA-256 changed across manifests as work continued. Until the owner confirms the installed binary matches the final candidate (and performs the 60-second desktop spot-check: GUI recapture, AX timing on Usage, ⌘K/sidebar keyboard, VoiceOver), live-verified status of the last fixes remains pending.
2. **Mutating suites deferred:** `security_audit.py` checks 17–18 submit 9 live jobs; `bench_suite.py` needs a loaded model. Both correctly deferred to an owner window (code-audited instead).
3. **Port mechanism:** live ports (17802/17809/17810) are now explained by `scripts/ai-studio-candidate` + `StudioPortConfig`; Python defaults still differ — env override discipline is now the contract (documented).
4. **Working tree not committed:** central-platform + UI polish (~1,453 insertions) awaits owner commit approval; `ManagementViews.swift` approval UI sits on owner's own uncommitted edits.
5. **Optional-dependency surface remains optional:** mlflow/inspect_ai/promptfoo/pyarrow/datasets absent by design; fallbacks are honest but the "full" paths stay unexercised until deps are installed (prohibited in read-only QA).
6. **Evidence hygiene:** quarantined legacy screenshot with third-party names must be deleted before external distribution (checksums then need regeneration); evidence package is 1.3GB (video tours dominate).

## 9. Engineering assessment

**Strengths:** loopback-only security posture proven live; deterministic engines (calc 41/41) with real conformance suites; remote-GPU pipeline with challenge verification and typed guardrail refusals; schema discipline now explicit (canonical DDL + version pragma); test isolation fixed the "tests pollute canonical artifacts" class of bug; UI honesty (stopped engines, unverified quota, known-limitations screen) is a genuine differentiator. **Weaknesses (now mostly fixed):** the native/Python split initially let security semantics diverge (MCP), synthesized-scroll/keyboard accessibility was an afterthought, and several "integration" labels outran execution — all addressed by remediation with regression tests. **Trajectory:** the central-platform layer is the right next step (one control plane, many clients) provided device-auth defaults stay loopback-first and pairing TTL/rotation are exercised by tests (`test_central_platform.py`, `test_phase2_platform.py` exist in working tree).

## 10. Evidence pointers

- Independent QA: `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/` (verdict, 35 stills, 7 tours, 18 bugs, `SHA256SUMS.txt` 209 files verified)
- Remediation: `docs/qa/GEMINI_AI_STUDIO_ENGINEERING_ACCEPTANCE.md`, `docs/qa/gemini-remediation-evidence/` (logs + independent review `SAFE_TO_MERGE_WITH_DOCUMENTED_LIMITATIONS`)
- Architecture: `docs/engineering/AI_STUDIO_CENTRAL_PLATFORM_ARCHITECTURE.md`, `AI_STUDIO_CURRENT_STATE.md`
- Candidate: `native/AIStudio/build/AI Studio 1.5.35.app` (install requires owner approval)

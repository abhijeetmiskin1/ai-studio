# Phase G.2 — 05 Model Management and Inference

Live verification 2026-12-11. UI evidence from step 3 captures (01, 11, 13, 25, 30);
backend probes direct. No Load button pressed, no model downloaded, no registry file
modified, no token value read (presence/mode only).

## Discovery and registry accuracy

| Check | Result |
|---|---|
| Canonical registry `reports/MODEL_REGISTRY.json` (read directly) | 16 models: 9 lmstudio-llamacpp, 2 lmstudio-mlx-nax, 2 mflux, 3 mlx-audio, 1 acestep-native, 1 ternary-bonsai (counted in llamacpp group) — IDs include `qwen3.8-9b-distill`, `mist-8b`, `gemma-4-12b-it-heretic`, `qwen3.8-27b-mlx`, `ternary-bonsai-2.5-27b`, `lfm3-1.7b` |
| Evaluation Lab card | "REGISTRY MODELS 16" — matches canonical file exactly |
| Live Models screen | "19 total installed / 12 available on demand" — UI merges canonical 16 with fallback sources (Model Library rows carry owners like `SC117`, `AtomicChat`, `mradermacher`, `jorch` not present as canonical IDs). Merge is not disclosed in the UI counts. |
| Model Library screen | "19 models", table MODEL/RUNTIME/QUANT/SIZE/STATE; visible rows all STATE=Idle with sizes (1.1–13.3 GB); none selected during audit |
| `registry/MODEL_INVENTORY.json` | Generated 2026-11-28, 8 LM Studio models — stale snapshot, superseded by canonical registry; not used by app primary path |

**Verdict: PASS with note.** Discovery is real and readable; canonical count (16) is
exact. The 19-vs-16 difference is an undisclosed fallback merge (G2-MOD-001, low) —
the app should label merged/fallback entries. No phantom "available" model was observed:
unavailable models are shown Idle/unloaded, resident count honestly 0.

## LM Studio contradiction — RESOLVED (G2-UI-001 confirmed defect)

Direct probes this phase:

- `lsof -iTCP:1234 -sTCP:LISTEN` → **NONE**
- `curl http://127.0.0.1:1234/v1/models` → connection refused (exit 7)
- No LM Studio process (`ps aux | grep -i lmstudio` → empty)
- Meanwhile `127.0.0.1:17802` LISTEN by PID 1166, root 200; `:17809` and `:17810`
  each have 1 listener; `:17817`, `:8484`, `:8001`, `:8188` have none.

The API Server screen (12) and Runtimes & Services screen (27) both badge LM Studio
**:1234 UP** while the server is conclusively down. The app's own Evaluation Lab (11),
Live Models (01), and Overview (00) simultaneously (and correctly) show 0 live/resident
models. **G2-UI-001 is therefore a confirmed false-status defect (Medium):** endpoint
status is stale/cached or probed by a method that does not reflect liveness. It is a
false-success-class defect for that one endpoint row; it does not affect the correctly
displayed DOWN rows (Managed gateway, ACE-Step). Recommended correction (for engineering,
not applied): re-probe liveness on screen entry and on a short timer, fail closed to
UNKNOWN/DOWN on socket error.

## Loading / unloading / switching

- **NOT RUN (contract + environment).** LM Studio is down, so no model can load via the
  documented path. Independently, clicking Load in the running candidate would mutate
  runtime state and write job rows to the canonical DB (candidate has no DB override —
  see 03), which §2 forbids. Both reasons recorded; neither alone is hidden behind the other.
- UI presents Load controls with lease warnings ("blocked while leased", detail pane
  "Select a model") — presentationally correct, execution unproven this audit.

## Inference (UI → API → model → response → UI)

- **BLOCKED BY ENVIRONMENT.** No resident model, LM Studio down, header "No model",
  Chat footer "0 loaded / Gateway off — replies run as queued jobs with visible wait
  reasons" (capture 13). No submit was attempted (would write canonical DB rows and
  could not succeed without a runtime).
- Historical conversations in capture 13 prove inference worked in past sessions
  (assistant replies with model IDs, token counts, latencies) — that is history, not
  live acceptance, and is not counted as a pass.
- Backend-only inference was NOT substituted for UI inference (§6). No mock/simulated
  response was manufactured.

## Selection, routing, defaults

- Settings defaults displayed (capture 30): chat `qwen3.8-9b-distill`, coding
  `qwen3.8-9b-distill`, vision `gemma-4-12b-it-heretic`, image `z-image-turbo` —
  all four IDs exist in the canonical registry. Display only; nothing changed.
- Chat model selector shows `ternary-bonsai-2.5-27b` (exists in registry) while header
  says "No model" — selection exists without a loaded runtime; internally consistent
  with load-on-demand design, but routing behaviour with the runtime down is unproven.
- Overview honestly documents: "Direct port 1234 bypasses Studio admission and leases"
  (capture 12 footnote) — no silent-routing claim found.

## Classification summary

| Area | Verdict |
|---|---|
| Registry/discovery accuracy | PASS (canonical exact; 19-merge undisclosed, G2-MOD-001 low) |
| Unavailable marking | PASS (0 resident, Idle states, honest empty states) |
| LM Studio status display | **FAIL (G2-UI-001, Medium)** — UP claimed while conclusively down |
| Model load/unload/switch | NOT RUN — environment down + canonical-DB contract |
| Inference UI→model→UI | BLOCKED BY ENVIRONMENT (LM Studio down) |
| Selection persistence/defaults | Display PASS; persistence NOT RUN (settings writes forbidden) |

Next: agent runtime (§7) is likewise model-gated; step 5 traces the runtime in source and
marks the live loop BLOCKED unless an isolated path exists, while step 6 proves the
gateway chain on isolated DB copies without an LLM.

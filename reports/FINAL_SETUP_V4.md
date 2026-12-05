# Final Setup V4

Date: 2026-11-29 · Machine: MacBook Pro 14" (Mac17,9), M5 Pro, 24 GB, macOS 26.3
App: **http://127.0.0.1:17801** · CLI: `ai-studio` · Workspace: `~/AI-Studio`

## 1. What V4 changed

| Area | V3 | V4 |
|---|---|---|
| Arithmetic | warning only | **deterministic calculator** (engine, service, API, CLI, MCP, Vantage, UI, chat injection) |
| Coding | static review by hand | **generate → static → sandbox → repair**, bounded at 2 retries |
| Ownership | single-use recheck | **double recheck**, lease re-acquisition, worker singleton, already-loaded admission bypass |
| Scheduling bypass | documented only | **opt-in managed gateway** on 17807 (streaming, lease, 429) |
| Music | blocked | **ACE-Step native runtime**, 10 s track generated through the queue |
| Audio | 3 ops verified | **9 ops verified** incl. denoise, split, merge, extract |
| Vision | routing only | **verified** on a real generated image |
| Provenance | partial | **14/14** models with publisher/licence/revision/runtime/completeness records |
| SFX | blocked | still **BLOCKED (licence)**, with exact steps |

## 2. Acceptance

`reports/ACCEPTANCE_RESULTS_V4.json` — **60 checks: 59 PASS, 1 PARTIAL**.

- The single PARTIAL is #8: raw models still fail an explicit O(1) requirement.
  Assisted codegen (#2006) passes with the same task, so the distinction between
  raw model quality and system capability is preserved.
- Music is now PASS (#14 and #2017) with a real 10 s artifact through the queue.
- No check was relaxed to gain a pass; two V3 assertions were corrected because
  the system legitimately changed state (`WAITING_FOR_LEASE`, RAG job ageing out
  of a 50-row window), and the RAG check now creates a fresh job.

## 3. Verified in this pass

| Capability | Evidence |
|---|---|
| `17*23+9 = 400` through chat | job `c7d8734ab5eb`, event `calc_verified` |
| Calculator conformance | `reports/CALC_CASES.json` — 41/41 |
| Calculator rejects code execution | API returns `ok:false` |
| Symbolic solve | `2*x+3=7 → x=2` |
| Units | `5 km → 3.106855961 mile` |
| Codegen static + runtime | sandbox `passed:true`, 10 assertions, `OrderedDict` |
| Static check blocks `subprocess` | check 2007 |
| Gateway | 401 unauth, 429 busy, 200 streaming, job `chat_gateway` |
| Music via queue | `outputs/music/8423df56f998.wav`, 10.0 s, 48 kHz stereo |
| Vision | "dominant background is white… small robot" on the edited image |
| Audio ops | 9 outputs, all probed >0 s |
| Provenance | 14/14 complete |

## 4. Services and ports

| Service | Port | Started by |
|---|---|---|
| LM Studio | 1234 | `ai-studio start` |
| Studio API + UI | 17801 | `ai-studio start` |
| Calculator | 17806 | `ai-studio start` |
| Gateway (opt-in) | 17807 | `ai-studio gateway start` |
| ACE-Step music | 8001 | `ai-studio music start` |
| Legacy static dashboard | 17800 | superseded, stopped |

## 5. Storage

| Location | Size |
|---|---:|
| `~/.lmstudio/models` | 59 GB |
| `~/.cache/huggingface` | 22 GB |
| `~/AI-Studio` (code, envs, outputs, reports) | 1.7 GB |

New in V4: ACE-Step runtime venv (1.7 GB with torch), VAE + Qwen3 embedding
(~1.5 GB), and the reused turbo DiT (4.79 GB, not re-downloaded).

## 6. Honest limitations

- **Sound effects** remain blocked by the Stability licence gate; steps are in
  `MUSIC_AND_AUDIO_SETUP.md`. No token was requested or stored.
- **Music lyrics/vocal mode** was not exercised; it needs the auxiliary LM.
- **27B** still cannot run alongside a normal desktop on 24 GB.
- **Code sandbox** denies network and home reads, but `/etc` stays readable and
  `sandbox-exec` is deprecated: hardening, not a guarantee.
- **Gateway** is opt-in; `:1234` remains a bypass for clients that do not use it.
- **Vision** was verified on one synthetic image, not a broad evaluation.
- **Audio aesthetics/quality** need human review; only integrity is machine-checked.
- Most pre-existing model licences remain **UNVERIFIED**.

## 7. Reproduce the key checks

```bash
ai-studio calc "17*23+9"                       # 400
ai-studio calc '{"op":"solve","expr":"2*x+3=7","symbol":"x"}'
ai-studio codegen "Implement an LRUCache with O(1) get/put" \
  qwen3.8-9b-distill tests/codegen_lru_tests.py 2
ai-studio music start && ai-studio music "lo-fi piano" 10 8
~/AI-Studio/environments/math/bin/python -I ~/AI-Studio/tests/calc_cases.py
python3 -I ~/AI-Studio/tests/security_audit.py
bash ~/AI-Studio/tests/acceptance_v4.sh
```

## 8. Paths

| Artefact | Path |
|---|---|
| App | http://127.0.0.1:17801 |
| Reports | `~/AI-Studio/reports/` |
| Music outputs | `~/AI-Studio/outputs/music/` |
| Calc engine | `~/AI-Studio/scripts/calc_engine.py` |
| Codegen | `~/AI-Studio/scripts/codegen.sh`, `code_verify.py`, `sandbox_run.sh` |
| Gateway | `~/AI-Studio/scripts/gateway.py` |
| ACE-Step | `~/AI-Studio/ACE-Step-1.5`, `environments/acestep` |

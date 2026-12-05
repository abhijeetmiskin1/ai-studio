# Remaining Work (V4)

## 1. Needs your decision

| Item | Exact ask | Cost |
|---|---|---|
| Sound effects | Accept the Stability licence at the model page, then `hf auth login` locally; do **not** paste a token into chat | 3.49 GB |
| Music vocals/lyrics | Enable the auxiliary LM (`ACESTEP_INIT_LLM=auto`, `thinking=true`) or pass lyrics; it is downloaded (1.37 GB) but unused | memory + time |
| Cleanup | remove the unused 0.6B LM and the incomplete Tongyi cache | frees ~2.9 GB |
| Application firewall | System Settings → Network → Firewall | none |
| 14B tier | only if a specific capability gap appears; Q5 is 10.5 GB (over policy) | 10.5 GB |

## 2. Blocked by hardware

| Item | Why |
|---|---|
| 27B POWER mode | 20.97 GiB estimate; ~5–11 GB already in swap |
| Video (Wan 2.1 1.3B) | no headroom plus a second runtime |
| 3D (TRELLIS) | no verified Apple-Silicon path installed |
| Fine-tuning (QLoRA) | competes for the same 24 GB; disabled by default |

## 3. Partial

| Item | Working | Missing |
|---|---|---|
| Vantage | adapter exercised against the API incl. `calculate()` | not inside Vantage; no Vantage approval boundary |
| Music | text2music instrumental verified | lyrics/vocal mode; style/negative prompt untested |
| Code sandbox | network + home denied, writes confined | `/etc` readable; `sandbox-exec` is deprecated |
| Gateway | streaming, 401/429, lease, job record | not adopted by any client; `:1234` still a bypass |
| Vision | one synthetic image verified | broad evaluation, OCR, charts untested |
| RAG | cited answers, NOT_FOUND | incremental re-index on file change; O(n) cosine |
| Audio | 9 operations verified | waveform before/after not shown side-by-side |
| Dashboard | 16 sections, real controls | no multipart upload; CLI covers arbitrary files |
| `peak_memory_mb` | child RSS per second | under-reports engine memory for chat |

## 4. Not attempted

- Prefix caching, KV quantisation, speculative decoding, MTP, oMLX — none
  benchmarked, none claimed.
- Menu-bar companion; the AppleScript launcher is kept.
- MCP resources/prompts or HTTP transport; stdio tools only.
- Speech languages beyond English (selector exists; untested).
- Voice cloning (needs a Base model and authorised audio).
- Draw Things, DeepFilterNet, rembg, Real-ESRGAN.

## 5. Structural limitations worth knowing

1. `:1234` remains a scheduling bypass. The gateway is opt-in; clients must use
   it for admission and leases to apply.
2. `model_usage` cannot prove exclusive ownership of a shared model id. Set
   `unload_policy: never` if another app uses the same model.
3. The ACE-Step server has no authentication. It is loopback-only; start it on
   demand and stop it when finished.
4. Static code checks are heuristics; they cannot prove complexity or correctness.
5. The calculator is bounded by design (no arbitrary programs, no calculus over
   free-form input, 1–3 letter symbolic symbols).

## 6. Suggested next steps

1. Decide on sound effects (the only remaining capability blocked by licence).
2. Stop `ai-studio music` when not in use to reclaim several GB.
3. If you want the gateway to matter, point one client at 17807 and compare.
4. Add file-watch re-indexing if RAG becomes daily-use.

# Final Setup V2

Date: 2026-11-28
Machine: MacBook Pro 14" (Mac17,9), M5 Pro (18 cores), 24 GB unified memory, macOS 26.3
Workspace: `~/AI-Studio` · App: **http://127.0.0.1:17801** · CLI: `ai-studio`

## 1. What this pass added

V1 had working inference with a read-only status page. V2 turns it into a managed
application:

| Layer | V1 | V2 |
|---|---|---|
| Job handling | none | SQLite registry, 11 states, single worker, receipts |
| Resource control | documented policy | measured admission, single lock, pressure cancel |
| API | read-only status | 20 authenticated endpoints, token + CSRF |
| Dashboard | static page | interactive 15-section app |
| Image editing | absent | FLUX.2 Klein 4B, verified edit |
| RAG | embeddings only | ingest, hybrid retrieval, citations |
| Integrations | provider sample | MCP server, Vantage client, ActionMesh schema |
| Recovery | none | interrupted-job recovery, stale-lock reclaim |
| Launcher | CLI only | native `AI Studio.app`, no Electron |

## 2. Acceptance summary

`reports/ACCEPTANCE_RESULTS.json` — 28 checks: **26 PASS, 1 PARTIAL, 1 BLOCKED**.

- PASS includes: auth (401), CSRF (403), loopback bind, chat, structured JSON,
  image generation, **image editing**, TTS, audio playable, STT, audio processing,
  RAG with citations, MCP, memory admission refusal, queue enforcement, queued job
  completion, cancellation, model unload, external-workload protection, stop/restart,
  interrupted recovery, backup, health.
- PARTIAL #8 — coding correctness: functional LRU passes 8/8 but the O(1)
  requirement is not met by any 9B model. This is a model-quality finding, not an
  infrastructure failure.
- BLOCKED #14 — music: ACE-Step weights are not installed.

## 3. Verified end-to-end evidence

| Workflow | Evidence |
|---|---|
| Chat via queue | job `d6c91becf998` → `STUDIO_QUEUE_OK` |
| Image 512² | job `a86caa608289` → 274 KB PNG |
| Image edit (robot → white lab) | job `ee8664e9048c` → 512×512 PNG; border brightness 181→235; mean abs diff 63 |
| TTS | job `4b682c502221` → 24 kHz mono WAV |
| STT | job `fb8ec8d2f19c` → transcript of the TTS audio |
| RAG | job `4a000f6fa2a9` → 3 cited chunks, correct passage first |
| Cancel | job `cb37b93ed68b` → CANCELLED, lock released, no output |
| Queue | two images: A RUNNING + lock held, B QUEUED; B ran after A |
| Admission | 27B load → WAITING_FOR_MEMORY (21.5 GB estimate) |
| Recovery | RUNNING job → INTERRUPTED on worker restart |

## 4. Memory reality (unchanged, now enforced)

The machine runs with ~11 GB of swap in use because of the Android emulator,
Docker, Java and browsers. macOS reported 40–66 % free during the session.

- Admission is computed from macOS's own free percentage minus a 3 GB reserve.
- BALANCED target 10 GiB; ECO 5 GiB; CREATEIVE 10 GiB; POWER 16 GiB.
- The 27B is refused, correctly, rather than loaded into a thrashing machine.
- External models are never unloaded by the queue or by `ai-studio stop`.

## 5. Security posture

- API and UI: loopback only, bearer token (0600) → HttpOnly SameSite=Strict
  cookie, `X-Studio-Request` required on mutations, 256 KB body cap.
- No shell execution endpoint; worker uses fixed argv + validated arguments.
- Outputs served with `O_NOFOLLOW`; RAG confined to `$HOME` with a deny-list.
- No secrets in logs (scanned). No startup agents. No cloud calls.
- Application firewall: still **disabled** at OS level; a macOS settings change,
  left to you.

## 6. Corrections to V1

1. V1 claimed nothing outside `~/AI-Studio` changed. Installing Kokoro's
   dependencies did modify the existing MLX-Audio uv environment (+53 packages,
   torch 599 MB). Recorded, with freeze snapshots, and Qwen3-TTS re-verified.
2. V1's admission reserve was too conservative (654 MB usable). Replaced with a
   free-percentage model that matches observed behaviour.
3. V1's dashboard on :17800 is superseded by the authenticated app on :17801.
   The old static server can be stopped with `ai-studio stop`.

## 7. Paths

| Artefact | Path |
|---|---|
| App | http://127.0.0.1:17801 |
| Token | `~/AI-Studio/config/api_token` (0600) |
| Launcher | `~/Applications/AI Studio.app` |
| Registry | `~/AI-Studio/registry/studio.db` |
| Outputs | `~/AI-Studio/outputs/{images,audio,chat,documents}` |
| Receipts | `~/AI-Studio/outputs/receipts/` |
| MCP | `~/AI-Studio/integrations/mcp/` |
| Vantage | `~/AI-Studio/integrations/vantage/` |
| ActionMesh schema | `~/AI-Studio/integrations/actionmesh/` |
| Reports | `~/AI-Studio/reports/` |

## 8. Daily use

```bash
ai-studio token     # once
open ~/Applications/"AI Studio.app"
```

Or `ai-studio start`, then http://127.0.0.1:17801. `ai-studio status` gives the
same information in the terminal. See `DAILY_USER_GUIDE.md`.

## 9. Honest limitations

- Music and video/3D are not available (no approved weights).
- 27B cannot run alongside a normal macOS working set on 24 GB.
- Coding quality from the 9B models is functional but misses complexity
  constraints; do not trust them with algorithmic requirements unchecked.
- RAG is O(n) cosine over a collection; fine for hundreds of chunks.
- Vantage adapter is a library, not exercised inside Vantage.
- Visual quality of generated/edited images needs human review.

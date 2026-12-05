# Performance V2

Two things changed since V1: everything now goes through the queue, and the
queue adds measurable overhead worth stating explicitly.

## 1. Queue job timings (measured from the registry)

| Capability | Wall time | Peak child RSS | Notes |
|---|---:|---:|---|
| mode_set | 1 s | — | pure config write |
| chat (9B, cold JIT load) | 7.0 s | 4 MB | child is curl; engine memory separate |
| tts (Qwen3-TTS) | 7.0 s | 1 718 MB | includes model load |
| stt (Whisper turbo) | 7.0 s | 2 020 MB | includes model load |
| rag_ingest (4 chunks) | 13.0 s | — | 4 embedding calls |
| rag_query (k=3) | 3.0 s | 23 MB | 1 embedding + cosine + FTS |
| image 512² | 17 s (warm) | 3 408 MB | first image 74 s incl. model load + memory wait |
| image 768² | 31 s | 3 712 MB | |
| image 1024² (cancelled mid-run) | 5 s to cancel | 232 MB | kill confirmed, lock released |

The 74 s first image reflects cold model load plus an admission wait, not slow
inference. Warm generation matches V1 (4 s at 512² pure, 13 s at 768², 21 s at
1024²); the queue adds 1–2 s of polling granularity.

## 2. Admission and lock overhead

- Memory probe: reads `vm_stat`, `memory_pressure`, `sysctl` once per job and
  once per second during a run. Negligible (<50 ms).
- Lock acquisition: one `mkdir` + 3-line write.
- Cancellation latency: ≤1 s poll + up to 2 s SIGTERM grace.

## 3. LLM throughput (unchanged from V1, re-verified)

| Model | tok/s | TTFT |
|---|---:|---:|
| qwen3.8-9b-distill | 46.96 | 0.178 s |
| qwen3.5-9b-heretic | 46.15 | 0.183 s |
| qwen3.8-9b-distill-uncensored-heretic | 47.89 | 0.268 s |

Reasoning off remains the single biggest lever: `reasoning_effort:none` turns a
64-token empty answer into a 3-token correct one.

## 4. Image

| Resolution | Pure generation (V1) | Peak MLX |
|---|---:|---:|
| 512² | 4 s | 4.52 GB |
| 768² | 13 s | 4.45 GB |
| 1024² | 21 s | 4.41 GB |

Queue-run peaks (child RSS) are lower than MLX peaks because MLX allocates inside
the Python process; both are reported, neither is misrepresented as the other.

## 5. RAG

- Ingestion: ~3 s per chunk including one embedding round-trip.
- Query: 3 s for a 4-chunk collection; the design is O(n) cosine over the
  collection, fine for hundreds of chunks, not millions.
- Retrieval quality check: query "How much memory does the 27B model need?"
  returned the correct source passage first (semantic 0.59 + keyword bonus).

## 6. Memory behaviour under the manager

| Point | free % | swap used | admission |
|---|---:|---:|---:|
| Session start | 33 | 5.1 GB | — |
| After model load/unload cycles | 30 | 10.5 GB | — |
| With external mist-8b loaded | 39–40 | 11.3 GB | 6 758 MB |
| During two queued image jobs | 50 | — | 9 216 MB |

Admission tracked reality: 27B (21.5 GB estimate) was refused; 5 GB image work
was admitted when free% recovered.

## 7. Not measured in V2

- Sustained throughput over >10 minutes.
- KV-cache quantisation, speculative decoding, MTP, prefix caching.
- MLX NAX vs llama.cpp on identical weights.
- Cold-boot load times.

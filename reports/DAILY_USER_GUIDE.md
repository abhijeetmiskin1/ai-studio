# Daily User Guide (V4)

## Start

```bash
ai-studio token            # once; paste into the app
open ~/Applications/"AI Studio.app"
```

App: **http://127.0.0.1:17801**. `ai-studio status` gives the same state in a
terminal.

## New in V4

### Exact calculations (no model involved)

```bash
ai-studio calc "17*23+9"                       # 400
ai-studio calc "20% of 50"                     # 10
ai-studio calc "5 km to miles"
ai-studio calc "72 F to C"
ai-studio calc "0xFF + 1"
ai-studio calc '{"op":"solve","expr":"2*x+3=7","symbol":"x"}'
ai-studio calc '{"op":"stats","values":[1,2,3,4]}'
```

In the UI, the **Calculator** page does the same. In **Chat**, if your message
contains arithmetic, the app computes it first and shows `Verified by
calculator: … = 400` above the model's explanation. The model cannot override the
verified number.

### Verified code generation

```bash
ai-studio codegen "Implement an LRUCache with O(1) get/put. Standard library only." \
  qwen3.8-9b-distill tests/codegen_lru_tests.py 2
```

The model writes code, static checks reject forbidden imports and obvious O(n)
patterns, tests run in a sandbox (no network, no home reads), and up to two
repairs are attempted. The report says `passed:true|false` and lists limits.

### Music (ACE-Step)

```bash
ai-studio music start                 # server on 127.0.0.1:8001
ai-studio music "lo-fi instrumental, warm piano, 80 bpm" 15 8
ai-studio music stop                  # frees ~5 GB
```

The Music page enables itself when the service is healthy; otherwise it shows the
start command. Only text2music (instrumental) is verified; lyrics/vocal mode
needs the auxiliary LM and was not tested.

### Managed gateway (optional)

```bash
ai-studio gateway start    # http://127.0.0.1:17807/v1
ai-studio gateway stop
```

Use it from clients you want scheduled. It requires the same bearer token and
returns 429 while a heavy job holds the lock. Plain `:1234` still works but
bypasses scheduling.

### Audio tools

Voice Studio → Audio tools: normalise, trim silence, denoise, split, resample,
convert, extract from video, waveform, merge. All operate on files already in
`outputs/`.

## Everyday

| Task | Where |
|---|---|
| Chat | Chat (reasoning `none`) |
| Exact maths | Calculator, or just ask in Chat |
| Image | Images |
| Edit image | Image Editor |
| Speech | Voice Studio |
| Transcribe | Transcription or `ai-studio transcribe <file> en` |
| Music | Music (after `ai-studio music start`) |
| Notes search | Documents → Search / Grounded answer |
| Code | `ai-studio codegen` |
| Models | Models page or `ai-studio models …` |

## Reading the queue

- `WAITING_FOR_MEMORY` — the reason and a retry time are shown; free RAM.
- `WAITING_FOR_LEASE` — a recent request used that model; it retries in ≤30 s.
- `FAILED` — the error is shown; nothing is retried forever.

## Rules of thumb

1. One heavy task at a time.
2. Stop the music server when finished; it holds several GB.
3. Trust the calculator over any model for numbers.
4. Treat generated code as reviewed only after the sandbox report says `passed`.
5. Everything is loopback; nothing leaves the machine.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Music button disabled | `ai-studio music start` |
| "calc service unavailable" | `ai-studio calc-service start` |
| 421 from browser | use `127.0.0.1:17801` |
| Gateway 429 | wait for the running job to finish |
| Job stuck | `ai-studio worker restart` (stop then start) |

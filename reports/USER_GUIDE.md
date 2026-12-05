# User Guide — everyday use

## Start and stop

```bash
ai-studio start                 # LM Studio server + dashboard on loopback
ai-studio dashboard             # start + open http://127.0.0.1:17800
ai-studio status                # memory, swap, disk, server, loaded models
ai-studio stop                  # stops dashboard only; leaves LM Studio server up
ai-studio stop --unload-external  # also unloads models and stops the LM Studio server
```

`ai-studio` lives at `~/.local/bin/ai-studio`. `stop` never touches apps you launched unless you pass `--unload-external`.

## Talk to a model

```bash
curl -s http://127.0.0.1:1234/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"qwen3.8-9b-distill",
       "messages":[{"role":"user","content":"Explain unified memory in two sentences."}],
       "reasoning_effort":"none","max_tokens":300}'
```

Always set `"reasoning_effort":"none"` for everyday work. Without it the model may spend the entire output budget thinking and return nothing.

## Load a model with the right settings

```bash
lms load qwen3.8-9b-distill -c 8192 --parallel 1 --gpu max --ttl 600 -y
lms ps
lms unload --all
```

Never load the 27B unless you have freed memory first (quit the emulator, Docker and heavy browsers). Even then it is expected to refuse: it needs ~21 GiB.

## Generate an image

```bash
HF_HUB_OFFLINE=1 mflux-generate-z-image-turbo \
  --model mflux-community/z-image-turbo-mflux-q4 --base-model z-image-turbo \
  --prompt "a small research robot on a lab bench, natural light" \
  --width 1024 --height 1024 --steps 8 --seed 42 --low-ram \
  --output ~/AI-Studio/outputs/images/robot.png
```

1024×1024 took 21 s and ~4.4 GB. Use `--seed` to make results repeatable.

## Speak

```bash
~/.local/share/uv/tools/mlx-audio/bin/python -m mlx_audio.tts.generate \
  --model mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit \
  --text "Hello from the studio." --voice serena \
  --output_path ~/AI-Studio/outputs/audio --file_prefix hello
```

## Transcribe

```bash
~/.local/share/uv/tools/mlx-audio/bin/python -m mlx_audio.stt.generate \
  --model mlx-community/whisper-large-v3-turbo-asr-fp16 \
  --audio ~/AI-Studio/outputs/audio/hello_000.wav \
  --output-path ~/AI-Studio/outputs/audio/hello-transcript --format txt --language en
```

## Modes

```bash
ai-studio mode eco        # 4K context, minimal
ai-studio mode balanced   # default
ai-studio mode power      # 27B intent; will refuse if headroom is short
ai-studio mode creative   # unload LLMs before media work
```

## Housekeeping

```bash
ai-studio storage            # what is using disk
ai-studio cleanup --dry-run  # preview prunable HF data (deletes nothing)
ai-studio models verify      # checksum-verify cached HF models
ai-studio benchmark          # load + run the LLM benchmark
ai-studio logs 40            # recent transaction log
ai-studio backup             # archive config/registry/scripts
```

## Rules of thumb

1. One heavy job at a time. Do not run image generation while loading a 27B.
2. Keep `reasoning_effort: none` unless you deliberately want deep thinking.
3. Watch `ai-studio status`: if swap is climbing and memory free is under ~20 %, stop the job.
4. Do not delete models without checking `MODEL_COMPARISON.md` — the two 27B files are different models.
5. Everything is loopback. There is no remote access, by design.

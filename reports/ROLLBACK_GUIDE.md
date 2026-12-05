# Rollback Guide

## 1. What V3 changed

- Added tables `model_leases`, `model_usage`; added columns `attempts`,
  `next_attempt_at`, `wait_reason`, `lease_id` to `jobs`
  (`scripts/studio_schema_v3.sql`, applied by `scripts/migrate_v3.sh`).
- New/changed scripts: `job-worker` (leases, backoff, unload policy),
  `studio-lib.sh` (telemetry, lease helpers), `studio_db.py` (lease/usage),
  `studio_api.py` (Host/Origin, new endpoints), `ui/index.html`, `rag.py`
  (`answer`), `router.py`, `audio_tools.sh`, `tests/*`.
- Downloads: ACE-Step 1.5 turbo MLX (4.8 GB), FLUX.2 Klein Q4 (4.6 GB).

Nothing outside `~/AI-Studio`, `~/.local/bin/ai-studio` and the Hugging Face
cache was touched.

## 2. Backup and restore

```bash
ai-studio backup
ai-studio rollback        # prompts, restores config/registry/scripts
```

The archive contains `config/`, `registry/` and `scripts/`. It does **not**
contain models or outputs.

## 3. Schema rollback

SQLite cannot drop a column; the V3 columns are additive and harmless to V2 code
if you restore older scripts. If you truly need the pre-V3 schema:

```bash
ai-studio stop
cp ~/AI-Studio/registry/studio.db ~/AI-Studio/backups/studio.db.bak
sqlite3 ~/AI-Studio/registry/studio.db "DROP TABLE IF EXISTS model_leases; DROP TABLE IF EXISTS model_usage;"
# leftover job columns are ignored by older code
```

## 4. Remove the music model (frees 4.8 GB)

It cannot be used by the current runtime; keep it only if you plan to add an
ACE-Step backend.

```bash
hf cache rm model/mlx-community/ACE-Step-1.5-turbo-bf16 --dry-run
hf cache rm model/mlx-community/ACE-Step-1.5-turbo-bf16
```

## 5. Full removal

```bash
ai-studio stop
lms server stop
rm ~/.local/bin/ai-studio
rm -rf ~/AI-Studio
rm -rf ~/Applications/"AI Studio.app"
```

Models remain in `~/.lmstudio/models` and `~/.cache/huggingface` until removed
deliberately.

## 6. Verify a rollback

```bash
ai-studio doctor
ai-studio status
curl -s http://127.0.0.1:17801/healthz
```

Expected: SIP/FileVault OK, worker running, healthz `{"ok":true}`.

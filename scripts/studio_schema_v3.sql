-- V3 migration: model leases, usage telemetry, job backoff.
-- ALTER statements are applied idempotently by scripts/migrate_v3.sh, which
-- ignores "duplicate column name" errors.

ALTER TABLE jobs ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0;
ALTER TABLE jobs ADD COLUMN next_attempt_at TEXT;
ALTER TABLE jobs ADD COLUMN wait_reason TEXT;
ALTER TABLE jobs ADD COLUMN lease_id TEXT;

CREATE TABLE IF NOT EXISTS model_leases (
  id TEXT PRIMARY KEY,
  model TEXT NOT NULL,
  job_id TEXT,
  owner TEXT NOT NULL DEFAULT 'studio',
  acquired_at TEXT NOT NULL,
  renewed_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'active',
  note TEXT
);

CREATE TABLE IF NOT EXISTS model_usage (
  model TEXT PRIMARY KEY,
  last_used_at TEXT,
  last_job_id TEXT,
  peak_memory_mb INTEGER,
  load_count INTEGER DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_leases_model ON model_leases(model);
CREATE INDEX IF NOT EXISTS idx_leases_state ON model_leases(state);
CREATE INDEX IF NOT EXISTS idx_jobs_next ON jobs(state, next_attempt_at);

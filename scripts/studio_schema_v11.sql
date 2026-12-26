-- V1.1 migration: persistent usage ledger and named API clients.
-- Additive only; applied idempotently by scripts/migrate_v11.sh.

ALTER TABLE jobs ADD COLUMN client TEXT;

CREATE TABLE IF NOT EXISTS usage_events (
  id TEXT PRIMARY KEY,
  job_id TEXT,
  started_at TEXT NOT NULL,
  completed_at TEXT,
  model TEXT,
  instance TEXT,
  runtime TEXT,
  capability TEXT,
  client TEXT,
  source TEXT,
  status TEXT,
  input_tokens INTEGER,
  output_tokens INTEGER,
  reasoning_tokens INTEGER,
  cached_tokens INTEGER,
  total_tokens INTEGER,
  ttft_ms INTEGER,
  queue_ms INTEGER,
  load_ms INTEGER,
  infer_ms INTEGER,
  e2e_ms INTEGER,
  tps REAL,
  prompt_tps REAL,
  est_mem_mb INTEGER,
  peak_mem_mb INTEGER,
  error_category TEXT,
  cancelled INTEGER DEFAULT 0,
  measurement TEXT,
  meta_json TEXT
);

CREATE TABLE IF NOT EXISTS api_clients (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  token_sha256 TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  last_used_at TEXT,
  revoked INTEGER NOT NULL DEFAULT 0,
  note TEXT
);

CREATE INDEX IF NOT EXISTS idx_usage_started ON usage_events(started_at);
CREATE INDEX IF NOT EXISTS idx_usage_model ON usage_events(model);
CREATE INDEX IF NOT EXISTS idx_usage_client ON usage_events(client);
CREATE INDEX IF NOT EXISTS idx_usage_capability ON usage_events(capability);
CREATE INDEX IF NOT EXISTS idx_usage_status ON usage_events(status);
CREATE INDEX IF NOT EXISTS idx_usage_job ON usage_events(job_id);
CREATE INDEX IF NOT EXISTS idx_clients_hash ON api_clients(token_sha256);

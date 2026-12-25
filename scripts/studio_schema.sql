-- Complete AI Studio SQLite schema (idempotent for fresh multi-user installs)

CREATE TABLE IF NOT EXISTS jobs (
  id TEXT PRIMARY KEY,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  capability TEXT NOT NULL,
  state TEXT NOT NULL,
  model TEXT,
  owner TEXT NOT NULL DEFAULT 'studio',
  payload_b64 TEXT,
  output_path TEXT,
  est_memory_mb INTEGER,
  peak_memory_mb INTEGER,
  error TEXT,
  receipt_file TEXT,
  pid INTEGER,
  cancel_requested INTEGER NOT NULL DEFAULT 0
, attempts INTEGER NOT NULL DEFAULT 0, next_attempt_at TEXT, wait_reason TEXT, lease_id TEXT, client TEXT, idempotency_key TEXT);

CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  job_id TEXT,
  at TEXT NOT NULL,
  kind TEXT NOT NULL,
  detail TEXT
);

CREATE TABLE IF NOT EXISTS approvals (
  id TEXT PRIMARY KEY,
  job_id TEXT,
  reason TEXT,
  created_at TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending'
);

CREATE TABLE IF NOT EXISTS models (
  id TEXT PRIMARY KEY,
  source TEXT,
  format TEXT,
  quant TEXT,
  size_bytes INTEGER,
  license TEXT,
  revision TEXT,
  verified INTEGER DEFAULT 0,
  updated_at TEXT
);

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

CREATE TABLE IF NOT EXISTS api_clients (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  token_sha256 TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  last_used_at TEXT,
  revoked INTEGER NOT NULL DEFAULT 0,
  note TEXT
, scopes TEXT NOT NULL DEFAULT '*');

CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER);

CREATE TABLE IF NOT EXISTS gw_output (job_id TEXT PRIMARY KEY, body BLOB, at TEXT);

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

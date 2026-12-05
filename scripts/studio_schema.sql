PRAGMA journal_mode=WAL;
PRAGMA busy_timeout=15000;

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
);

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

CREATE INDEX IF NOT EXISTS idx_jobs_state ON jobs(state);
CREATE INDEX IF NOT EXISTS idx_events_job ON events(job_id);

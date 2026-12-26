ALTER TABLE api_clients ADD COLUMN scopes TEXT NOT NULL DEFAULT '*';
ALTER TABLE jobs ADD COLUMN idempotency_key TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_jobs_client_idem ON jobs(client, idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_jobs_client_created ON jobs(client, created_at);

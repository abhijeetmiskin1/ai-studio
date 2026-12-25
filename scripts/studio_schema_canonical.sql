-- Canonical AI Studio SQLite Schema Reference (auto-exported read-only from registry/studio.db)
-- Excludes FTS5 auto-generated shadow tables so script executes cleanly on a fresh database.
PRAGMA foreign_keys = ON;
PRAGMA user_version = 16;

CREATE TABLE IF NOT EXISTS api_clients (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  token_sha256 TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  last_used_at TEXT,
  revoked INTEGER NOT NULL DEFAULT 0,
  note TEXT
, scopes TEXT NOT NULL DEFAULT '*');

CREATE TABLE IF NOT EXISTS approvals (
  id TEXT PRIMARY KEY,
  job_id TEXT,
  reason TEXT,
  created_at TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending'
);

CREATE TABLE IF NOT EXISTS chunks(id INTEGER PRIMARY KEY AUTOINCREMENT, doc_id INTEGER NOT NULL, ordinal INTEGER NOT NULL, text TEXT NOT NULL, emb BLOB);

CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(text);

CREATE TABLE IF NOT EXISTS comfy_engines (
    id TEXT PRIMARY KEY DEFAULT 'local-default',
    base_url TEXT NOT NULL,
    install_mode TEXT,
    status TEXT NOT NULL DEFAULT 'offline',
    device_name TEXT,
    vram_total_mb INTEGER,
    vram_free_mb INTEGER,
    comfy_version TEXT,
    python_version TEXT,
    allow_remote INTEGER NOT NULL DEFAULT 0,
    last_probe_at TEXT
);

CREATE TABLE IF NOT EXISTS comfy_jobs (
    id TEXT PRIMARY KEY,
    engine_id TEXT NOT NULL REFERENCES comfy_engines(id),
    template_id TEXT REFERENCES comfy_templates(id),
    modality TEXT NOT NULL,
    comfy_prompt_id TEXT,
    client_id TEXT NOT NULL,
    status TEXT NOT NULL,
    progress_pct REAL DEFAULT 0.0,
    current_node TEXT,
    params_json TEXT,
    outputs_json TEXT,
    error_json TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TEXT
);

CREATE TABLE IF NOT EXISTS comfy_templates (
    id TEXT PRIMARY KEY,
    modality TEXT NOT NULL CHECK (modality IN ('image', 'video', 'audio', '3d')),
    name TEXT NOT NULL,
    description TEXT,
    workflow_api_json TEXT NOT NULL,
    parameters_schema_json TEXT NOT NULL,
    required_nodes_json TEXT NOT NULL,
    required_models_json TEXT NOT NULL,
    min_unified_mem_gb INTEGER DEFAULT 16,
    is_builtin INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS dataset_splits (
    dataset_id TEXT NOT NULL REFERENCES datasets(dataset_id) ON DELETE CASCADE,
    split_name TEXT NOT NULL,
    num_rows INTEGER NOT NULL DEFAULT 0,
    num_bytes INTEGER NOT NULL DEFAULT 0,
    file_sha256 TEXT,
    preview_json TEXT,
    PRIMARY KEY (dataset_id, split_name)
);

CREATE TABLE IF NOT EXISTS datasets (
    dataset_id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    source_type TEXT NOT NULL CHECK (source_type IN ('hf_hub', 'local_file', 'local_dir')),
    source_uri TEXT NOT NULL,
    hf_config TEXT,
    hf_revision_sha TEXT,
    content_sha256 TEXT NOT NULL,
    format TEXT NOT NULL,
    modality TEXT NOT NULL,
    schema_json TEXT NOT NULL,
    license TEXT,
    is_gated INTEGER NOT NULL DEFAULT 0,
    total_rows INTEGER NOT NULL DEFAULT 0,
    total_bytes INTEGER NOT NULL DEFAULT 0,
    local_cache_path TEXT,
    imported_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS documents(id INTEGER PRIMARY KEY AUTOINCREMENT, collection TEXT NOT NULL, path TEXT NOT NULL, sha256 TEXT NOT NULL, size INTEGER, nchunks INTEGER, added_at TEXT, UNIQUE(collection,sha256));

CREATE TABLE IF NOT EXISTS eval_results (
    result_id TEXT PRIMARY KEY,
    run_id TEXT NOT NULL REFERENCES eval_runs(run_id) ON DELETE CASCADE,
    sample_id TEXT NOT NULL,
    prompt_variant TEXT,
    passed INTEGER NOT NULL,
    score REAL,
    scorer_name TEXT,
    latency_ms REAL,
    input_tokens INTEGER,
    output_tokens INTEGER,
    error_message TEXT,
    trace_id TEXT,
    metadata_json TEXT
);

CREATE TABLE IF NOT EXISTS eval_runs (
    run_id TEXT PRIMARY KEY,
    framework TEXT NOT NULL CHECK (framework IN ('inspect_ai', 'promptfoo', 'studio_native')),
    suite_name TEXT NOT NULL,
    suite_type TEXT NOT NULL,
    model_id TEXT NOT NULL,
    endpoint_url TEXT NOT NULL,
    hardware_json TEXT,
    git_sha TEXT,
    status TEXT NOT NULL,
    started_at TEXT NOT NULL,
    completed_at TEXT,
    pass_rate REAL,
    mean_score REAL,
    total_samples INTEGER DEFAULT 0,
    passed_samples INTEGER DEFAULT 0,
    failed_samples INTEGER DEFAULT 0,
    total_tokens INTEGER DEFAULT 0,
    p50_latency_ms REAL,
    p95_latency_ms REAL,
    raw_artifact_path TEXT,
    config_json TEXT,
    error_message TEXT
);

CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  job_id TEXT,
  at TEXT NOT NULL,
  kind TEXT NOT NULL,
  detail TEXT
);

CREATE TABLE IF NOT EXISTS experiments (
    experiment_id TEXT PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    project TEXT NOT NULL DEFAULT 'ai-studio',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tags_json TEXT,
    mlflow_experiment_id TEXT
);

CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER);

CREATE TABLE IF NOT EXISTS gw_output (job_id TEXT PRIMARY KEY, body BLOB, at TEXT);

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

CREATE TABLE IF NOT EXISTS mcp_audit_log (
    id TEXT PRIMARY KEY,
    server_id TEXT NOT NULL,
    method TEXT NOT NULL,
    target TEXT NOT NULL,
    args_sha256 TEXT NOT NULL,
    args_redacted_json TEXT,
    policy_decision TEXT NOT NULL,
    approval_token TEXT,
    approval_expires_at TEXT,
    status TEXT NOT NULL,
    duration_ms INTEGER,
    error_message TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS mcp_capabilities (
    server_id TEXT NOT NULL REFERENCES mcp_servers(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('tool', 'resource', 'resource_template', 'prompt')),
    name_or_uri TEXT NOT NULL,
    title TEXT,
    description TEXT,
    input_schema_json TEXT,
    output_schema_json TEXT,
    annotations_json TEXT,
    mime_type TEXT,
    fetched_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (server_id, kind, name_or_uri)
);

CREATE TABLE IF NOT EXISTS mcp_policies (
    id TEXT PRIMARY KEY,
    server_id TEXT NOT NULL REFERENCES mcp_servers(id) ON DELETE CASCADE,
    capability_kind TEXT NOT NULL CHECK (capability_kind IN ('tool', 'resource')),
    pattern TEXT NOT NULL,
    decision TEXT NOT NULL CHECK (decision IN ('allow', 'prompt', 'deny')),
    max_calls_per_min INTEGER DEFAULT 30,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS mcp_servers (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    transport TEXT NOT NULL CHECK (transport IN ('stdio', 'streamable_http')),
    protocol_version TEXT,
    command_json TEXT,
    env_keys_json TEXT,
    working_dir TEXT,
    endpoint_url TEXT,
    auth_mode TEXT NOT NULL DEFAULT 'none',
    trust_tier TEXT NOT NULL DEFAULT 'community',
    approved INTEGER NOT NULL DEFAULT 0,
    enabled INTEGER NOT NULL DEFAULT 0,
    timeout_ms INTEGER NOT NULL DEFAULT 30000,
    health_status TEXT NOT NULL DEFAULT 'unknown',
    last_health_at TEXT,
    last_error TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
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

CREATE TABLE IF NOT EXISTS otel_export_queue (
    trace_id TEXT PRIMARY KEY REFERENCES otel_traces(trace_id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending',
    attempts INTEGER DEFAULT 0,
    last_error TEXT,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS otel_spans (
    span_id TEXT PRIMARY KEY,
    trace_id TEXT NOT NULL REFERENCES otel_traces(trace_id) ON DELETE CASCADE,
    parent_span_id TEXT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    span_type TEXT NOT NULL,
    started_at_ns INTEGER NOT NULL,
    ended_at_ns INTEGER,
    duration_ms REAL,
    status_code TEXT NOT NULL,
    status_message TEXT,
    model_id TEXT,
    input_tokens INTEGER,
    output_tokens INTEGER,
    attributes_json TEXT NOT NULL,
    events_json TEXT
);

CREATE TABLE IF NOT EXISTS otel_traces (
    trace_id TEXT PRIMARY KEY,
    session_id TEXT,
    source TEXT NOT NULL,
    user_request_preview TEXT,
    selected_model_id TEXT,
    endpoint_url TEXT,
    status TEXT NOT NULL,
    started_at_ns INTEGER NOT NULL,
    ended_at_ns INTEGER,
    duration_ms REAL,
    total_input_tokens INTEGER DEFAULT 0,
    total_output_tokens INTEGER DEFAULT 0,
    error_type TEXT,
    outcome TEXT,
    attributes_json TEXT
);

CREATE TABLE IF NOT EXISTS training_artifacts (
    artifact_id TEXT PRIMARY KEY,
    run_id TEXT NOT NULL REFERENCES training_runs(run_id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    local_path TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS training_metrics (
    run_id TEXT NOT NULL REFERENCES training_runs(run_id) ON DELETE CASCADE,
    step INTEGER NOT NULL,
    epoch REAL,
    key TEXT NOT NULL,
    value REAL NOT NULL,
    recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS training_runs (
    run_id TEXT PRIMARY KEY,
    experiment_id TEXT NOT NULL REFERENCES experiments(experiment_id) ON DELETE CASCADE,
    backend TEXT NOT NULL CHECK (backend IN ('mlx_local', 'kaggle_trl', 'kaggle_unsloth')),
    status TEXT NOT NULL CHECK (status IN ('queued', 'validating', 'running', 'completed', 'failed', 'cancelled')),
    base_model_id TEXT NOT NULL,
    dataset_id TEXT REFERENCES datasets(dataset_id),
    dataset_sha256 TEXT,
    config_json TEXT NOT NULL,
    hardware_json TEXT,
    started_at TEXT NOT NULL,
    ended_at TEXT,
    kaggle_kernel_ref TEXT,
    mlflow_run_id TEXT,
    error_message TEXT
);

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

CREATE INDEX IF NOT EXISTS idx_clients_hash ON api_clients(token_sha256);

CREATE INDEX IF NOT EXISTS idx_eval_results_run ON eval_results(run_id);

CREATE INDEX IF NOT EXISTS idx_eval_runs_model_suite ON eval_runs(model_id, suite_name, started_at DESC);

CREATE INDEX IF NOT EXISTS idx_events_job ON events(job_id);

CREATE INDEX IF NOT EXISTS idx_jobs_client_created ON jobs(client, created_at);

CREATE UNIQUE INDEX IF NOT EXISTS idx_jobs_client_idem ON jobs(client, idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_jobs_next ON jobs(state, next_attempt_at);

CREATE INDEX IF NOT EXISTS idx_jobs_state ON jobs(state);

CREATE INDEX IF NOT EXISTS idx_leases_model ON model_leases(model);

CREATE INDEX IF NOT EXISTS idx_leases_state ON model_leases(state);

CREATE INDEX IF NOT EXISTS idx_mcp_audit_server_time ON mcp_audit_log(server_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_otel_spans_trace ON otel_spans(trace_id, started_at_ns);

CREATE INDEX IF NOT EXISTS idx_otel_traces_time ON otel_traces(started_at_ns DESC);

CREATE INDEX IF NOT EXISTS idx_training_metrics_run_key ON training_metrics(run_id, key, step);

CREATE INDEX IF NOT EXISTS idx_usage_capability ON usage_events(capability);

CREATE INDEX IF NOT EXISTS idx_usage_client ON usage_events(client);

CREATE INDEX IF NOT EXISTS idx_usage_job ON usage_events(job_id);

CREATE INDEX IF NOT EXISTS idx_usage_model ON usage_events(model);

CREATE INDEX IF NOT EXISTS idx_usage_started ON usage_events(started_at);

CREATE INDEX IF NOT EXISTS idx_usage_status ON usage_events(status);

CREATE TABLE IF NOT EXISTS device_pairings (
    code_sha256 TEXT PRIMARY KEY,
    pairing_id TEXT NOT NULL UNIQUE,
    device_name TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'unknown',
    app_name TEXT NOT NULL DEFAULT 'client',
    scopes TEXT NOT NULL,
    rate_limit_rpm INTEGER NOT NULL DEFAULT 60,
    expires_at TEXT NOT NULL,
    claimed_at TEXT,
    claimed_client_id TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS client_devices (
    client_id TEXT PRIMARY KEY,
    device_id TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'unknown',
    app_name TEXT NOT NULL DEFAULT 'client',
    credential_id TEXT NOT NULL,
    expires_at TEXT,
    rate_limit_rpm INTEGER NOT NULL DEFAULT 60,
    last_ip TEXT,
    rotated_at TEXT,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_client_devices_device ON client_devices(device_id);

CREATE TABLE IF NOT EXISTS media_assets (
    asset_id TEXT PRIMARY KEY,
    owner_client_id TEXT NOT NULL,
    owner_client_name TEXT NOT NULL,
    sharing_scope TEXT NOT NULL DEFAULT 'private' CHECK (sharing_scope IN ('private', 'shared', 'studio')),
    filename TEXT NOT NULL,
    rel_path TEXT NOT NULL UNIQUE,
    modality TEXT NOT NULL CHECK (modality IN ('image', 'video', 'audio', 'document', 'artifact')),
    mime_type TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    sha256 TEXT NOT NULL,
    width INTEGER,
    height INTEGER,
    duration_s REAL,
    model_id TEXT,
    provider TEXT,
    job_id TEXT,
    request_id TEXT,
    tags_json TEXT NOT NULL DEFAULT '[]',
    collection TEXT NOT NULL DEFAULT 'default',
    favorite INTEGER NOT NULL DEFAULT 0,
    deleted INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_media_assets_owner ON media_assets(owner_client_id, deleted, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_media_assets_modality ON media_assets(modality, deleted, created_at DESC);

CREATE TABLE IF NOT EXISTS request_logs (
    request_id TEXT PRIMARY KEY,
    client_id TEXT NOT NULL,
    client_name TEXT NOT NULL,
    device_id TEXT,
    app_name TEXT,
    platform TEXT,
    credential_id TEXT,
    source_ip TEXT,
    method TEXT NOT NULL,
    endpoint TEXT NOT NULL,
    requested_model TEXT,
    selected_model TEXT,
    provider TEXT,
    task_type TEXT,
    job_id TEXT,
    asset_ids_json TEXT NOT NULL DEFAULT '[]',
    status_code INTEGER,
    status TEXT NOT NULL,
    queue_ms INTEGER,
    exec_ms INTEGER,
    input_tokens INTEGER,
    output_tokens INTEGER,
    bytes_in INTEGER,
    bytes_out INTEGER,
    error_code TEXT,
    cancelled INTEGER NOT NULL DEFAULT 0,
    started_at TEXT NOT NULL,
    finished_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_request_logs_time ON request_logs(started_at DESC);
CREATE INDEX IF NOT EXISTS idx_request_logs_client ON request_logs(client_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_request_logs_model ON request_logs(selected_model, started_at DESC);

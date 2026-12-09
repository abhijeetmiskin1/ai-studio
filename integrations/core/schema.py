#!/usr/bin/env python3
"""Additive SQLite schema for AI Studio Next-Gen Integrations.

Extends the canonical `registry/studio.db` (WAL mode, foreign keys on) without
duplicating databases, model registries, or event pipelines.
"""
from __future__ import annotations

import os
import sqlite3
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
DEFAULT_DB_PATH = Path(
    os.environ.get("STUDIO_REGISTRY_DB", str(STUDIO_ROOT / "registry" / "studio.db"))
)

SCHEMA_SQL = """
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

CREATE TABLE IF NOT EXISTS mcp_capabilities (
    server_id TEXT NOT NULL REFERENCES mcp_servers(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('tool', 'resource', 'resource_template')),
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
CREATE INDEX IF NOT EXISTS idx_mcp_audit_server_time ON mcp_audit_log(server_id, created_at DESC);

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
CREATE INDEX IF NOT EXISTS idx_eval_runs_model_suite ON eval_runs(model_id, suite_name, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_eval_results_run ON eval_results(run_id);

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

CREATE TABLE IF NOT EXISTS otel_export_queue (
    trace_id TEXT PRIMARY KEY REFERENCES otel_traces(trace_id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending',
    attempts INTEGER DEFAULT 0,
    last_error TEXT,
    updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_otel_spans_trace ON otel_spans(trace_id, started_at_ns);
CREATE INDEX IF NOT EXISTS idx_otel_traces_time ON otel_traces(started_at_ns DESC);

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

CREATE TABLE IF NOT EXISTS dataset_splits (
    dataset_id TEXT NOT NULL REFERENCES datasets(dataset_id) ON DELETE CASCADE,
    split_name TEXT NOT NULL,
    num_rows INTEGER NOT NULL DEFAULT 0,
    num_bytes INTEGER NOT NULL DEFAULT 0,
    file_sha256 TEXT,
    preview_json TEXT,
    PRIMARY KEY (dataset_id, split_name)
);

CREATE TABLE IF NOT EXISTS experiments (
    experiment_id TEXT PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    project TEXT NOT NULL DEFAULT 'ai-studio',
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tags_json TEXT,
    mlflow_experiment_id TEXT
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

CREATE TABLE IF NOT EXISTS training_metrics (
    run_id TEXT NOT NULL REFERENCES training_runs(run_id) ON DELETE CASCADE,
    step INTEGER NOT NULL,
    epoch REAL,
    key TEXT NOT NULL,
    value REAL NOT NULL,
    recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_training_metrics_run_key ON training_metrics(run_id, key, step);

CREATE TABLE IF NOT EXISTS training_artifacts (
    artifact_id TEXT PRIMARY KEY,
    run_id TEXT NOT NULL REFERENCES training_runs(run_id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    local_path TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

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
"""


SCHEMA_VERSION = 15


def get_conn(db_path: Path | str | None = None) -> sqlite3.Connection:
    path = Path(db_path) if db_path else DEFAULT_DB_PATH
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(path), timeout=15)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA busy_timeout=15000")
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA foreign_keys=ON")
    return conn


def ensure_schema(db_path: Path | str | None = None) -> dict:
    conn = get_conn(db_path)
    try:
        conn.executescript(SCHEMA_SQL)
        current_ver = conn.execute("PRAGMA user_version").fetchone()[0]
        if current_ver < SCHEMA_VERSION:
            conn.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")
        conn.commit()
        user_version = conn.execute("PRAGMA user_version").fetchone()[0]
        integrity = conn.execute("PRAGMA integrity_check").fetchone()[0]
        tables = [
            r[0]
            for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"
            ).fetchall()
        ]
        return {
            "ok": integrity == "ok",
            "integrity": integrity,
            "user_version": user_version,
            "db": str(db_path or DEFAULT_DB_PATH),
            "table_count": len(tables),
            "tables": tables,
        }
    finally:
        conn.close()

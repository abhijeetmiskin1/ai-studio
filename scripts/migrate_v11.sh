#!/bin/bash
# Idempotent V1.1 migration: usage ledger + named clients.
set -uo pipefail
DB="${HOME}/AI-Studio/registry/studio.db"
SQL="${HOME}/AI-Studio/scripts/studio_schema_v11.sql"
sqlite3 "$DB" < "$SQL" 2>&1 | grep -v "duplicate column name" || true
echo "tables:"
sqlite3 "$DB" "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('usage_events','api_clients');"
echo "jobs client column:"
sqlite3 "$DB" "PRAGMA table_info(jobs);" | awk -F'|' '$2=="client"{print "present"}'

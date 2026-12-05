#!/bin/bash
# Idempotent V3 migration. sqlite3 continues past "duplicate column" errors.
set -uo pipefail
DB="${HOME}/AI-Studio/registry/studio.db"
SQL="${HOME}/AI-Studio/scripts/studio_schema_v3.sql"

sqlite3 "$DB" < "$SQL" 2>&1 | grep -v "duplicate column name" || true

echo "tables:"
sqlite3 "$DB" "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;"
echo "jobs columns:"
sqlite3 "$DB" "PRAGMA table_info(jobs);" | awk -F'|' '{printf "%s ", $2}'
echo

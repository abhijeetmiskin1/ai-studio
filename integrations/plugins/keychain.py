#!/usr/bin/env python3
"""Phase B — Credential Reference & Keychain Bridge for AI Studio Plugins.

Security invariant:
- Plaintext API keys and tokens are NEVER written to SQLite, manifests, or logs.
- SQLite (`studio_plugin_credentials`) stores only opaque Keychain references
  (`keychain_service`, `keychain_account`, `display_label`, `status`).
- On macOS, actual secret storage/retrieval uses Security.framework in the native
  Swift app (`KeychainStore.swift`) and the macOS `security` utility or in-memory
  ephemeral test vault (for isolated automated tests without mutating user Keychain).
"""
from __future__ import annotations

import os
import shutil
import subprocess
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from integrations.core.schema import get_conn, resolve_db_path
from integrations.plugins.registry import ensure_plugin_schema

KEYCHAIN_SERVICE = "com.aistudio.plugins.credentials"


def _now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


class CredentialVault:
    """Manages plugin secret references with pluggable Keychain / ephemeral test backend."""

    def __init__(self, db_path: Path | str | None = None, use_ephemeral_memory: bool = False):
        self.db_path = resolve_db_path(db_path)
        self.use_ephemeral_memory = use_ephemeral_memory
        self._ephemeral_secrets: dict[tuple[str, str], str] = {}
        ensure_plugin_schema(self.db_path)

    def _account_name(self, plugin_id: str, env_key: str) -> str:
        return f"{plugin_id}:{env_key}"

    def store_credential(
        self,
        plugin_id: str,
        env_key: str,
        secret_value: str,
        display_label: str | None = None,
    ) -> dict[str, Any]:
        if not plugin_id or not env_key or not secret_value or not secret_value.strip():
            return {"ok": False, "error": "plugin_id, env_key, and non-empty secret_value are required"}

        account = self._account_name(plugin_id, env_key)
        backend = "ephemeral_memory" if self.use_ephemeral_memory else "macos_keychain"

        if self.use_ephemeral_memory:
            self._ephemeral_secrets[(KEYCHAIN_SERVICE, account)] = secret_value.strip()
        else:
            sec_bin = shutil.which("security")
            if not sec_bin:
                return {"ok": False, "code": "KEYCHAIN_UNAVAILABLE", "error": "macOS security CLI not available"}
            proc = subprocess.run(
                [sec_bin, "add-generic-password", "-U", "-s", KEYCHAIN_SERVICE, "-a", account, "-w", secret_value.strip()],
                capture_output=True,
                text=True,
                timeout=5,
            )
            if proc.returncode != 0:
                return {
                    "ok": False,
                    "code": "KEYCHAIN_WRITE_FAILED",
                    "error": "Failed to store credential in macOS Keychain (locked or sandboxed)",
                }

        now = _now_iso()
        cred_id = f"cred-{uuid.uuid4().hex[:12]}"
        label = display_label or f"{plugin_id} ({env_key})"
        conn = get_conn(self.db_path)
        try:
            conn.execute(
                """
                INSERT INTO studio_plugin_credentials (
                    credential_id, plugin_id, env_key, display_label,
                    keychain_service, keychain_account, storage_backend, status, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, 'configured', ?, ?)
                ON CONFLICT(plugin_id, env_key) DO UPDATE SET
                    display_label=excluded.display_label,
                    storage_backend=excluded.storage_backend,
                    status='configured',
                    updated_at=excluded.updated_at
                """,
                (cred_id, plugin_id, env_key, label, KEYCHAIN_SERVICE, account, backend, now, now),
            )
            conn.commit()
        finally:
            conn.close()

        # Never return secret_value
        return {
            "ok": True,
            "plugin_id": plugin_id,
            "env_key": env_key,
            "display_label": label,
            "keychain_ref": f"keychain://{KEYCHAIN_SERVICE}/{account}",
            "storage_backend": backend,
            "status": "configured",
        }

    def retrieve_for_plugin(self, requesting_plugin_id: str, target_plugin_id: str, env_key: str) -> dict[str, Any]:
        """Retrieve a secret ONLY if requesting_plugin_id == target_plugin_id."""
        if requesting_plugin_id != target_plugin_id:
            return {
                "ok": False,
                "code": "CROSS_PLUGIN_CREDENTIAL_DENIED",
                "error": f"Plugin '{requesting_plugin_id}' cannot access credentials belonging to '{target_plugin_id}'",
            }
        account = self._account_name(target_plugin_id, env_key)
        if self.use_ephemeral_memory:
            val = self._ephemeral_secrets.get((KEYCHAIN_SERVICE, account))
            if val is not None:
                return {"ok": True, "secret_value": val, "source": "ephemeral_memory"}
        else:
            sec_bin = shutil.which("security")
            if sec_bin:
                proc = subprocess.run(
                    [sec_bin, "find-generic-password", "-s", KEYCHAIN_SERVICE, "-a", account, "-w"],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                if proc.returncode == 0 and proc.stdout.strip():
                    return {"ok": True, "secret_value": proc.stdout.strip(), "source": "macos_keychain"}

        env_val = os.environ.get(env_key)
        if env_val:
            return {"ok": True, "secret_value": env_val, "source": "environment"}

        return {
            "ok": False,
            "code": "MISSING_CREDENTIAL",
            "error": f"Credential '{env_key}' for plugin '{target_plugin_id}' is not configured",
        }

    def delete_credential(self, plugin_id: str, env_key: str) -> dict[str, Any]:
        account = self._account_name(plugin_id, env_key)
        if self.use_ephemeral_memory:
            self._ephemeral_secrets.pop((KEYCHAIN_SERVICE, account), None)
        else:
            sec_bin = shutil.which("security")
            if sec_bin:
                subprocess.run(
                    [sec_bin, "delete-generic-password", "-s", KEYCHAIN_SERVICE, "-a", account],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
        conn = get_conn(self.db_path)
        try:
            conn.execute(
                "DELETE FROM studio_plugin_credentials WHERE plugin_id = ? AND env_key = ?",
                (plugin_id, env_key),
            )
            conn.commit()
        finally:
            conn.close()
        return {"ok": True, "plugin_id": plugin_id, "env_key": env_key, "status": "deleted"}

    def list_credentials(self, plugin_id: str | None = None) -> list[dict[str, Any]]:
        """List safe credential metadata (never secret values)."""
        conn = get_conn(self.db_path)
        try:
            if plugin_id:
                rows = conn.execute(
                    "SELECT * FROM studio_plugin_credentials WHERE plugin_id = ? ORDER BY env_key",
                    (plugin_id,),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT * FROM studio_plugin_credentials ORDER BY plugin_id, env_key"
                ).fetchall()
            return [dict(r) for r in rows]
        finally:
            conn.close()

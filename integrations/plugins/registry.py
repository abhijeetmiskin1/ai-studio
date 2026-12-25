#!/usr/bin/env python3
"""Phase B — AI Studio Plugin & Integration Registry.

Manages versioned plugin manifests, strict validation, local runtime detection,
safe install/update/rollback/uninstall lifecycle, permission-change reapproval,
and 19-category / 5-level permission controls backed by isolated SQLite tables.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

from integrations.core.schema import STUDIO_ROOT, get_conn, resolve_db_path
from integrations.mcp.hub import MCPHub

CATALOGUE_PATH = Path(__file__).resolve().parent / "catalogue.json"

SUPPORTED_SCHEMA_VERSIONS = frozenset({"1.0"})
VALID_TRANSPORTS = frozenset({"stdio", "streamable_http"})
VALID_TRUST_TIERS = frozenset({
    "verified_native",
    "official_external",
    "known_publisher",
    "reference_unhardened",
    "community",
    "unverified",
    "local_custom",
})

# 19 granular permission categories across Phase A, B, and C
PERMISSION_CATEGORIES: tuple[str, ...] = (
    "network_search",
    "web_fetch",
    "browser_navigation",
    "browser_reading",
    "browser_interaction",
    "browser_downloads",
    "browser_uploads",
    "browser_authenticated_session",
    "local_file_read",
    "local_file_write",
    "terminal_read_only",
    "terminal_write_or_exec",
    "github_read",
    "github_write",
    "database_read",
    "database_write",
    "external_network",
    "account_access",
    "credentials_access",
)

DANGEROUS_PERMISSIONS = frozenset({
    "browser_interaction",
    "browser_downloads",
    "browser_uploads",
    "browser_authenticated_session",
    "local_file_write",
    "terminal_write_or_exec",
    "github_write",
    "database_write",
    "account_access",
    "credentials_access",
})

# 5 explicit approval levels
APPROVAL_LEVELS = frozenset({
    "denied",
    "allow_once",
    "allow_conversation",
    "allow_plugin",
    "allow_persistent",
})

_LEGACY_LEVEL_MAP = {
    "deny": "denied",
    "prompt": "allow_once",
    "allow": "allow_plugin",
}

_DISALLOWED_META_CHARS = frozenset("&;|`<>$\n\r\x00")
PLUGIN_ID_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{1,63}$")

PLUGIN_SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS studio_plugins (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    version TEXT NOT NULL,
    previous_version TEXT,
    schema_version TEXT NOT NULL DEFAULT '1.0',
    category TEXT NOT NULL,
    trust_tier TEXT NOT NULL,
    transport TEXT NOT NULL,
    enabled INTEGER NOT NULL DEFAULT 0,
    installed INTEGER NOT NULL DEFAULT 1,
    needs_permission_reapproval INTEGER NOT NULL DEFAULT 0,
    manifest_sha256 TEXT NOT NULL DEFAULT '',
    manifest_json TEXT NOT NULL,
    previous_manifest_json TEXT,
    approved_roots_json TEXT NOT NULL DEFAULT '[]',
    installed_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS studio_plugin_permissions (
    plugin_id TEXT NOT NULL,
    category TEXT NOT NULL,
    approval_level TEXT NOT NULL CHECK (
        approval_level IN ('denied', 'allow_once', 'allow_conversation', 'allow_plugin', 'allow_persistent')
    ),
    conversation_id TEXT NOT NULL DEFAULT '',
    updated_at TEXT NOT NULL,
    updated_by TEXT NOT NULL DEFAULT 'system',
    PRIMARY KEY (plugin_id, category, conversation_id)
);

CREATE TABLE IF NOT EXISTS studio_plugin_install_history (
    event_id TEXT PRIMARY KEY,
    plugin_id TEXT NOT NULL,
    action TEXT NOT NULL,
    from_version TEXT,
    to_version TEXT,
    status TEXT NOT NULL,
    detail TEXT,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS studio_plugin_credentials (
    credential_id TEXT PRIMARY KEY,
    plugin_id TEXT NOT NULL,
    env_key TEXT NOT NULL,
    display_label TEXT NOT NULL,
    keychain_service TEXT NOT NULL,
    keychain_account TEXT NOT NULL,
    storage_backend TEXT NOT NULL DEFAULT 'macos_keychain_ref',
    status TEXT NOT NULL DEFAULT 'configured',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    UNIQUE (plugin_id, env_key)
);

CREATE TABLE IF NOT EXISTS agent_tool_executions (
    execution_id TEXT PRIMARY KEY,
    request_id TEXT,
    conversation_id TEXT,
    model_id TEXT,
    compat_mode TEXT,
    plugin_id TEXT NOT NULL,
    server_id TEXT,
    tool_name TEXT NOT NULL,
    permission_category TEXT NOT NULL,
    policy_decision TEXT NOT NULL,
    status TEXT NOT NULL,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    args_redacted_json TEXT,
    result_preview TEXT,
    provenance_json TEXT NOT NULL DEFAULT '[]',
    error_code TEXT,
    error_message TEXT,
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_agent_exec_time ON agent_tool_executions(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_agent_exec_plugin ON agent_tool_executions(plugin_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_agent_exec_req ON agent_tool_executions(request_id);
"""


def _now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def normalize_approval_level(level: str) -> str:
    low = (level or "").strip().lower()
    return _LEGACY_LEVEL_MAP.get(low, low)


def ensure_plugin_schema(db_path: Path | str | None = None) -> dict[str, Any]:
    conn = get_conn(db_path)
    try:
        conn.executescript(PLUGIN_SCHEMA_SQL)
        conn.commit()
        return {"ok": True, "db": str(resolve_db_path(db_path))}
    finally:
        conn.close()


def detect_runtimes() -> dict[str, Any]:
    """Detect locally available runtimes honestly via PATH inspection."""
    runtimes: dict[str, Any] = {}
    for tool in ("python3", "node", "npx", "uvx", "git", "gh"):
        found = shutil.which(tool)
        runtimes[tool] = {
            "available": bool(found),
            "path": found,
            "version": sys.version.split()[0] if tool == "python3" and found else None,
        }
    env_status = {
        "PARALLEL_API_KEY": bool(os.environ.get("PARALLEL_API_KEY")),
        "BRAVE_API_KEY": bool(os.environ.get("BRAVE_API_KEY") or os.environ.get("BRAVE_API_KEY_FILE")),
        "GITHUB_TOKEN": bool(os.environ.get("GITHUB_TOKEN")),
    }
    return {"runtimes": runtimes, "env_credentials": env_status}


def _check_runtime_requirement(req: str, detected: dict[str, Any]) -> tuple[bool, str]:
    runtimes = detected.get("runtimes", {})
    base = req.split(">=")[0].strip()
    info = runtimes.get(base, {})
    if info.get("available"):
        return True, str(info.get("version") or info.get("path"))
    return False, f"Missing required runtime '{req}'"


def manifest_digest(manifest: dict[str, Any]) -> str:
    canonical = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def validate_manifest(manifest: dict[str, Any]) -> dict[str, Any]:
    """Strictly validate a plugin manifest before registration, install, or update."""
    errors: list[str] = []
    if not isinstance(manifest, dict):
        return {"ok": False, "errors": ["Manifest must be a JSON object"]}

    if str(manifest.get("schema_version") or "") not in SUPPORTED_SCHEMA_VERSIONS:
        errors.append(f"Unsupported schema_version '{manifest.get('schema_version')}'")

    pid = str(manifest.get("id") or "")
    if not PLUGIN_ID_RE.match(pid):
        errors.append(f"Invalid plugin id '{pid}' (must match ^[a-z0-9][a-z0-9._-]{{1,63}}$)")

    if not str(manifest.get("name") or "").strip():
        errors.append("Missing required field: name")
    if not str(manifest.get("version") or "").strip():
        errors.append("Missing required field: version")

    transport = str(manifest.get("transport") or "")
    if transport not in VALID_TRANSPORTS:
        errors.append(f"Invalid transport '{transport}' (expected stdio or streamable_http)")

    trust_tier = str(manifest.get("trust_tier") or "")
    if trust_tier not in VALID_TRUST_TIERS:
        errors.append(f"Invalid trust_tier '{trust_tier}'")

    if transport == "stdio":
        cmd = manifest.get("command")
        if not isinstance(cmd, list) or not cmd or not all(isinstance(x, str) and x.strip() for x in cmd):
            errors.append("stdio plugin requires non-empty string list 'command'")
        else:
            exe_name = Path(cmd[0]).name.lower()
            if exe_name.endswith("sh") or exe_name == "cmd":
                errors.append(f"Interactive shell runner '{cmd[0]}' is forbidden in plugin command")
            if any(any(ch in _DISALLOWED_META_CHARS for ch in tok) for tok in cmd):
                errors.append("Command metacharacters are forbidden in plugin command")
    elif transport == "streamable_http":
        ep = str(manifest.get("endpoint_url") or "")
        parsed = urlparse(ep)
        scheme = (parsed.scheme or "").lower()
        host = (parsed.hostname or "").lower()
        if not (scheme == "https" or (scheme == "http" and host in ("127.0.0.1", "localhost"))):
            errors.append("streamable_http endpoint_url must be loopback http or https")

    perms = manifest.get("permissions")
    if not isinstance(perms, list) or not perms:
        errors.append("Manifest must declare at least one permission category")
    else:
        for p in perms:
            if p not in PERMISSION_CATEGORIES:
                errors.append(f"Unknown permission category '{p}'")

    if manifest.get("auto_approve") is True and trust_tier != "verified_native":
        errors.append("Non-native plugins cannot set auto_approve=true")

    default_pol = normalize_approval_level(str(manifest.get("default_policy") or "denied"))
    if default_pol in ("allow_plugin", "allow_persistent") and any(p in DANGEROUS_PERMISSIONS for p in (perms or [])):
        errors.append("Plugins requesting dangerous permissions cannot default to auto-allow")

    if "api_key" in manifest or "secret" in manifest or "token" in manifest:
        errors.append("Manifest must never contain plaintext secrets; use env_keys/secret_refs only")

    env_keys = manifest.get("env_keys") or []
    if not isinstance(env_keys, list):
        errors.append("env_keys must be a list of environment variable names")
    else:
        forbidden_env_exact = {"PATH", "PYTHONPATH", "PYTHONHOME", "NODE_OPTIONS", "HOME", "SHELL", "IFS"}
        for ek in env_keys:
            ek_s = str(ek or "")
            if not re.fullmatch(r"[A-Z][A-Z0-9_]{1,63}", ek_s):
                errors.append(f"Invalid env_key name '{ek_s}'")
            elif ek_s in forbidden_env_exact or ek_s.startswith(("DYLD_", "LD_")):
                errors.append(f"Dangerous loader/runtime env_key '{ek_s}' is forbidden in plugin manifests")

    return {"ok": len(errors) == 0, "errors": errors}


class PluginRegistry:
    def __init__(self, db_path: Path | str | None = None, catalogue_path: Path | str | None = None):
        self.db_path = resolve_db_path(db_path)
        self.catalogue_path = Path(catalogue_path) if catalogue_path else CATALOGUE_PATH
        ensure_plugin_schema(self.db_path)

    def load_catalogue_raw(self) -> dict[str, Any]:
        return json.loads(self.catalogue_path.read_text(encoding="utf-8"))

    def list_catalogue(self, category: str | None = None, search: str | None = None) -> dict[str, Any]:
        raw = self.load_catalogue_raw()
        detected = detect_runtimes()
        installed_map = {p["id"]: p for p in self.list_installed()}
        items: list[dict[str, Any]] = []
        q = (search or "").strip().lower()
        for entry in raw.get("plugins", []):
            if category and entry.get("category") != category:
                continue
            if q and q not in f"{entry.get('id','')} {entry.get('name','')} {entry.get('description','')}".lower():
                continue
            validation = validate_manifest(entry)
            reqs = entry.get("runtime_requirements") or []
            req_results = []
            all_reqs_ok = True
            for r in reqs:
                ok, detail = _check_runtime_requirement(r, detected)
                req_results.append({"requirement": r, "ok": ok, "detail": detail})
                if not ok:
                    all_reqs_ok = False
            env_keys = entry.get("env_keys") or []
            missing_env = [k for k in env_keys if not os.environ.get(k)]
            inst = installed_map.get(entry["id"])
            items.append({
                **entry,
                "manifest_sha256": manifest_digest(entry),
                "manifest_valid": validation["ok"],
                "manifest_errors": validation["errors"],
                "runtime_ready": all_reqs_ok,
                "runtime_checks": req_results,
                "missing_env_keys": missing_env,
                "installed": inst is not None,
                "enabled": bool(inst["enabled"]) if inst else False,
                "installed_version": inst["version"] if inst else None,
                "needs_permission_reapproval": bool(inst.get("needs_permission_reapproval")) if inst else False,
                "permissions_state": self.get_permissions(entry["id"]),
            })
        return {
            "schema_version": raw.get("schema_version"),
            "catalogue_version": raw.get("catalogue_version"),
            "runtimes": detected["runtimes"],
            "env_credentials": detected["env_credentials"],
            "plugins": items,
        }

    def list_installed(self) -> list[dict[str, Any]]:
        conn = get_conn(self.db_path)
        try:
            rows = conn.execute(
                "SELECT * FROM studio_plugins WHERE installed = 1 ORDER BY category, id"
            ).fetchall()
            out: list[dict[str, Any]] = []
            for r in rows:
                d = dict(r)
                d["manifest"] = json.loads(d.pop("manifest_json"))
                d["approved_roots"] = json.loads(d.pop("approved_roots_json") or "[]")
                d["enabled"] = bool(d["enabled"])
                d["installed"] = bool(d["installed"])
                d["needs_permission_reapproval"] = bool(d["needs_permission_reapproval"])
                d["permissions_state"] = self.get_permissions(d["id"])
                out.append(d)
            return out
        finally:
            conn.close()

    def get_plugin(self, plugin_id: str) -> dict[str, Any] | None:
        conn = get_conn(self.db_path)
        try:
            r = conn.execute("SELECT * FROM studio_plugins WHERE id = ? AND installed = 1", (plugin_id,)).fetchone()
            if not r:
                return None
            d = dict(r)
            d["manifest"] = json.loads(d.pop("manifest_json"))
            d["approved_roots"] = json.loads(d.pop("approved_roots_json") or "[]")
            d["enabled"] = bool(d["enabled"])
            d["installed"] = bool(d["installed"])
            d["needs_permission_reapproval"] = bool(d["needs_permission_reapproval"])
            d["permissions_state"] = self.get_permissions(plugin_id)
            return d
        finally:
            conn.close()

    def _resolve_manifest_command(self, manifest: dict[str, Any]) -> list[str]:
        cmd = list(manifest.get("command") or [])
        if not cmd:
            return cmd
        if cmd[0] == "python3":
            cmd[0] = shutil.which("python3") or sys.executable
        resolved = [cmd[0]]
        for arg in cmd[1:]:
            if not arg.startswith("-") and not os.path.isabs(arg) and (STUDIO_ROOT / arg).exists():
                resolved.append(str(STUDIO_ROOT / arg))
            else:
                resolved.append(arg)
        return resolved

    def install_plugin(
        self,
        plugin_id: str | None = None,
        manifest: dict[str, Any] | None = None,
        approved_roots: list[str] | None = None,
        enable: bool = True,
        sync_mcp: bool = True,
        allow_upgrade: bool = True,
        allow_unhardened: bool = False,
    ) -> dict[str, Any]:
        """Install or upgrade a plugin from the catalogue or a custom validated manifest."""
        if manifest is None:
            if not plugin_id:
                return {"ok": False, "error": "plugin_id or manifest required"}
            raw = self.load_catalogue_raw()
            match = next((p for p in raw.get("plugins", []) if p["id"] == plugin_id), None)
            if not match:
                return {"ok": False, "error": f"Plugin '{plugin_id}' not found in catalogue"}
            manifest = dict(match)

        check = validate_manifest(manifest)
        if not check["ok"]:
            return {"ok": False, "code": "INVALID_MANIFEST", "errors": check["errors"]}

        if (manifest.get("trust_tier") == "reference_unhardened" or manifest.get("deprecated")) and not allow_unhardened:
            repl = manifest.get("recommended_replacement") or "a verified native alternative"
            return {
                "ok": False,
                "code": "UNHARDENED_OR_DEPRECATED_PLUGIN",
                "error": f"Plugin '{manifest['id']}' is deprecated/unhardened (prefer '{repl}'); pass allow_unhardened=True to override.",
            }

        pid = manifest["id"]
        detected = detect_runtimes()
        missing_reqs = []
        for req in manifest.get("runtime_requirements") or []:
            ok, detail = _check_runtime_requirement(req, detected)
            if not ok:
                missing_reqs.append(detail)
        if missing_reqs:
            return {
                "ok": False,
                "code": "MISSING_RUNTIME",
                "error": "; ".join(missing_reqs),
                "missing_requirements": missing_reqs,
            }

        now = _now_iso()
        digest = manifest_digest(manifest)
        roots = [str(Path(r).resolve()) for r in (approved_roots or [])]
        conn = get_conn(self.db_path)
        try:
            existing = conn.execute(
                "SELECT version, manifest_json, installed FROM studio_plugins WHERE id = ?",
                (pid,),
            ).fetchone()
            if existing and existing["installed"] and not allow_upgrade:
                return {"ok": False, "code": "DUPLICATE_PLUGIN", "error": f"Plugin '{pid}' is already installed"}

            prev_ver = existing["version"] if existing else None
            prev_manifest_raw = existing["manifest_json"] if existing else None
            prev_perms: set[str] = set()
            if prev_manifest_raw:
                try:
                    prev_perms = set(json.loads(prev_manifest_raw).get("permissions") or [])
                except Exception:
                    prev_perms = set()

            new_perms = set(manifest.get("permissions") or [])
            added_perms = sorted(new_perms - prev_perms) if prev_ver else []
            needs_reapproval = 1 if added_perms else 0
            effective_enable = 0 if needs_reapproval else (1 if enable else 0)

            conn.execute(
                """
                INSERT INTO studio_plugins (
                    id, name, version, previous_version, schema_version, category,
                    trust_tier, transport, enabled, installed, needs_permission_reapproval,
                    manifest_sha256, manifest_json, previous_manifest_json,
                    approved_roots_json, installed_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name=excluded.name,
                    version=excluded.version,
                    previous_version=excluded.previous_version,
                    schema_version=excluded.schema_version,
                    category=excluded.category,
                    trust_tier=excluded.trust_tier,
                    transport=excluded.transport,
                    enabled=excluded.enabled,
                    installed=1,
                    needs_permission_reapproval=excluded.needs_permission_reapproval,
                    manifest_sha256=excluded.manifest_sha256,
                    manifest_json=excluded.manifest_json,
                    previous_manifest_json=excluded.previous_manifest_json,
                    approved_roots_json=excluded.approved_roots_json,
                    updated_at=excluded.updated_at
                """,
                (
                    pid,
                    manifest["name"],
                    manifest["version"],
                    prev_ver,
                    manifest["schema_version"],
                    manifest.get("category", "custom"),
                    manifest["trust_tier"],
                    manifest["transport"],
                    effective_enable,
                    needs_reapproval,
                    digest,
                    json.dumps(manifest),
                    prev_manifest_raw,
                    json.dumps(roots),
                    now,
                    now,
                ),
            )
            for cat in manifest.get("permissions", []):
                conn.execute(
                    """
                    INSERT OR IGNORE INTO studio_plugin_permissions (
                        plugin_id, category, approval_level, conversation_id, updated_at, updated_by
                    ) VALUES (?, ?, 'denied', '', ?, 'install_default')
                    """,
                    (pid, cat, now),
                )
            conn.execute(
                """
                INSERT INTO studio_plugin_install_history (
                    event_id, plugin_id, action, from_version, to_version, status, detail, created_at
                ) VALUES (?, ?, ?, ?, ?, 'ok', ?, ?)
                """,
                (
                    f"inst-{uuid.uuid4().hex[:12]}",
                    pid,
                    "upgrade" if prev_ver else "install",
                    prev_ver,
                    manifest["version"],
                    f"trust_tier={manifest['trust_tier']}; added_perms={','.join(added_perms) or 'none'}",
                    now,
                ),
            )
            conn.commit()
        finally:
            conn.close()

        mcp_sync_result = None
        if sync_mcp and manifest["transport"] in ("stdio", "streamable_http"):
            hub = MCPHub(db_path=self.db_path)
            hub_trust = "first_party" if manifest["trust_tier"] == "verified_native" else "community"
            if manifest["transport"] == "stdio":
                resolved_cmd = self._resolve_manifest_command(manifest)
                hub.register_server(
                    server_id=pid,
                    name=manifest["name"],
                    transport="stdio",
                    command=resolved_cmd,
                    env_keys=manifest.get("env_keys") or [],
                    working_dir=str(STUDIO_ROOT),
                    trust_tier=hub_trust,
                )
            else:
                hub.register_server(
                    server_id=pid,
                    name=manifest["name"],
                    transport="streamable_http",
                    endpoint_url=manifest.get("endpoint_url"),
                    env_keys=manifest.get("env_keys") or [],
                    auth_mode="bearer_optional" if (manifest.get("env_keys") or []) else "none",
                    trust_tier=hub_trust,
                )
            if effective_enable and manifest["trust_tier"] == "verified_native":
                hub.approve_server(pid, approved=True)
            mcp_sync_result = {"registered_in_mcp_hub": True, "server_id": pid, "transport": manifest["transport"]}

        return {
            "ok": True,
            "plugin": self.get_plugin(pid),
            "added_permissions": added_perms,
            "needs_permission_reapproval": bool(needs_reapproval),
            "mcp_sync": mcp_sync_result,
        }

    def set_enabled(self, plugin_id: str, enabled: bool) -> dict[str, Any]:
        now = _now_iso()
        conn = get_conn(self.db_path)
        try:
            row = conn.execute(
                "SELECT needs_permission_reapproval FROM studio_plugins WHERE id = ? AND installed = 1",
                (plugin_id,),
            ).fetchone()
            if not row:
                return {"ok": False, "error": f"Plugin '{plugin_id}' is not installed"}
            if enabled and row["needs_permission_reapproval"]:
                return {
                    "ok": False,
                    "code": "PERMISSION_REAPPROVAL_REQUIRED",
                    "error": f"Plugin '{plugin_id}' introduced new permissions on update and requires explicit reapproval",
                }
            conn.execute(
                "UPDATE studio_plugins SET enabled = ?, updated_at = ? WHERE id = ?",
                (1 if enabled else 0, now, plugin_id),
            )
            conn.commit()
            return {"ok": True, "plugin_id": plugin_id, "enabled": enabled}
        finally:
            conn.close()

    def approve_permission_update(self, plugin_id: str, enable: bool = True) -> dict[str, Any]:
        now = _now_iso()
        conn = get_conn(self.db_path)
        try:
            row = conn.execute("SELECT id FROM studio_plugins WHERE id = ? AND installed = 1", (plugin_id,)).fetchone()
            if not row:
                return {"ok": False, "error": f"Plugin '{plugin_id}' is not installed"}
            conn.execute(
                "UPDATE studio_plugins SET needs_permission_reapproval = 0, enabled = ?, updated_at = ? WHERE id = ?",
                (1 if enable else 0, now, plugin_id),
            )
            conn.commit()
            return {"ok": True, "plugin_id": plugin_id, "reapproved": True, "enabled": enable}
        finally:
            conn.close()

    def uninstall_plugin(self, plugin_id: str, remove_permissions: bool = True) -> dict[str, Any]:
        now = _now_iso()
        conn = get_conn(self.db_path)
        try:
            row = conn.execute(
                "SELECT version FROM studio_plugins WHERE id = ? AND installed = 1",
                (plugin_id,),
            ).fetchone()
            if not row:
                return {"ok": False, "error": f"Plugin '{plugin_id}' is not installed"}
            conn.execute(
                "UPDATE studio_plugins SET installed = 0, enabled = 0, updated_at = ? WHERE id = ?",
                (now, plugin_id),
            )
            if remove_permissions:
                conn.execute("DELETE FROM studio_plugin_permissions WHERE plugin_id = ?", (plugin_id,))
            conn.execute(
                """
                INSERT INTO studio_plugin_install_history (
                    event_id, plugin_id, action, from_version, to_version, status, detail, created_at
                ) VALUES (?, ?, 'uninstall', ?, NULL, 'ok', 'Uninstalled cleanly; user data preserved', ?)
                """,
                (f"inst-{uuid.uuid4().hex[:12]}", plugin_id, row["version"], now),
            )
            conn.commit()
            return {"ok": True, "uninstalled": plugin_id, "user_data_preserved": True}
        finally:
            conn.close()

    def rollback_plugin(self, plugin_id: str) -> dict[str, Any]:
        now = _now_iso()
        conn = get_conn(self.db_path)
        try:
            row = conn.execute(
                "SELECT version, previous_version, previous_manifest_json FROM studio_plugins WHERE id = ?",
                (plugin_id,),
            ).fetchone()
            if not row or not row["previous_manifest_json"]:
                return {"ok": False, "error": f"No previous version available to rollback for '{plugin_id}'"}
            prev_manifest = json.loads(row["previous_manifest_json"])
            conn.execute(
                """
                UPDATE studio_plugins
                SET version = ?, manifest_json = ?, manifest_sha256 = ?,
                    previous_version = NULL, previous_manifest_json = NULL,
                    needs_permission_reapproval = 0, installed = 1, updated_at = ?
                WHERE id = ?
                """,
                (
                    row["previous_version"],
                    row["previous_manifest_json"],
                    manifest_digest(prev_manifest),
                    now,
                    plugin_id,
                ),
            )
            conn.execute(
                """
                INSERT INTO studio_plugin_install_history (
                    event_id, plugin_id, action, from_version, to_version, status, detail, created_at
                ) VALUES (?, ?, 'rollback', ?, ?, 'ok', 'Rolled back to previous manifest', ?)
                """,
                (f"inst-{uuid.uuid4().hex[:12]}", plugin_id, row["version"], row["previous_version"], now),
            )
            conn.commit()
            return {"ok": True, "plugin_id": plugin_id, "rolled_back_to": prev_manifest.get("version")}
        finally:
            conn.close()

    def get_permissions(self, plugin_id: str, conversation_id: str = "") -> dict[str, str]:
        """Return effective permission map across all 19 categories (default: denied)."""
        effective = {cat: "denied" for cat in PERMISSION_CATEGORIES}
        conn = get_conn(self.db_path)
        try:
            rows = conn.execute(
                """
                SELECT category, approval_level, conversation_id
                FROM studio_plugin_permissions
                WHERE plugin_id = ? AND (conversation_id = '' OR conversation_id = ?)
                ORDER BY CASE WHEN conversation_id = '' THEN 0 ELSE 1 END
                """,
                (plugin_id, conversation_id or ""),
            ).fetchall()
            for r in rows:
                if r["category"] in effective:
                    effective[r["category"]] = r["approval_level"]
            return effective
        finally:
            conn.close()

    def set_permission(
        self,
        plugin_id: str,
        category: str,
        decision: str,
        conversation_id: str = "",
        updated_by: str = "owner",
    ) -> dict[str, Any]:
        if category not in PERMISSION_CATEGORIES:
            return {"ok": False, "error": f"Unknown permission category '{category}'"}
        norm = normalize_approval_level(decision)
        if norm not in APPROVAL_LEVELS:
            return {"ok": False, "error": f"Invalid approval_level '{decision}'"}
        if updated_by in ("model", "agent", "plugin", "web_content"):
            return {
                "ok": False,
                "code": "PRIVILEGE_ESCALATION_BLOCKED",
                "error": "Models, plugins, and untrusted content cannot modify permission policy",
            }
        scope_conv = conversation_id if norm == "allow_conversation" else ""
        now = _now_iso()
        conn = get_conn(self.db_path)
        try:
            conn.execute(
                """
                INSERT INTO studio_plugin_permissions (
                    plugin_id, category, approval_level, conversation_id, updated_at, updated_by
                ) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(plugin_id, category, conversation_id) DO UPDATE SET
                    approval_level=excluded.approval_level,
                    updated_at=excluded.updated_at,
                    updated_by=excluded.updated_by
                """,
                (plugin_id, category, norm, scope_conv, now, updated_by),
            )
            conn.commit()
            return {
                "ok": True,
                "plugin_id": plugin_id,
                "category": category,
                "approval_level": norm,
                "conversation_id": scope_conv,
            }
        finally:
            conn.close()

    def revoke_permission(self, plugin_id: str, category: str) -> dict[str, Any]:
        return self.set_permission(plugin_id, category, "denied", updated_by="owner")

    def list_install_history(self, limit: int = 30) -> list[dict[str, Any]]:
        conn = get_conn(self.db_path)
        try:
            rows = conn.execute(
                "SELECT * FROM studio_plugin_install_history ORDER BY created_at DESC LIMIT ?",
                (limit,),
            ).fetchall()
            return [dict(r) for r in rows]
        finally:
            conn.close()

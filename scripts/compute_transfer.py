#!/usr/bin/env python3
"""AI Studio compute transfer (Directive 02 / Worker B).

Export a job package to a native save path (or stdout) and import a result
manifest into a SQLite registry. Standard library only.

Design invariants
-----------------
* A manifest is an *integrity-checked* envelope, not an authenticated one. The
  job id is a hint; integrity comes from the schema version, the nonce, the
  input hash, the typed capability, the resource limits, the worker execution
  block, the result manifest and the output checksums -- all validated on
  import. A job id alone is never trusted. Importers must treat owner-imported
  results as unverified unless an independent signature is added.
* Duplicate imports are rejected: the (nonce) and the (job_id, input_hash)
  pair are each unique. Re-importing the same file is a no-op error, not a
  silent overwrite.
* Imports are labelled owner-imported (``owner='owner-imported'``) so a human
  can tell an imported result apart from a locally executed one.
* No manifest field is ever executed. There is no code path that evals,
  execs, imports or shells out based on manifest content. Capability is a
  closed enum; resource limits are parsed as numbers and range-checked.
* All SQL is parameterized. No string interpolation of untrusted values.

CLI
---
    compute_transfer.py export --job-id JOB [--out PATH] [--db PATH]
    compute_transfer.py import --file PATH --db PATH

``export`` reads the job from the registry DB (``compute_jobs`` row) and writes
a package envelope. With no ``--out`` the envelope goes to stdout.
"""
import argparse
import hashlib
import json
import os
import re
import secrets
import sqlite3
import sys
import time

SCHEMA_VERSION = "ai-studio.compute-transfer/1"
MAX_MANIFEST_BYTES = 16 * 1024 * 1024
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
CAPABILITIES = ("resource_discovery", "dataset", "evaluation", "gpu_smoke")
OWNER_IMPORTED = "owner-imported"

# Resource limits are advisory but bounded; reject absurd values on import.
LIMIT_BOUNDS = {
    "cpu_seconds": (0.0, 86400.0),
    "memory_bytes": (0, 1 << 62),
    "gpu_seconds": (0.0, 86400.0),
}


class TransferError(Exception):
    """Raised for any validation or IO failure; never carries executed code."""


# --------------------------------------------------------------------------- #
# helpers
# --------------------------------------------------------------------------- #
def _now():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def _sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def _sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _canonical(obj):
    """Stable JSON bytes for hashing: sorted keys, compact separators."""
    return json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")


def _db_connect(path):
    if not os.path.exists(path):
        raise TransferError("registry db not found: %s" % path)
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    return conn


def _validate_limits(limits):
    if not isinstance(limits, dict):
        raise TransferError("resource_limits must be an object")
    clean = {}
    for key, value in limits.items():
        if key not in LIMIT_BOUNDS:
            raise TransferError("unknown resource limit: %r" % key)
        lo, hi = LIMIT_BOUNDS[key]
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise TransferError("resource limit %r must be numeric" % key)
        if value < lo or value > hi:
            raise TransferError("resource limit %r out of range" % key)
        clean[key] = value
    return clean


def _validate_capability(cap):
    if cap not in CAPABILITIES:
        raise TransferError("unsupported capability: %r" % cap)
    return cap


# --------------------------------------------------------------------------- #
# export
# --------------------------------------------------------------------------- #
def build_export(job_id, db_path):
    """Read a job row and produce a transfer envelope (dict)."""
    conn = _db_connect(db_path)
    try:
        row = conn.execute(
            "SELECT * FROM compute_jobs WHERE id = ?", (job_id,)
        ).fetchone()
    finally:
        conn.close()
    if row is None:
        raise TransferError("unknown job id: %s" % job_id)

    payload_raw = row["payload"] or "{}"
    try:
        payload = json.loads(payload_raw)
    except Exception:
        raise TransferError("job payload is not valid json")

    # input hash is over the canonical payload bytes actually carried.
    input_hash = _sha256_bytes(_canonical(payload))

    envelope = {
        "schema_version": SCHEMA_VERSION,
        "job_id": row["id"],
        "nonce": secrets.token_hex(16),
        "created_at": _now(),
        "capability": _validate_capability(row["capability"]),
        "input_hash": input_hash,
        "resource_limits": {},  # filled by caller / defaults; bounded on import
        "payload": payload,
        # worker_execution + result_manifest are attached by the remote worker;
        # export leaves them null so import can reject an unfinished package.
        "worker_execution": None,
        "result_manifest": None,
        "output_checksums": {},
    }
    return envelope


def cmd_export(args):
    envelope = build_export(args.job_id, args.db)
    data = json.dumps(envelope, indent=2, sort_keys=True).encode("utf-8")
    if args.out:
        # Write atomically to the native save path.
        tmp = args.out + ".tmp"
        with open(tmp, "wb") as fh:
            fh.write(data)
        os.replace(tmp, args.out)
        sys.stderr.write("exported %s -> %s (%d bytes)\n" % (args.job_id, args.out, len(data)))
    else:
        sys.stdout.buffer.write(data)
        sys.stdout.buffer.write(b"\n")
    return 0


# --------------------------------------------------------------------------- #
# import
# --------------------------------------------------------------------------- #
def _validate_envelope(env):
    if not isinstance(env, dict):
        raise TransferError("manifest must be a JSON object")
    if env.get("schema_version") != SCHEMA_VERSION:
        raise TransferError(
            "schema_version mismatch: %r != %r" % (env.get("schema_version"), SCHEMA_VERSION)
        )

    for field in ("job_id", "nonce", "input_hash", "capability"):
        if not env.get(field):
            raise TransferError("missing required field: %s" % field)
    if not isinstance(env.get("job_id"), str) or not env["job_id"]:
        raise TransferError("job_id must be a non-empty string")
    if not isinstance(env.get("nonce"), str) or len(env["nonce"]) < 8:
        raise TransferError("nonce must be a string of >= 8 chars")

    _validate_capability(env["capability"])
    limits = _validate_limits(env.get("resource_limits") or {})

    payload = env.get("payload")
    if payload is None:
        raise TransferError("missing payload")
    # input hash must match the carried payload -- never trust the label alone.
    recomputed = _sha256_bytes(_canonical(payload))
    if recomputed != env["input_hash"]:
        raise TransferError(
            "input_hash mismatch: manifest=%s recomputed=%s"
            % (env["input_hash"], recomputed)
        )

    # A finished package must carry a worker execution block and result manifest.
    we = env.get("worker_execution")
    if not isinstance(we, dict):
        raise TransferError("worker_execution missing or not an object")
    if we.get("capability") != env["capability"]:
        raise TransferError("worker_execution.capability does not match manifest")
    if not we.get("executed_at"):
        raise TransferError("worker_execution.executed_at missing")

    rm = env.get("result_manifest")
    if not isinstance(rm, dict):
        raise TransferError("result_manifest missing or not an object")

    # Output checksums, when present, must be a flat str->str map of hex digests.
    ocs = env.get("output_checksums") or {}
    if not isinstance(ocs, dict):
        raise TransferError("output_checksums must be an object")
    for k, v in ocs.items():
        if not isinstance(k, str) or not isinstance(v, str):
            raise TransferError("output_checksums must map strings to strings")
        if len(v) != 64 or not HEX64.match(v):
            raise TransferError("output checksum %r is not a sha256 hex digest" % k)

    return limits


def _ensure_schema(conn):
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS compute_transfer_imports (
            nonce            TEXT PRIMARY KEY,
            job_id           TEXT NOT NULL,
            input_hash       TEXT NOT NULL,
            capability       TEXT NOT NULL,
            owner            TEXT NOT NULL,
            imported_at      TEXT NOT NULL,
            schema_version   TEXT NOT NULL,
            result_json      TEXT NOT NULL,
            UNIQUE(job_id, input_hash)
        );
        """
    )


def cmd_import(args):
    try:
        if os.path.getsize(args.file) > MAX_MANIFEST_BYTES:
            raise TransferError("manifest exceeds %d bytes" % MAX_MANIFEST_BYTES)
        with open(args.file, "rb") as fh:
            raw = fh.read(MAX_MANIFEST_BYTES + 1)
    except OSError as exc:
        raise TransferError("cannot read manifest: %s" % exc)
    if len(raw) > MAX_MANIFEST_BYTES:
        raise TransferError("manifest exceeds %d bytes" % MAX_MANIFEST_BYTES)

    try:
        env = json.loads(raw.decode("utf-8"))
    except Exception:
        raise TransferError("manifest is not valid utf-8 json")

    limits = _validate_envelope(env)

    conn = _db_connect(args.db)
    try:
        _ensure_schema(conn)
        cur = conn.cursor()

        # Duplicate protection: identical nonce OR identical (job_id, input_hash).
        dup = cur.execute(
            "SELECT 1 FROM compute_transfer_imports WHERE nonce = ?",
            (env["nonce"],),
        ).fetchone()
        if dup:
            raise TransferError("duplicate import: nonce already imported")
        dup = cur.execute(
            "SELECT 1 FROM compute_transfer_imports WHERE job_id = ? AND input_hash = ?",
            (env["job_id"], env["input_hash"]),
        ).fetchone()
        if dup:
            raise TransferError("duplicate import: this job_id+input_hash already imported")

        # Parameterized insert only. Owner is a fixed label, not from the file.
        cur.execute(
            "INSERT INTO compute_transfer_imports "
            "(nonce, job_id, input_hash, capability, owner, imported_at, "
            " schema_version, result_json) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (
                env["nonce"],
                env["job_id"],
                env["input_hash"],
                env["capability"],
                OWNER_IMPORTED,
                _now(),
                env["schema_version"],
                json.dumps(env.get("result_manifest"), sort_keys=True),
            ),
        )
        conn.commit()
    finally:
        conn.close()

    summary = {
        "ok": True,
        "owner": OWNER_IMPORTED,
        "job_id": env["job_id"],
        "nonce": env["nonce"],
        "capability": env["capability"],
        "resource_limits": limits,
    }
    print(json.dumps(summary, indent=2))
    return 0


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def build_parser():
    p = argparse.ArgumentParser(
        prog="compute_transfer.py",
        description="AI Studio compute transfer: export job packages, import result manifests.",
    )
    sub = p.add_subparsers(dest="command", required=True)

    pe = sub.add_parser("export", help="export a job package from the registry")
    pe.add_argument("--job-id", required=True)
    pe.add_argument("--out", default=None, help="native save path (default: stdout)")
    pe.add_argument("--db", default="registry/compute.db")
    pe.set_defaults(func=cmd_export)

    pi = sub.add_parser("import", help="import a result manifest into the registry")
    pi.add_argument("--file", required=True)
    pi.add_argument("--db", default="registry/compute.db")
    pi.set_defaults(func=cmd_import)
    return p


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except TransferError as exc:
        sys.stderr.write("error: %s\n" % exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
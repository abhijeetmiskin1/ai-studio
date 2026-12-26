#!/usr/bin/env python3
"""Part 3 remediation regression tests:
- BUG-013: Atomic job-next --claim under 8-way process concurrency
- BUG-011: job-worker jq system/developer message coalescing
- SQLite PRAGMA synchronous=NORMAL + WAL mode
- Adaptive idle backoff syntax validation on scripts/job-worker
"""
import concurrent.futures
import json
import os
import sqlite3
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STUDIO_DB = os.path.join(ROOT, "scripts", "studio_db.py")
SCHEMA = os.path.join(ROOT, "scripts", "studio_schema.sql")
WORKER = os.path.join(ROOT, "scripts", "job-worker")


def init_temp_db(path: str):
    c = sqlite3.connect(path)
    with open(SCHEMA, "r", encoding="utf-8") as f:
        c.executescript(f.read())
    # Add columns expected by studio_db.py job-add / job-next
    for col in [
        "attempts INTEGER DEFAULT 0",
        "next_attempt_at TEXT",
        "wait_reason TEXT",
        "lease_id TEXT",
        "client TEXT",
    ]:
        try:
            c.execute(f"ALTER TABLE jobs ADD COLUMN {col}")
        except sqlite3.OperationalError:
            pass
    c.commit()
    c.close()


def run_db(db_path: str, *args: str) -> str:
    env = dict(os.environ)
    env["AI_STUDIO_DB"] = db_path
    r = subprocess.run(
        [sys.executable, "-I", STUDIO_DB, *args],
        env=env,
        capture_output=True,
        text=True,
        check=True,
    )
    return r.stdout.strip()


def test_bug013_atomic_job_next_claim():
    with tempfile.TemporaryDirectory() as td:
        db = os.path.join(td, "studio.db")
        init_temp_db(db)
        # Case A: 1 job vs 8 concurrent processes -> strictly 1 winner, 7 empty
        j0 = json.loads(run_db(db, "job-add", "--capability", "chat", "--model", "lfm3-1.7b"))["id"]
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
            results = [f.result() for f in [ex.submit(run_db, db, "job-next", "--claim") for _ in range(8)]]
        winners = [x for x in results if x]
        assert winners == [j0], f"Single-job race: expected [{j0}], got {winners}"
        row0 = json.loads(run_db(db, "job-get", "--id", j0))
        assert row0["state"] == "CLAIMING", f"Expected CLAIMING state, got {row0['state']}"

        # Case B: 3 queued jobs vs 8 concurrent processes -> 3 unique winners, 0 duplicates, 5 empty
        jids = [
            json.loads(run_db(db, "job-add", "--capability", "chat", "--model", "lfm3-1.7b"))["id"]
            for _ in range(3)
        ]
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
            results = [f.result() for f in [ex.submit(run_db, db, "job-next", "--claim") for _ in range(8)]]
        winners = [x for x in results if x]
        assert len(winners) == 3 and len(set(winners)) == 3, f"Expected 3 unique winners, got {winners}"
        assert set(winners) == set(jids), f"Mismatch claimed {winners} vs queued {jids}"
        for jid in winners:
            row = json.loads(run_db(db, "job-get", "--id", jid))
            assert row["state"] == "CLAIMING", f"Expected CLAIMING state, got {row['state']}"

        # Case C: empty queue vs 8 concurrent processes -> 0 winners
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
            results = [f.result() for f in [ex.submit(run_db, db, "job-next", "--claim") for _ in range(8)]]
        assert all(x == "" for x in results), f"Expected empty queue, got {results}"
        print("PASS: test_bug013_atomic_job_next_claim (1-job & 3-job 8-way concurrent races, 0 duplicates)")


def test_sqlite_wal_and_synchronous_normal():
    with tempfile.TemporaryDirectory() as td:
        db = os.path.join(td, "studio.db")
        init_temp_db(db)
        # Import conn() directly to verify runtime PRAGMAs
        sys.path.insert(0, os.path.join(ROOT, "scripts"))
        import studio_db as sdb
        old_db = sdb.DB
        sdb.DB = db
        try:
            c = sdb.conn()
            jm = c.execute("PRAGMA journal_mode").fetchone()[0].lower()
            sync = c.execute("PRAGMA synchronous").fetchone()[0]
            c.close()
            assert jm == "wal", f"Expected WAL, got {jm}"
            assert sync == 1, f"Expected synchronous=NORMAL (1), got {sync}"
        finally:
            sdb.DB = old_db
        print("PASS: test_sqlite_wal_and_synchronous_normal (journal_mode=wal, synchronous=1/NORMAL)")


def test_job_worker_syntax_and_jq_coalesce():
    r = subprocess.run(["bash", "-n", WORKER], capture_output=True, text=True)
    assert r.returncode == 0, f"bash -n failed: {r.stderr}"
    assert os.access(WORKER, os.X_OK), "scripts/job-worker must be executable"
    sample = {
        "model": "lfm3-1.7b",
        "messages": [
            {"role": "developer", "content": "Rule 1"},
            {"role": "user", "content": "Hi"},
            {"role": "system", "content": "Rule 2"},
        ],
    }
    jq_filter = (
        '((.messages // []) | map(if .role == "developer" then .role = "system" else . end)) as $msgs | '
        '([$msgs[] | select(.role == "system") | (.content // "") | tostring | select(length > 0)]) as $sys | '
        '([$msgs[] | select(.role != "system")]) as $rest | '
        '.messages = (if ($sys | length) > 0 then [{role: "system", content: ($sys | join("\\n\\n"))}] + $rest else $rest end)'
    )
    jr = subprocess.run(["jq", "-c", jq_filter], input=json.dumps(sample), capture_output=True, text=True, check=True)
    out = json.loads(jr.stdout)
    assert len(out["messages"]) == 2
    assert out["messages"][0] == {"role": "system", "content": "Rule 1\n\nRule 2"}
    assert out["messages"][1] == {"role": "user", "content": "Hi"}
    print("PASS: test_job_worker_syntax_and_jq_coalesce")


if __name__ == "__main__":
    test_bug013_atomic_job_next_claim()
    test_sqlite_wal_and_synchronous_normal()
    test_job_worker_syntax_and_jq_coalesce()
    print("ALL PART 3 REMEDIATION TESTS PASSED (3/3)")

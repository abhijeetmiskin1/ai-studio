# Phase F.1 Stability Results

- **Full 15-Suite Independent Reproduction:** `374 passed, 0 failed, 0 skipped`, `0` hanging processes, `0` database mutations (`registry/studio.db` and `candidate/registry/studio.db` byte-for-byte unchanged).
- **Isolated Pipe-Drain Stability Test:** Confirmed concurrent stdout+stderr draining handles `128 KB` stderr + stdout cleanly in `15.9 ms` (`0` hangs), whereas sequential stdout-first draining deadlocks (`QA-F1-001`).
- **Blocked Live Stability Checks:** Interactive GUI soak, repeated LM Studio disconnect/reconnect, and Playwright Chromium launch/teardown stability remain **`BLOCKED`** by the sandbox environment.

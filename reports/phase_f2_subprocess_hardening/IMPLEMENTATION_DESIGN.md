# Implementation Design — Hardened Subprocess Lifecycle

## Architecture (`NextGenClient.swift`)
1. **`NextGenTimeoutPolicy`**: Explicit command-tiered timeout classes instead of scattered magic numbers:
   - `fastSeconds = 30s`: local DB/metadata (`kaggle-auth`, `dataset-summary`, `eval-summary`, `eval-run-detail`, `obs-summary`, `obs-trace`, `comfy-free`, `exp-summary`, `unsloth-validate`, `exp-run`).
   - `mediumSeconds = 120s`: local/HF dataset I/O & MLflow export (`dataset-import-local`, `dataset-inspect-hf`, `dataset-verify`, `exp-export-mlflow`).
   - `longSeconds = 600s`: compute & remote fetch (`kaggle-submit`, `kaggle-fetch`, `eval-run`).
   - `defaultSeconds = 60s`: fallback.
2. **`NextGenClientError`**: Distinguishes `.launchFailed`, `.timedOut`, `.cancelled`, `.nonZeroExit`, and `.emptyOutput`, scrubbing secrets from `stderrSnippet` via `PluginKeychainStore.redactSecrets(...)`.
3. **`NextGenSubprocessRunner`**:
   - Closes parent copies of pipe write ends immediately after `proc.run()`.
   - Calls `Darwin.setpgid(childPid, childPid)` for process-group isolation.
   - Drains `stdout` and `stderr` concurrently on `DispatchQueue` via `Darwin.read(fd, ...)` **before** `proc.waitUntilExit()`.
   - Caps memory at `16 MB` stdout / `2 MB` stderr with explicit `stdoutTruncated`/`stderrTruncated` flags while continuing to drain overflow bytes so the child never blocks.
   - Enforces timeout via `DispatchSourceTimer` and Swift cancellation via `withTaskCancellationHandler`, escalating `SIGTERM` -> `250 ms` grace -> `SIGKILL` to `-pid` and `pid`, reaping with `proc.waitUntilExit()`, and closing parent read FDs if a detached descendant keeps a pipe open.
   - Zero Swift 6 concurrency warnings (`ExecutionState` `@unchecked Sendable` box with `NSLock`).
4. **Backward Compatibility**: All 18 existing `NextGenClient.shared.runRaw(...)` / `.decode(...)` call sites remain source-compatible (`timeout: TimeInterval? = nil` optional parameter).

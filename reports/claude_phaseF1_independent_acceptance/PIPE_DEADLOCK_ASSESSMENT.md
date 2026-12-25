# Phase F.1 `NextGenClient.swift` Pipe-Deadlock Assessment

**Finding ID:** `QA-F1-001`
**Severity:** **`Low-to-Medium`** (Not a release-blocking security bypass, but a genuine hang vector under verbose stderr)
**Location:** `native/AIStudio/Sources/AIStudio/Core/NextGenClient.swift`, lines 31–33

## Code-Review Findings
1. **Callers (18 UI call sites):** `KaggleComputeView.swift` (`kaggle-auth`, `dataset-summary`, `kaggle-submit`, `kaggle-fetch`) and `NextGenLabsViews.swift` (`eval-summary`, `eval-run-detail`, `obs-summary`, `obs-trace`, `dataset-import-local`, `dataset-inspect-hf`, `dataset-verify`, `comfy-free`, `exp-summary`, `exp-run`, `exp-export-mlflow`).
2. **Deadlock Mechanism:** Lines 31–33 execute `outPipe.fileHandleForReading.readDataToEndOfFile()` to EOF **before** reading `errPipe`, then call `proc.waitUntilExit()`.
3. **Reachability:** Commands invoking Kaggle, HuggingFace (`dataset-inspect-hf`), Inspect AI (`eval-*`), or MLflow (`exp-export-mlflow`) can emit verbose warnings or tracebacks to `stderr`. If `stderr` exceeds the 64 KB macOS pipe buffer before the child closes `stdout`, the child blocks on `write(2)` to `stderr` while the Swift parent blocks indefinitely on `read(2)` of `outPipe`.
4. **Missing Timeout:** Unlike `MCPHub`, `NextGenClient.swift` has **no subprocess timeout** and **no process-termination watchdog**, turning a pipe stall into an indefinite hang on a `DispatchQueue.global(qos: .userInitiated)` thread.

## Safe Isolated Reproduction (Zero Repo Modifications)
- Harmless isolated child writing `131,072` bytes (`128 KB`) to `stderr` followed by `"OK\n"` to `stdout`:
  - **Sequential stdout-first read (simulating `NextGenClient.swift`):** `SEQUENTIAL_STDERR_128KB_DEADLOCK_REPRODUCED: True` (stalled > `1003.5 ms` until 1s safety guard killed child).
  - **Concurrent drain (simulating `PluginModels.swift` `PD-QA-009`):** `CONCURRENT_DRAIN_OK: True` (`15.9 ms`, `rc=0`).

## Recommended Remediation (For a Future Authorized Phase)
Port the concurrent `DispatchQueue`/`DispatchGroup` stdout+stderr drain pattern from `PluginModels.swift` into `NextGenClient.swift` and add a bounded subprocess timeout + `proc.terminate()` cleanup.

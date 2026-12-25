# Phase F.2 Independent Design & Diff Review

## Checklist Challenge Against Final Diff
1. **Concurrent Pipe Draining (`PASS`)**: Both `outPipe` and `errPipe` are drained concurrently via `Darwin.read` on `DispatchQueue` before `proc.waitUntilExit()`, and parent write FDs are closed immediately after `proc.run()`.
2. **Bounded Timeout & Termination (`PASS`)**: `DispatchSourceTimer` fires at `effectiveTimeout` (tiered `30s`/`120s`/`600s`/`60s`), sending `SIGTERM` -> `250 ms` grace -> `SIGKILL` to both `-pid` (process group) and `pid`, followed by `proc.waitUntilExit()` reaping.
3. **Detached Descendant Open-FD Guard (`PASS`)**: If a detached descendant keeps a pipe open after child exit, `drainGroup.wait(timeout:)` bounds the wait and closes parent read FDs so drain threads cannot hang forever.
4. **Cancellation Race Safety (`PASS`)**: `ExecutionState` is protected by `NSLock`; `continuation.resume` executes once after `proc.waitUntilExit()` and drain completion; `onCancel` checks `finished` before terminating `proc`.
5. **Swift 6 Concurrency Safety (`PASS`)**: Zero `#SendableClosureCaptures` warnings or errors in `NextGenClient.swift` or new test code (initial `SWIFT-12m` 15-char `sk-` test token mismatch was caught by the test runner itself and corrected to 16 chars to match `KeychainStore.swift:129`).
6. **18 Call-Site Compatibility (`PASS`)**: All 18 call sites in `KaggleComputeView.swift` and `NextGenLabsViews.swift` compile without source changes and receive appropriate timeout classes (`CALL_SITE_AUDIT.csv`).
7. **Remaining Honest Observation**: `candidate/registry/studio.db` hash changed during the legacy 15-suite Python regression run (`a76d6bbb...` -> `a33cef21...`); canonical `registry/studio.db` (`9734a341...`) and all 5 prior evidence manifests remain byte-for-byte unchanged.

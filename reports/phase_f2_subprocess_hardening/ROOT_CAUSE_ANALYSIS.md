# Root-Cause Analysis: `QA-F1-001`

## Defect Summary
In `native/AIStudio/Sources/AIStudio/Core/NextGenClient.swift` (original lines 31–33):
```swift
let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
proc.waitUntilExit()
```
1. **Two-Pipe Kernel Buffer Deadlock**: macOS pipes buffer ~64 KB (`65,536` bytes). Reading `outPipe` to EOF before draining `errPipe` causes a deadlock whenever a child process writes > 64 KB to `stderr` before closing `stdout`: the child blocks in `write(2)` on `stderr` while the parent blocks in `read(2)` on `stdout`.
2. **Unbounded Wait / Missing Timeout**: Neither `readDataToEndOfFile()` nor `waitUntilExit()` had a timeout, cancellation handler, or process-group termination, turning any pipe stall or hung Python backend into an indefinite UI hang.
3. **Unredacted Stderr**: Raw `stderr` strings were surfaced directly in `NSError` without secret redaction.

## Pre-Fix Reproduction (Phase F.1)
- Child writing `128 KB` (`131,072` bytes) to `stderr` before `"OK\n"` to `stdout`:
  - Sequential stdout-first read: **deadlocked > `1003.5 ms`** until killed.
  - Hardened Phase F.2 runner (`SWIFT-12f`): **completed in `18 ms`**, returning exact `"OK\n"` stdout and `131,072` bytes of stderr.

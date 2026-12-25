# Candidate Provenance (`QA-E-003`)

## Observation
Independent QA (`QA-E-003`) noted that `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app` is 100% byte-identical across all 5 bundle files to `native/AIStudio/build/AI Studio 1.7.0-phaseD-fix1.app`:
- `Contents/MacOS/AIStudio`: `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` (`20,985,952` B, Mach-O `arm64`, ad-hoc signed, `24/24` Swift `--unit-tests` passing).
- Total bundle files: 5 (`Info.plist`, `AIStudio`, `PkgInfo`, `AppIcon.icns`, `CodeResources`).

## Why No New `.app` Rebuild Was Performed in Phase E.1
1. Inspection of `NextGenClient.swift:10` and `PluginModels.swift:159` confirms the Swift binary executes `/usr/bin/python3` against `$HOME/AppData/Ai studio/integrations/nextgen_cli.py` externally from the repository.
2. **Zero Python files** are copied or embedded inside the `.app` bundle.
3. Consequently, Phase E.1 changes to `integrations/agent/runtime.py` take effect immediately when the existing `.app` invokes the backend, and no Swift source code changed.
4. To preserve strict provenance honesty, Phase E.1 does **not** re-tag or claim a byte-identical `.app` binary as a newly compiled native build.

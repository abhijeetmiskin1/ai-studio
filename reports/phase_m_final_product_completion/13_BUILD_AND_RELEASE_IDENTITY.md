# Phase M — 13 Build and Release Identity

**Evidence:** `raw/01_baseline_and_runtime.txt`, `native/AIStudio/Packaging/Info.plist`, `native/AIStudio/Packaging/build_app.sh`

## 1. Version Source of Truth

- `native/AIStudio/Packaging/Info.plist`: `CFBundleShortVersionString = 1.7.0`, `CFBundleVersion = 2`.
- `native/AIStudio/Packaging/build_app.sh`: Updated in Phase M with `APP_NAME="${AI_STUDIO_APP_NAME:-AI Studio $VERSION.app}"` so building a new Phase M release candidate (`AI Studio 1.7.0-phaseM-rc.app`) never overwrites frozen `AI Studio 1.7.0.app`.

## 2. Existing Frozen Bundles (Untouched)

| Bundle | Version / Build | Arch | Signing | mtime | SHA-256 |
|---|---|---|---|---|---|
| `native/AIStudio/build/AI Studio 1.7.0.app` | `1.7.0` / `2` | `arm64` | Ad-hoc (`com.abhijeet.aistudio.native`) | `2026-12-11 14:56:23` | `d7879ff1649ecb4370636f5934ad1780d5ac113a46294208999b19a434b8fd94` |
| `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app` | `1.7.0` / `1.7.0` | `arm64` | Ad-hoc (`com.abhijeet.aistudio.native`) | `2026-12-10 13:44:05` | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` |

## 3. Source Files Newer Than `AI Studio 1.7.0.app` (`14:56:23`)

17 Swift source files post-date `2026-12-11 14:56:23` (including Phase M fixes in `ContentView.swift`, `MCPToolBridge.swift`, `PluginModels.swift`, `RemediationUnitTests.swift`, plus 13 UI polish files). Per honesty rules, `AI Studio 1.7.0.app` is **not** claimed to include those 17 files; the owner must build `AI Studio 1.7.0-phaseM-rc.app` outside the sandbox (exact command in `16_OWNER_ACTIONS.md`).

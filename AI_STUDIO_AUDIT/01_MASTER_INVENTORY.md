# AI Studio — Master Feature, Route, Model, Tool & Control Inventory

Generated: 2026-12-15 | Branch: `main` (`df11261` + local audit patches)

## Summary Counts
- **UI Workspaces (`Nav` tabs):** 99
- **UI Feature Files:** 29
- **UI Interactive Controls (Buttons / Toggles / Pickers):** 233 / 11 / 66 (310 total)
- **Studio API Routes (`:17802`):** 55
- **Managed Gateway Routes (`:17817`):** 5
- **Compute Fabric Routes (`:17810`):** 21
- **MCP Servers:** 4
- **Local Model Registry Entries:** 8 (plus live runtime models)
- **SQLite Tables (`studio.db` + `compute.db`):** 47 + 7

## 1. UI Workspaces (`UI-WS-001` .. `UI-WS-099`)

| ID | Workspace Case | Status | Evidence |
|---|---|---|---|
| UI-WS-001 | `overview` | VERIFIED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-002 | `liveModels` | VERIFIED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-003 | `usage` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-004 | `observability` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-005 | `evalLab` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-006 | `compute` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-007 | `training` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-008 | `experiments` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-009 | `datasets` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-010 | `workflows` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-011 | `chat` | VERIFIED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-012 | `developer` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-013 | `magnitude` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-014 | `images` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-015 | `video` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-016 | `threeD` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-017 | `library` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-018 | `voice` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-019 | `transcription` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-020 | `music` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-021 | `audio` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-022 | `knowledge` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-023 | `calculator` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-024 | `models` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-025 | `downloads` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-026 | `runtimes` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-027 | `performance` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-028 | `jobs` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-029 | `apiServer` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-030 | `integrations` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-031 | `security` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-032 | `settings` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-033 | `help` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-034 | `.overview: return "Overview"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-035 | `.liveModels: return "Live Models"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-036 | `.usage: return "Usage"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-037 | `.observability: return "Observability Lab"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-038 | `.evalLab: return "Evaluation Lab"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-039 | `.compute: return "Compute"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-040 | `.training: return "Training"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-041 | `.experiments: return "Experiments & Comfy"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-042 | `.datasets: return "Dataset Lab"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-043 | `.workflows: return "Workflows"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-044 | `.chat: return "Chat"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-045 | `.developer: return "Developer"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-046 | `.magnitude: return "Model Optimization"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-047 | `.images: return "Image Studio"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-048 | `.video: return "Video Studio"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-049 | `.threeD: return "3D Studio"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-050 | `.library: return "Library"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-051 | `.voice: return "Voice Studio"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-052 | `.transcription: return "Transcription"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-053 | `.music: return "Music Studio"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-054 | `.audio: return "Audio Editor"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-055 | `.knowledge: return "Knowledge"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-056 | `.calculator: return "Calculator"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-057 | `.models: return "Model Library"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-058 | `.downloads: return "Downloads"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-059 | `.runtimes: return "Runtimes"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-060 | `.performance: return "Performance"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-061 | `.jobs: return "Jobs"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-062 | `.apiServer: return "API Server"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-063 | `.integrations: return "Integrations"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-064 | `.security: return "Security"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-065 | `.settings: return "Settings"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-066 | `.help: return "Help"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-067 | `.overview: return "square.grid.2x2"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-068 | `.liveModels: return "bolt.horizontal.circle"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-069 | `.usage: return "chart.bar.xaxis"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-070 | `.observability: return "waveform.path.ecg"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-071 | `.evalLab: return "checkmark.seal"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-072 | `.compute: return "cloud.fill"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-073 | `.training: return "cpu"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-074 | `.experiments: return "flask"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-075 | `.datasets: return "cylinder.split.1x2"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-076 | `.workflows: return "point.3.connected.trianglepath.dotted"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-077 | `.chat: return "bubble.left.and.bubble.right"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-078 | `.developer: return "chevron.left.forwardslash.chevron.right"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-079 | `.magnitude: return "square.stack.3d.up.fill"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-080 | `.images: return "photo"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-081 | `.video: return "film"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-082 | `.threeD: return "cube.transparent"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-083 | `.library: return "books.vertical.fill"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-084 | `.voice: return "waveform"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-085 | `.transcription: return "text.bubble"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-086 | `.music: return "music.note"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-087 | `.audio: return "slider.horizontal.3"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-088 | `.knowledge: return "books.vertical"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-089 | `.calculator: return "function"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-090 | `.models: return "cube.box"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-091 | `.downloads: return "arrow.down.circle"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-092 | `.runtimes: return "cpu"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-093 | `.performance: return "chart.xyaxis.line"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-094 | `.jobs: return "list.bullet.rectangle"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-095 | `.apiServer: return "network"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-096 | `.integrations: return "puzzlepiece.extension"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-097 | `.security: return "lock.shield"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-098 | `.settings: return "gearshape"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |
| UI-WS-099 | `.help: return "questionmark.circle"` | DISCOVERED | `native/AIStudio/Sources/AIStudio/Core/AppState.swift` |

## 2. UI Interactive Controls by Feature View (`UI-CTL-001` ..)

| ID | File | Kind | Label | Status |
|---|---|---|---|---|
| UI-CTL-001 | `APIServerView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-002 | `APIServerView.swift` | Button | `Copy` | DISCOVERED |
| UI-CTL-003 | `APIServerView.swift` | Button | `Copy Anthropic Base URL` | DISCOVERED |
| UI-CTL-004 | `APIServerView.swift` | Button | `Copy Base URL` | DISCOVERED |
| UI-CTL-005 | `APIServerView.swift` | Button | `Copy Env Export` | DISCOVERED |
| UI-CTL-006 | `APIServerView.swift` | Button | `Copy Launch Command` | DISCOVERED |
| UI-CTL-007 | `APIServerView.swift` | Button | `Copy Model ID (local)` | DISCOVERED |
| UI-CTL-008 | `APIServerView.swift` | Button | `Copy OpenAI Base URL` | DISCOVERED |
| UI-CTL-009 | `APIServerView.swift` | Button | `Copy code` | DISCOVERED |
| UI-CTL-010 | `APIServerView.swift` | Button | `Copy curl` | DISCOVERED |
| UI-CTL-011 | `APIServerView.swift` | Button | `Copy settings.json` | DISCOVERED |
| UI-CTL-012 | `APIServerView.swift` | Button | `Copy token` | DISCOVERED |
| UI-CTL-013 | `APIServerView.swift` | Button | `Create client` | DISCOVERED |
| UI-CTL-014 | `APIServerView.swift` | Button | `Dismiss` | DISCOVERED |
| UI-CTL-015 | `APIServerView.swift` | Button | `Generate code` | DISCOVERED |
| UI-CTL-016 | `APIServerView.swift` | Button | `Open usage` | DISCOVERED |
| UI-CTL-017 | `APIServerView.swift` | Button | `Revoke` | DISCOVERED |
| UI-CTL-018 | `APIServerView.swift` | Button | `Revoke token` | DISCOVERED |
| UI-CTL-019 | `APIServerView.swift` | Button | `Rotate` | DISCOVERED |
| UI-CTL-020 | `APIServerView.swift` | Button | `Start Gateway` | DISCOVERED |
| UI-CTL-021 | `APIServerView.swift` | Button | `Test` | DISCOVERED |
| UI-CTL-022 | `APIServerView.swift` | Button | `Test connection` | DISCOVERED |
| UI-CTL-023 | `APIServerView.swift` | Button | `Usage` | DISCOVERED |
| UI-CTL-024 | `APIServerView.swift` | Picker | `Agent` | DISCOVERED |
| UI-CTL-025 | `APIServerView.swift` | Picker | `Platform` | DISCOVERED |
| UI-CTL-026 | `APIServerView.swift` | Picker | `Status` | DISCOVERED |
| UI-CTL-027 | `AddProviderView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-028 | `AddProviderView.swift` | Picker | `Connection type` | DISCOVERED |
| UI-CTL-029 | `ChatView.swift` | Button | `Advanced inference settings…` | DISCOVERED |
| UI-CTL-030 | `ChatView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-031 | `ChatView.swift` | Button | `Copy error` | DISCOVERED |
| UI-CTL-032 | `ChatView.swift` | Button | `Copy transcript` | DISCOVERED |
| UI-CTL-033 | `ChatView.swift` | Button | `Delete` | DISCOVERED |
| UI-CTL-034 | `ChatView.swift` | Button | `Delete conversation` | DISCOVERED |
| UI-CTL-035 | `ChatView.swift` | Button | `Hosted ModelScope chat…` | DISCOVERED |
| UI-CTL-036 | `ChatView.swift` | Button | `Model Optimization…` | DISCOVERED |
| UI-CTL-037 | `ChatView.swift` | Button | `Model settings` | DISCOVERED |
| UI-CTL-038 | `ChatView.swift` | Button | `Model settings…` | DISCOVERED |
| UI-CTL-039 | `ChatView.swift` | Button | `New chat` | DISCOVERED |
| UI-CTL-040 | `ChatView.swift` | Button | `Open` | DISCOVERED |
| UI-CTL-041 | `ChatView.swift` | Button | `Open Live Models` | DISCOVERED |
| UI-CTL-042 | `ChatView.swift` | Button | `Open model settings` | DISCOVERED |
| UI-CTL-043 | `ChatView.swift` | Button | `Regenerate` | DISCOVERED |
| UI-CTL-044 | `ChatView.swift` | Button | `Rename…` | DISCOVERED |
| UI-CTL-045 | `ChatView.swift` | Button | `Retry` | DISCOVERED |
| UI-CTL-046 | `ChatView.swift` | Button | `Reveal conversation storage` | DISCOVERED |
| UI-CTL-047 | `ChatView.swift` | Button | `Save as defaults` | DISCOVERED |
| UI-CTL-048 | `ChatView.swift` | Button | `Stop` | DISCOVERED |
| UI-CTL-049 | `ChatView.swift` | Button | `Unload` | DISCOVERED |
| UI-CTL-050 | `ChatView.swift` | Button | `View job` | DISCOVERED |
| UI-CTL-051 | `ChatView.swift` | Toggle | `Adaptive output budget` | DISCOVERED |
| UI-CTL-052 | `ChatView.swift` | Toggle | `Auto-route each message` | DISCOVERED |
| UI-CTL-053 | `ChatView.swift` | Toggle | `Conversation sidebar` | DISCOVERED |
| UI-CTL-054 | `ChatView.swift` | Toggle | `Model inspector` | DISCOVERED |
| UI-CTL-055 | `ChatView.swift` | Toggle | `Return sends the message` | DISCOVERED |
| UI-CTL-056 | `ChatView.swift` | Picker | `Profile` | DISCOVERED |
| UI-CTL-057 | `ChatView.swift` | Picker | `Reasoning effort` | DISCOVERED |
| UI-CTL-058 | `ChatView.swift` | Picker | `Vision model` | DISCOVERED |
| UI-CTL-059 | `ColabComputeView.swift` | Button | `Authorize and Run` | DISCOVERED |
| UI-CTL-060 | `ColabComputeView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-061 | `ColabComputeView.swift` | Button | `Check Credentials` | DISCOVERED |
| UI-CTL-062 | `ColabComputeView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-063 | `ColabComputeView.swift` | Button | `Connect in Terminal` | DISCOVERED |
| UI-CTL-064 | `ColabComputeView.swift` | Button | `Disconnect` | DISCOVERED |
| UI-CTL-065 | `ColabComputeView.swift` | Button | `Discover Tools` | DISCOVERED |
| UI-CTL-066 | `ColabComputeView.swift` | Button | `List Sessions` | DISCOVERED |
| UI-CTL-067 | `ColabComputeView.swift` | Button | `Pair Existing Notebook` | DISCOVERED |
| UI-CTL-068 | `ColabComputeView.swift` | Button | `Refresh Status` | DISCOVERED |
| UI-CTL-069 | `ColabComputeView.swift` | Button | `Release Session` | DISCOVERED |
| UI-CTL-070 | `ColabComputeView.swift` | Button | `Run CPU Check` | DISCOVERED |
| UI-CTL-071 | `ColabComputeView.swift` | Button | `Test T4 GPU` | DISCOVERED |
| UI-CTL-072 | `ColabComputeView.swift` | Button | `Usage & Balance` | DISCOVERED |
| UI-CTL-073 | `ColabComputeView.swift` | Picker | `Accelerator` | DISCOVERED |
| UI-CTL-074 | `ComputeConnectionWizard.swift` | Button | `Back` | DISCOVERED |
| UI-CTL-075 | `ComputeConnectionWizard.swift` | Button | `Continue` | DISCOVERED |
| UI-CTL-076 | `ComputeConnectionWizard.swift` | Button | `Dismiss` | DISCOVERED |
| UI-CTL-077 | `ComputeConnectionWizard.swift` | Button | `Open modelscope.ai` | DISCOVERED |
| UI-CTL-078 | `ComputeConnectionWizard.swift` | Button | `Remove saved token` | DISCOVERED |
| UI-CTL-079 | `ComputeConnectionWizard.swift` | Button | `Save to Keychain` | DISCOVERED |
| UI-CTL-080 | `ComputeFabricView.swift` | Button | `Add Provider` | DISCOVERED |
| UI-CTL-081 | `ComputeFabricView.swift` | Button | `Advanced Submit` | DISCOVERED |
| UI-CTL-082 | `ComputeFabricView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-083 | `ComputeFabricView.swift` | Button | `Colab` | DISCOVERED |
| UI-CTL-084 | `ComputeFabricView.swift` | Button | `Configure` | DISCOVERED |
| UI-CTL-085 | `ComputeFabricView.swift` | Button | `Connect` | DISCOVERED |
| UI-CTL-086 | `ComputeFabricView.swift` | Button | `Copy example` | DISCOVERED |
| UI-CTL-087 | `ComputeFabricView.swift` | Button | `Disconnect` | DISCOVERED |
| UI-CTL-088 | `ComputeFabricView.swift` | Button | `Dismiss` | DISCOVERED |
| UI-CTL-089 | `ComputeFabricView.swift` | Button | `Hosted Chat` | DISCOVERED |
| UI-CTL-090 | `ComputeFabricView.swift` | Button | `Import` | DISCOVERED |
| UI-CTL-091 | `ComputeFabricView.swift` | Button | `Kaggle` | DISCOVERED |
| UI-CTL-092 | `ComputeFabricView.swift` | Button | `Open Provider` | DISCOVERED |
| UI-CTL-093 | `ComputeFabricView.swift` | Button | `Package` | DISCOVERED |
| UI-CTL-094 | `ComputeFabricView.swift` | Button | `Provider Dashboard` | DISCOVERED |
| UI-CTL-095 | `ComputeFabricView.swift` | Button | `Show all` | DISCOVERED |
| UI-CTL-096 | `ComputeFabricView.swift` | Button | `View Jobs` | DISCOVERED |
| UI-CTL-097 | `ComputeFabricView.swift` | Picker | `Capability` | DISCOVERED |
| UI-CTL-098 | `ComputeFabricView.swift` | Picker | `Execution policy` | DISCOVERED |
| UI-CTL-099 | `ComputeFabricView.swift` | Picker | `Node` | DISCOVERED |
| UI-CTL-100 | `ComputeFabricView.swift` | Picker | `Operation` | DISCOVERED |
| UI-CTL-101 | `ComputeFabricView.swift` | Picker | `Privacy` | DISCOVERED |
| UI-CTL-102 | `ComputeFabricView.swift` | Picker | `Provider` | DISCOVERED |
| UI-CTL-103 | `ComputeFabricView.swift` | Picker | `State` | DISCOVERED |
| UI-CTL-104 | `HostedChatView.swift` | Button | `Clear` | DISCOVERED |
| UI-CTL-105 | `HostedChatView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-106 | `HostedChatView.swift` | Toggle | `Enter a model id manually` | DISCOVERED |
| UI-CTL-107 | `HostedChatView.swift` | Toggle | `Stream` | DISCOVERED |
| UI-CTL-108 | `HostedChatView.swift` | Picker | `Model` | DISCOVERED |
| UI-CTL-109 | `HostedChatView.swift` | Picker | `Transport` | DISCOVERED |
| UI-CTL-110 | `ImageStudioView.swift` | Button | `Choose image…` | DISCOVERED |
| UI-CTL-111 | `ImageStudioView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-112 | `ImageStudioView.swift` | Button | `Edit` | DISCOVERED |
| UI-CTL-113 | `ImageStudioView.swift` | Button | `Generate` | DISCOVERED |
| UI-CTL-114 | `ImageStudioView.swift` | Button | `Reveal` | DISCOVERED |
| UI-CTL-115 | `ImageStudioView.swift` | Button | `Use as edit source` | DISCOVERED |
| UI-CTL-116 | `ImageStudioView.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-117 | `ImageStudioView.swift` | Picker | `Size` | DISCOVERED |
| UI-CTL-118 | `JobsView.swift` | Button | `Cancel Job` | DISCOVERED |
| UI-CTL-119 | `JobsView.swift` | Button | `Cancel job` | DISCOVERED |
| UI-CTL-120 | `JobsView.swift` | Button | `Copy Diagnostics` | DISCOVERED |
| UI-CTL-121 | `JobsView.swift` | Button | `Keep running` | DISCOVERED |
| UI-CTL-122 | `JobsView.swift` | Button | `Reveal Output` | DISCOVERED |
| UI-CTL-123 | `JobsView.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-124 | `KaggleComputeView.swift` | Button | `Authorize and Submit` | DISCOVERED |
| UI-CTL-125 | `KaggleComputeView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-126 | `KaggleComputeView.swift` | Button | `Check Credentials` | DISCOVERED |
| UI-CTL-127 | `KaggleComputeView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-128 | `KaggleComputeView.swift` | Button | `Connect Kaggle` | DISCOVERED |
| UI-CTL-129 | `KaggleComputeView.swift` | Button | `Disconnect` | DISCOVERED |
| UI-CTL-130 | `KaggleComputeView.swift` | Button | `Download & Import Telemetry` | DISCOVERED |
| UI-CTL-131 | `KaggleComputeView.swift` | Button | `GPU T4 x2 Smoke` | DISCOVERED |
| UI-CTL-132 | `KaggleComputeView.swift` | Button | `Logs` | DISCOVERED |
| UI-CTL-133 | `KaggleComputeView.swift` | Button | `Refresh Status` | DISCOVERED |
| UI-CTL-134 | `KaggleComputeView.swift` | Button | `Unsloth T4 Train (\(maxSteps) steps)` | DISCOVERED |
| UI-CTL-135 | `KaggleComputeView.swift` | Picker | `Accelerator` | DISCOVERED |
| UI-CTL-136 | `KaggleComputeView.swift` | Picker | `Training Dataset (Dataset Lab SHA-256 Verified)` | DISCOVERED |
| UI-CTL-137 | `KaggleComputeView.swift` | Picker | `Unsloth Base Model (4-bit QLoRA)` | DISCOVERED |
| UI-CTL-138 | `KnowledgeAndToolsViews.swift` | Button | `Ask` | DISCOVERED |
| UI-CTL-139 | `KnowledgeAndToolsViews.swift` | Button | `Choose file…` | DISCOVERED |
| UI-CTL-140 | `KnowledgeAndToolsViews.swift` | Button | `Choose tests…` | DISCOVERED |
| UI-CTL-141 | `KnowledgeAndToolsViews.swift` | Button | `Compute` | DISCOVERED |
| UI-CTL-142 | `KnowledgeAndToolsViews.swift` | Button | `Copy code` | DISCOVERED |
| UI-CTL-143 | `KnowledgeAndToolsViews.swift` | Button | `Export…` | DISCOVERED |
| UI-CTL-144 | `KnowledgeAndToolsViews.swift` | Button | `Index` | DISCOVERED |
| UI-CTL-145 | `KnowledgeAndToolsViews.swift` | Button | `Run` | DISCOVERED |
| UI-CTL-146 | `KnowledgeAndToolsViews.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-147 | `KnowledgeAndToolsViews.swift` | Picker | `Model` | DISCOVERED |
| UI-CTL-148 | `LibraryView.swift` | Button | `Copy Path` | DISCOVERED |
| UI-CTL-149 | `LibraryView.swift` | Button | `Open in Player` | DISCOVERED |
| UI-CTL-150 | `LibraryView.swift` | Button | `Open video` | DISCOVERED |
| UI-CTL-151 | `LibraryView.swift` | Button | `Refresh` | DISCOVERED |
| UI-CTL-152 | `LibraryView.swift` | Button | `Reveal in Finder` | DISCOVERED |
| UI-CTL-153 | `LibraryView.swift` | Button | `Save to Downloads` | DISCOVERED |
| UI-CTL-154 | `LibraryView.swift` | Picker | `Filter` | DISCOVERED |
| UI-CTL-155 | `LibraryView.swift` | Picker | `View` | DISCOVERED |
| UI-CTL-156 | `LiveModelsView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-157 | `LiveModelsView.swift` | Button | `Chat` | DISCOVERED |
| UI-CTL-158 | `LiveModelsView.swift` | Button | `Connect API` | DISCOVERED |
| UI-CTL-159 | `LiveModelsView.swift` | Button | `Details` | DISCOVERED |
| UI-CTL-160 | `LiveModelsView.swift` | Button | `Force` | DISCOVERED |
| UI-CTL-161 | `LiveModelsView.swift` | Button | `Force Unload` | DISCOVERED |
| UI-CTL-162 | `LiveModelsView.swift` | Button | `Model Optimization` | DISCOVERED |
| UI-CTL-163 | `LiveModelsView.swift` | Button | `Settings` | DISCOVERED |
| UI-CTL-164 | `LiveModelsView.swift` | Button | `Stop` | DISCOVERED |
| UI-CTL-165 | `LiveModelsView.swift` | Button | `Switch` | DISCOVERED |
| UI-CTL-166 | `LiveModelsView.swift` | Button | `Unload` | DISCOVERED |
| UI-CTL-167 | `LiveModelsView.swift` | Button | `Users` | DISCOVERED |
| UI-CTL-168 | `LiveModelsView.swift` | Toggle | `On-demand` | DISCOVERED |
| UI-CTL-169 | `MagnitudeView.swift` | Button | `Apply Drafter` | DISCOVERED |
| UI-CTL-170 | `MagnitudeView.swift` | Button | `Benchmark` | DISCOVERED |
| UI-CTL-171 | `MagnitudeView.swift` | Button | `Cancel Pull` | DISCOVERED |
| UI-CTL-172 | `MagnitudeView.swift` | Button | `Chat` | DISCOVERED |
| UI-CTL-173 | `MagnitudeView.swift` | Button | `Connect` | DISCOVERED |
| UI-CTL-174 | `MagnitudeView.swift` | Button | `Copy` | DISCOVERED |
| UI-CTL-175 | `MagnitudeView.swift` | Button | `Copy ID` | DISCOVERED |
| UI-CTL-176 | `MagnitudeView.swift` | Button | `Copy Log Tail` | DISCOVERED |
| UI-CTL-177 | `MagnitudeView.swift` | Button | `Disable` | DISCOVERED |
| UI-CTL-178 | `MagnitudeView.swift` | Button | `Enable` | DISCOVERED |
| UI-CTL-179 | `MagnitudeView.swift` | Button | `Inspect` | DISCOVERED |
| UI-CTL-180 | `MagnitudeView.swift` | Button | `Inspect Placement` | DISCOVERED |
| UI-CTL-181 | `MagnitudeView.swift` | Button | `Load` | DISCOVERED |
| UI-CTL-182 | `MagnitudeView.swift` | Button | `Load Optimized` | DISCOVERED |
| UI-CTL-183 | `MagnitudeView.swift` | Button | `Pull Model` | DISCOVERED |
| UI-CTL-184 | `MagnitudeView.swift` | Button | `Remove` | DISCOVERED |
| UI-CTL-185 | `MagnitudeView.swift` | Button | `Search HF` | DISCOVERED |
| UI-CTL-186 | `MagnitudeView.swift` | Button | `Unload` | DISCOVERED |
| UI-CTL-187 | `MagnitudeView.swift` | Button | `Unload Standard Models` | DISCOVERED |
| UI-CTL-188 | `MagnitudeView.swift` | Picker | `Drafter` | DISCOVERED |
| UI-CTL-189 | `MagnitudeView.swift` | Picker | `Section` | DISCOVERED |
| UI-CTL-190 | `ManagementViews.swift` | Button | `Add` | DISCOVERED |
| UI-CTL-191 | `ManagementViews.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-192 | `ManagementViews.swift` | Button | `Copy Claude Code command` | DISCOVERED |
| UI-CTL-193 | `ManagementViews.swift` | Button | `Copy Claude Desktop JSON` | DISCOVERED |
| UI-CTL-194 | `ManagementViews.swift` | Button | `Open configuration` | DISCOVERED |
| UI-CTL-195 | `ManagementViews.swift` | Button | `Open reports` | DISCOVERED |
| UI-CTL-196 | `ManagementViews.swift` | Button | `Refresh` | DISCOVERED |
| UI-CTL-197 | `ManagementViews.swift` | Button | `Remove` | DISCOVERED |
| UI-CTL-198 | `ManagementViews.swift` | Button | `Remove Server` | DISCOVERED |
| UI-CTL-199 | `ManagementViews.swift` | Button | `Restart` | DISCOVERED |
| UI-CTL-200 | `ManagementViews.swift` | Button | `Test LM Studio` | DISCOVERED |
| UI-CTL-201 | `ManagementViews.swift` | Button | `Test Studio API` | DISCOVERED |
| UI-CTL-202 | `ManagementViews.swift` | Button | `Test credential` | DISCOVERED |
| UI-CTL-203 | `ManagementViews.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-204 | `ManagementViews.swift` | Picker | `Appearance` | DISCOVERED |
| UI-CTL-205 | `ManagementViews.swift` | Picker | `Section` | DISCOVERED |
| UI-CTL-206 | `ModelDetailView.swift` | Button | `Cancel request` | DISCOVERED |
| UI-CTL-207 | `ModelDetailView.swift` | Button | `Chat` | DISCOVERED |
| UI-CTL-208 | `ModelDetailView.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-209 | `ModelDetailView.swift` | Button | `Copy identifier` | DISCOVERED |
| UI-CTL-210 | `ModelDetailView.swift` | Button | `Open models folder` | DISCOVERED |
| UI-CTL-211 | `ModelDetailView.swift` | Button | `Open upstream` | DISCOVERED |
| UI-CTL-212 | `ModelDetailView.swift` | Button | `Unload` | DISCOVERED |
| UI-CTL-213 | `ModelDetailView.swift` | Button | `Unload Optimized` | DISCOVERED |
| UI-CTL-214 | `ModelDetailView.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-215 | `ModelDetailView.swift` | Picker | `Page` | DISCOVERED |
| UI-CTL-216 | `ModelLibraryView.swift` | Button | `Cancel` | DISCOVERED |
| UI-CTL-217 | `ModelLibraryView.swift` | Button | `Chat` | DISCOVERED |
| UI-CTL-218 | `ModelLibraryView.swift` | Button | `Copy identifier` | DISCOVERED |
| UI-CTL-219 | `ModelLibraryView.swift` | Button | `Open model folder` | DISCOVERED |
| UI-CTL-220 | `ModelLibraryView.swift` | Button | `Open upstream source` | DISCOVERED |
| UI-CTL-221 | `ModelLibraryView.swift` | Button | `Unload` | DISCOVERED |
| UI-CTL-222 | `ModelLibraryView.swift` | Button | `Unload Optimized` | DISCOVERED |
| UI-CTL-223 | `ModelLibraryView.swift` | Picker | `Context length` | DISCOVERED |
| UI-CTL-224 | `ModelLibraryView.swift` | Picker | `Filter` | DISCOVERED |
| UI-CTL-225 | `ModelLibraryView.swift` | Picker | `Sort` | DISCOVERED |
| UI-CTL-226 | `NextGenLabsViews.swift` | Button | `Free MPS Memory` | DISCOVERED |
| UI-CTL-227 | `NextGenLabsViews.swift` | Button | `Import Local…` | DISCOVERED |
| UI-CTL-228 | `NextGenLabsViews.swift` | Button | `Inspect` | DISCOVERED |
| UI-CTL-229 | `NextGenLabsViews.swift` | Button | `Reveal Report JSON` | DISCOVERED |
| UI-CTL-230 | `NextGenLabsViews.swift` | Button | `Reveal in Finder` | DISCOVERED |
| UI-CTL-231 | `NextGenLabsViews.swift` | Button | `Validate` | DISCOVERED |
| UI-CTL-232 | `NextGenLabsViews.swift` | Button | `Verify SHA-256` | DISCOVERED |
| UI-CTL-233 | `NextGenLabsViews.swift` | Toggle | `4-bit QLoRA` | DISCOVERED |
| UI-CTL-234 | `NextGenLabsViews.swift` | Toggle | `BF16` | DISCOVERED |
| UI-CTL-235 | `NextGenLabsViews.swift` | Picker | `Model` | DISCOVERED |
| UI-CTL-236 | `NextGenLabsViews.swift` | Picker | `Model Size` | DISCOVERED |
| UI-CTL-237 | `NextGenLabsViews.swift` | Picker | `Suite` | DISCOVERED |
| UI-CTL-238 | `NextGenLabsViews.swift` | Picker | `Target` | DISCOVERED |
| UI-CTL-239 | `OverviewView.swift` | Button | `Chat` | DISCOVERED |
| UI-CTL-240 | `OverviewView.swift` | Button | `Model Optimization` | DISCOVERED |
| UI-CTL-241 | `OverviewView.swift` | Button | `Open Jobs` | DISCOVERED |
| UI-CTL-242 | `OverviewView.swift` | Button | `Open Models` | DISCOVERED |
| UI-CTL-243 | `OverviewView.swift` | Button | `Unload Studio Models` | DISCOVERED |
| UI-CTL-244 | `PerformanceView.swift` | Button | `Check Health` | DISCOVERED |
| UI-CTL-245 | `PerformanceView.swift` | Button | `Stop Studio Services` | DISCOVERED |
| UI-CTL-246 | `PluginMarketplaceView.swift` | Button | `Install` | DISCOVERED |
| UI-CTL-247 | `PluginMarketplaceView.swift` | Button | `Remove` | DISCOVERED |
| UI-CTL-248 | `PluginMarketplaceView.swift` | Button | `Save to Keychain` | DISCOVERED |
| UI-CTL-249 | `PluginMarketplaceView.swift` | Button | `Uninstall` | DISCOVERED |
| UI-CTL-250 | `PluginMarketplaceView.swift` | Button | `Validate Manifest` | DISCOVERED |
| UI-CTL-251 | `PluginMarketplaceView.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-252 | `PluginMarketplaceView.swift` | Picker | `Plugin` | DISCOVERED |
| UI-CTL-253 | `RemoteConnectionWizard.swift` | Button | `Close` | DISCOVERED |
| UI-CTL-254 | `RemoteConnectionWizard.swift` | Button | `Copy Job Cell` | DISCOVERED |
| UI-CTL-255 | `RemoteConnectionWizard.swift` | Button | `Copy Setup Cell` | DISCOVERED |
| UI-CTL-256 | `RemoteConnectionWizard.swift` | Button | `Open Notebook` | DISCOVERED |
| UI-CTL-257 | `RemoteConnectionWizard.swift` | Picker | `Capability` | DISCOVERED |
| UI-CTL-258 | `RemoteConnectionWizard.swift` | Picker | `Operation` | DISCOVERED |
| UI-CTL-259 | `RemoteConnectionWizard.swift` | Picker | `Resource` | DISCOVERED |
| UI-CTL-260 | `TrainingStudioView.swift` | Button | `Build Manifest` | DISCOVERED |
| UI-CTL-261 | `TrainingStudioView.swift` | Button | `Choose…` | DISCOVERED |
| UI-CTL-262 | `TrainingStudioView.swift` | Button | `Copy` | DISCOVERED |
| UI-CTL-263 | `TrainingStudioView.swift` | Button | `Copy JSON` | DISCOVERED |
| UI-CTL-264 | `TrainingStudioView.swift` | Button | `Open Colab Compute…` | DISCOVERED |
| UI-CTL-265 | `TrainingStudioView.swift` | Button | `Open Kaggle Compute…` | DISCOVERED |
| UI-CTL-266 | `TrainingStudioView.swift` | Button | `Paste from clipboard` | DISCOVERED |
| UI-CTL-267 | `TrainingStudioView.swift` | Button | `Start Training` | DISCOVERED |
| UI-CTL-268 | `TrainingStudioView.swift` | Picker | `Goal` | DISCOVERED |
| UI-CTL-269 | `TrainingStudioView.swift` | Picker | `Preset` | DISCOVERED |
| UI-CTL-270 | `TrainingStudioView.swift` | Picker | `Resource` | DISCOVERED |
| UI-CTL-271 | `UsageView.swift` | Button | `Clear filters` | DISCOVERED |
| UI-CTL-272 | `UsageView.swift` | Button | `Export CSV…` | DISCOVERED |
| UI-CTL-273 | `UsageView.swift` | Button | `Export JSON…` | DISCOVERED |
| UI-CTL-274 | `UsageView.swift` | Button | `Show 50 more (\(events.count - visibleEvents.count) remaining)` | DISCOVERED |
| UI-CTL-275 | `UsageView.swift` | Button | `\(row.requests ?? 0)` | DISCOVERED |
| UI-CTL-276 | `UsageView.swift` | Picker | `(unnamed picker)` | DISCOVERED |
| UI-CTL-277 | `UsageView.swift` | Picker | `Bucket` | DISCOVERED |
| UI-CTL-278 | `UsageView.swift` | Picker | `Capability` | DISCOVERED |
| UI-CTL-279 | `UsageView.swift` | Picker | `Chart` | DISCOVERED |
| UI-CTL-280 | `UsageView.swift` | Picker | `Client` | DISCOVERED |
| UI-CTL-281 | `UsageView.swift` | Picker | `Model` | DISCOVERED |
| UI-CTL-282 | `UsageView.swift` | Picker | `Range` | DISCOVERED |
| UI-CTL-283 | `VideoStudioView.swift` | Button | `Draft` | DISCOVERED |
| UI-CTL-284 | `VideoStudioView.swift` | Button | `High` | DISCOVERED |
| UI-CTL-285 | `VideoStudioView.swift` | Button | `Open` | DISCOVERED |
| UI-CTL-286 | `VideoStudioView.swift` | Button | `Open Compute Fabric` | DISCOVERED |
| UI-CTL-287 | `VideoStudioView.swift` | Button | `Reveal` | DISCOVERED |
| UI-CTL-288 | `VideoStudioView.swift` | Button | `Standard` | DISCOVERED |
| UI-CTL-289 | `VideoStudioView.swift` | Button | `Stop` | DISCOVERED |
| UI-CTL-290 | `VideoStudioView.swift` | Toggle | `Fast mode (RIFE interpolation)` | DISCOVERED |
| UI-CTL-291 | `VideoStudioView.swift` | Picker | `Engine` | DISCOVERED |
| UI-CTL-292 | `VoiceAndAudioViews.swift` | Button | `Copy` | DISCOVERED |
| UI-CTL-293 | `VoiceAndAudioViews.swift` | Button | `Export…` | DISCOVERED |
| UI-CTL-294 | `VoiceAndAudioViews.swift` | Button | `Generate` | DISCOVERED |
| UI-CTL-295 | `VoiceAndAudioViews.swift` | Button | `High` | DISCOVERED |
| UI-CTL-296 | `VoiceAndAudioViews.swift` | Button | `Import…` | DISCOVERED |
| UI-CTL-297 | `VoiceAndAudioViews.swift` | Button | `Play` | DISCOVERED |
| UI-CTL-298 | `VoiceAndAudioViews.swift` | Button | `Run` | DISCOVERED |
| UI-CTL-299 | `VoiceAndAudioViews.swift` | Button | `Short` | DISCOVERED |
| UI-CTL-300 | `VoiceAndAudioViews.swift` | Button | `Standard` | DISCOVERED |
| UI-CTL-301 | `VoiceAndAudioViews.swift` | Button | `Transcribe` | DISCOVERED |
| UI-CTL-302 | `VoiceAndAudioViews.swift` | Picker | `Audio` | DISCOVERED |
| UI-CTL-303 | `VoiceAndAudioViews.swift` | Picker | `Engine` | DISCOVERED |
| UI-CTL-304 | `VoiceAndAudioViews.swift` | Picker | `Format` | DISCOVERED |
| UI-CTL-305 | `VoiceAndAudioViews.swift` | Picker | `Input` | DISCOVERED |
| UI-CTL-306 | `VoiceAndAudioViews.swift` | Picker | `Language` | DISCOVERED |
| UI-CTL-307 | `VoiceAndAudioViews.swift` | Picker | `Operation` | DISCOVERED |
| UI-CTL-308 | `VoiceAndAudioViews.swift` | Picker | `Rate` | DISCOVERED |
| UI-CTL-309 | `VoiceAndAudioViews.swift` | Picker | `Second file` | DISCOVERED |
| UI-CTL-310 | `VoiceAndAudioViews.swift` | Picker | `Voice` | DISCOVERED |

## 3. Studio API Routes (`API-001` .. `API-055`)

| ID | Method | Path | Source | Status |
|---|---|---|---|---|
| API-001 | `GET` | `db:*` | `scripts/studio_api.py:292` | DISCOVERED |
| API-002 | `GET` | `db:*` | `scripts/studio_api.py:310` | DISCOVERED |
| API-003 | `GET` | `db:*` | `scripts/studio_api.py:312` | DISCOVERED |
| API-004 | `GET` | `db:*` | `scripts/studio_api.py:320` | DISCOVERED |
| API-005 | `GET` | `db:*` | `scripts/studio_api.py:321` | DISCOVERED |
| API-006 | `GET` | `/healthz` | `scripts/studio_api.py:1214` | DISCOVERED |
| API-007 | `GET` | `/api/v1/*` | `scripts/studio_api.py:1247` | DISCOVERED |
| API-008 | `GET` | `/api/whoami` | `scripts/studio_api.py:1262` | DISCOVERED |
| API-009 | `GET` | `/api/status` | `scripts/studio_api.py:1268` | DISCOVERED |
| API-010 | `GET` | `/api/models` | `scripts/studio_api.py:1272` | DISCOVERED |
| API-011 | `GET` | `/api/usage/*` | `scripts/studio_api.py:1276` | DISCOVERED |
| API-012 | `GET` | `/api/clients` | `scripts/studio_api.py:1280` | DISCOVERED |
| API-013 | `GET` | `/api/leases` | `scripts/studio_api.py:1289` | DISCOVERED |
| API-014 | `GET` | `/api/usage` | `scripts/studio_api.py:1298` | DISCOVERED |
| API-015 | `GET` | `/api/route` | `scripts/studio_api.py:1306` | DISCOVERED |
| API-016 | `GET` | `/api/memory` | `scripts/studio_api.py:1316` | DISCOVERED |
| API-017 | `GET` | `/api/capabilities` | `scripts/studio_api.py:1332` | DISCOVERED |
| API-018 | `GET` | `/api/jobs` | `scripts/studio_api.py:1342` | DISCOVERED |
| API-019 | `GET` | `/api/jobs/*` | `scripts/studio_api.py:1355` | DISCOVERED |
| API-020 | `GET` | `/api/jobs/*` | `scripts/studio_api.py:1377` | DISCOVERED |
| API-021 | `GET` | `/api/approvals` | `scripts/studio_api.py:1394` | DISCOVERED |
| API-022 | `GET` | `/api/downloads` | `scripts/studio_api.py:1402` | DISCOVERED |
| API-023 | `GET` | `/api/benchmarks` | `scripts/studio_api.py:1407` | DISCOVERED |
| API-024 | `GET` | `/api/artifacts` | `scripts/studio_api.py:1419` | DISCOVERED |
| API-025 | `GET` | `/api/artifacts/*` | `scripts/studio_api.py:1433` | DISCOVERED |
| API-026 | `GET` | `/api/artifacts/*` | `scripts/studio_api.py:1446` | DISCOVERED |
| API-027 | `GET` | `/api/outputs` | `scripts/studio_api.py:1458` | DISCOVERED |
| API-028 | `GET` | `/api/security` | `scripts/studio_api.py:1476` | DISCOVERED |
| API-029 | `GET` | `/api/magnitude/status` | `scripts/studio_api.py:1481` | DISCOVERED |
| API-030 | `GET` | `/api/storage` | `scripts/studio_api.py:1485` | DISCOVERED |
| API-031 | `GET` | `/api/job-output/*` | `scripts/studio_api.py:1491` | DISCOVERED |
| API-032 | `GET` | `/api/outputs/*` | `scripts/studio_api.py:1503` | DISCOVERED |
| API-033 | `GET` | `db:gw_output/*` | `scripts/studio_api.py:1511` | DISCOVERED |
| API-034 | `GET` | `/api/v1/*` | `scripts/studio_api.py:1635` | DISCOVERED |
| API-035 | `DELETE` | `/api/v1/*` | `scripts/studio_api.py:1662` | DISCOVERED |
| API-036 | `POST` | `/api/login` | `scripts/studio_api.py:1683` | DISCOVERED |
| API-037 | `POST` | `/api/v1/pairing/claim` | `scripts/studio_api.py:1708` | DISCOVERED |
| API-038 | `POST` | `/api/v1/*` | `scripts/studio_api.py:1738` | DISCOVERED |
| API-039 | `POST` | `/api/clients` | `scripts/studio_api.py:1753` | DISCOVERED |
| API-040 | `POST` | `/api/clients/*` | `scripts/studio_api.py:1782` | DISCOVERED |
| API-041 | `POST` | `/api/magnitude/action` | `scripts/studio_api.py:1795` | DISCOVERED |
| API-042 | `POST` | `/api/calc` | `scripts/studio_api.py:1814` | DISCOVERED |
| API-043 | `POST` | `/api/jobs` | `scripts/studio_api.py:1831` | DISCOVERED |
| API-044 | `POST` | `/api/training` | `scripts/studio_api.py:1833` | DISCOVERED |
| API-045 | `POST` | `/api/artifacts/*` | `scripts/studio_api.py:1836` | DISCOVERED |
| API-046 | `POST` | `/api/jobs/*` | `scripts/studio_api.py:1854` | DISCOVERED |
| API-047 | `POST` | `/api/models/*` | `scripts/studio_api.py:1874` | DISCOVERED |
| API-048 | `POST` | `/api/approvals/*` | `scripts/studio_api.py:1878` | DISCOVERED |
| API-049 | `POST` | `/api/mode` | `scripts/studio_api.py:1890` | DISCOVERED |
| API-050 | `POST` | `/api/usage/summary` | `scripts/studio_api.py:1922` | DISCOVERED |
| API-051 | `POST` | `/api/usage/series` | `scripts/studio_api.py:1965` | DISCOVERED |
| API-052 | `POST` | `/api/usage/models` | `scripts/studio_api.py:1985` | DISCOVERED |
| API-053 | `POST` | `/api/usage/capabilities` | `scripts/studio_api.py:2007` | DISCOVERED |
| API-054 | `POST` | `/api/usage/events` | `scripts/studio_api.py:2022` | DISCOVERED |
| API-055 | `POST` | `/api/usage/coverage` | `scripts/studio_api.py:2033` | DISCOVERED |

## 4. Managed Gateway Routes (`GW-001` .. `GW-005`)

| ID | Method | Path | Source | Status |
|---|---|---|---|---|
| GW-001 | `GET` | `/healthz` | `scripts/gateway.py:1338` | VERIFIED |
| GW-002 | `GET` | `/v1/models` | `scripts/gateway.py:1356` | VERIFIED |
| GW-003 | `POST` | `/v1/embeddings` | `scripts/gateway.py:1564` | VERIFIED |
| GW-004 | `POST` | `/v1/messages/count_tokens` | `scripts/gateway.py:1566` | VERIFIED |
| GW-005 | `POST` | `/v1/messages` | `scripts/gateway.py:1568` | VERIFIED |

## 5. Compute Fabric Routes (`CF-001` .. `CF-021`)

| ID | Method | Path | Source | Status |
|---|---|---|---|---|
| CF-001 | `GET` | `resource_discovery` | `scripts/compute_fabric.py:82` | DISCOVERED |
| CF-002 | `GET` | `dataset` | `scripts/compute_fabric.py:84` | DISCOVERED |
| CF-003 | `GET` | `upper` | `scripts/compute_fabric.py:86` | DISCOVERED |
| CF-004 | `GET` | `reverse` | `scripts/compute_fabric.py:87` | DISCOVERED |
| CF-005 | `GET` | `evaluation` | `scripts/compute_fabric.py:90` | DISCOVERED |
| CF-006 | `GET` | `/api/compute/providers` | `scripts/compute_fabric.py:122` | DISCOVERED |
| CF-007 | `GET` | `/api/compute/nodes` | `scripts/compute_fabric.py:123` | DISCOVERED |
| CF-008 | `GET` | `/api/compute/models` | `scripts/compute_fabric.py:124` | DISCOVERED |
| CF-009 | `GET` | `/api/compute/jobs` | `scripts/compute_fabric.py:129` | DISCOVERED |
| CF-010 | `GET` | `/api/compute/quota` | `scripts/compute_fabric.py:131` | DISCOVERED |
| CF-011 | `GET` | `/api/compute/usage` | `scripts/compute_fabric.py:133` | DISCOVERED |
| CF-012 | `GET` | `/api/compute/jobs/*` | `scripts/compute_fabric.py:135` | DISCOVERED |
| CF-013 | `GET` | `/api/compute/jobs/*` | `scripts/compute_fabric.py:140` | DISCOVERED |
| CF-014 | `POST` | `/api/compute/providers/test` | `scripts/compute_fabric.py:151` | DISCOVERED |
| CF-015 | `POST` | `/api/compute/jobs` | `scripts/compute_fabric.py:152` | DISCOVERED |
| CF-016 | `POST` | `/api/compute/dry-run` | `scripts/compute_fabric.py:153` | DISCOVERED |
| CF-017 | `POST` | `/api/compute/nodes/register` | `scripts/compute_fabric.py:154` | DISCOVERED |
| CF-018 | `POST` | `/api/compute/providers` | `scripts/compute_fabric.py:155` | DISCOVERED |
| CF-019 | `POST` | `/api/compute/jobs/*` | `scripts/compute_fabric.py:156` | DISCOVERED |
| CF-020 | `POST` | `/api/compute/jobs/*` | `scripts/compute_fabric.py:157` | DISCOVERED |
| CF-021 | `POST` | `/api/compute/quota` | `scripts/compute_fabric.py:158` | DISCOVERED |

## 6. MCP Servers & Database Tables

### MCP Servers
- `MCP-001`: `local-ai-studio` — DISCOVERED
- `MCP-002`: `shuttrr` — DISCOVERED
- `MCP-003`: `colab-mcp` — DISCOVERED
- `MCP-004`: `duckduckgo-mcp` — DISCOVERED

### SQLite Tables (`studio.db` + `compute.db`)
- `DB-001`: `studio.db.agent_tool_executions` — DISCOVERED
- `DB-002`: `studio.db.api_clients` — DISCOVERED
- `DB-003`: `studio.db.approvals` — DISCOVERED
- `DB-004`: `studio.db.chunks` — DISCOVERED
- `DB-005`: `studio.db.chunks_fts` — DISCOVERED
- `DB-006`: `studio.db.chunks_fts_config` — DISCOVERED
- `DB-007`: `studio.db.chunks_fts_content` — DISCOVERED
- `DB-008`: `studio.db.chunks_fts_data` — DISCOVERED
- `DB-009`: `studio.db.chunks_fts_docsize` — DISCOVERED
- `DB-010`: `studio.db.chunks_fts_idx` — DISCOVERED
- `DB-011`: `studio.db.client_devices` — DISCOVERED
- `DB-012`: `studio.db.comfy_engines` — DISCOVERED
- `DB-013`: `studio.db.comfy_jobs` — DISCOVERED
- `DB-014`: `studio.db.comfy_templates` — DISCOVERED
- `DB-015`: `studio.db.dataset_splits` — DISCOVERED
- `DB-016`: `studio.db.datasets` — DISCOVERED
- `DB-017`: `studio.db.device_pairings` — DISCOVERED
- `DB-018`: `studio.db.documents` — DISCOVERED
- `DB-019`: `studio.db.eval_results` — DISCOVERED
- `DB-020`: `studio.db.eval_runs` — DISCOVERED
- `DB-021`: `studio.db.events` — DISCOVERED
- `DB-022`: `studio.db.experiments` — DISCOVERED
- `DB-023`: `studio.db.gw_lock` — DISCOVERED
- `DB-024`: `studio.db.gw_output` — DISCOVERED
- `DB-025`: `studio.db.jobs` — DISCOVERED
- `DB-026`: `studio.db.mcp_audit_log` — DISCOVERED
- `DB-027`: `studio.db.mcp_capabilities` — DISCOVERED
- `DB-028`: `studio.db.mcp_policies` — DISCOVERED
- `DB-029`: `studio.db.mcp_servers` — DISCOVERED
- `DB-030`: `studio.db.media_assets` — DISCOVERED
- `DB-031`: `studio.db.model_leases` — DISCOVERED
- `DB-032`: `studio.db.model_usage` — DISCOVERED
- `DB-033`: `studio.db.models` — DISCOVERED
- `DB-034`: `studio.db.otel_export_queue` — DISCOVERED
- `DB-035`: `studio.db.otel_spans` — DISCOVERED
- `DB-036`: `studio.db.otel_traces` — DISCOVERED
- `DB-037`: `studio.db.request_logs` — DISCOVERED
- `DB-038`: `studio.db.sqlite_sequence` — DISCOVERED
- `DB-039`: `studio.db.sqlite_stat1` — DISCOVERED
- `DB-040`: `studio.db.studio_plugin_credentials` — DISCOVERED
- `DB-041`: `studio.db.studio_plugin_install_history` — DISCOVERED
- `DB-042`: `studio.db.studio_plugin_permissions` — DISCOVERED
- `DB-043`: `studio.db.studio_plugins` — DISCOVERED
- `DB-044`: `studio.db.training_artifacts` — DISCOVERED
- `DB-045`: `studio.db.training_metrics` — DISCOVERED
- `DB-046`: `studio.db.training_runs` — DISCOVERED
- `DB-047`: `studio.db.usage_events` — DISCOVERED
- `DB-048`: `compute.db.compute_jobs` — DISCOVERED
- `DB-049`: `compute.db.compute_nodes_custom` — DISCOVERED
- `DB-050`: `compute.db.compute_nodes_registered` — DISCOVERED
- `DB-051`: `compute.db.compute_providers_custom` — DISCOVERED
- `DB-052`: `compute.db.compute_quota` — DISCOVERED
- `DB-053`: `compute.db.compute_reservations` — DISCOVERED
- `DB-054`: `compute.db.compute_usage` — DISCOVERED

**Total Canonical Discovered Items:** `548`

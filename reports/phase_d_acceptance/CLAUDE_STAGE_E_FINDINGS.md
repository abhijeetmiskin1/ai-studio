# Phase D — Stage E GUI Findings (Claude Code Desktop, independent, read-only navigation)

Candidate: `AI Studio 1.7.0-agent-ecosystem.app` PID 83867 (frontmost-verified;
window 86,30 1180×763). Genuine screenshots in `screenshots/` (E0–E5).
**No in-app mutations performed** — no Connect/Disconnect/Restart/Revoke/
Remove/Add, no secret entry, no permission toggles, no installs.
Navigation clicks only.

**⚠️ QA incident (disclosed honestly, 2026-12-10 ~18:37):** At Stage E close,
QA attempted to quit the *candidate* (83867) via PID-targeted frontmost +
`Cmd+Q`. Both apps share process name “AIStudio” and the keystroke instead
terminated the **owner's app** (`/Applications/AI Studio.app` PID 68198).
Consequences verified by `ps`: owner app gone (unsaved session state may be
lost); its 16 hung `nextgen_cli` children and PMCP servers (68201/68208)
terminated with it (0 leaked processes remain); `:17802` studio_api (1166)
and LM Studio (4131) unaffected. Candidate 83867 + its MCP children
(83870/83871/83872) survived untouched and were left running (no second
blind quit attempted). Lesson recorded: never quit by shared process name;
use bundle-path-targeted termination only with owner present.

## What renders correctly (VERIFIED visually)

- **MCP Servers tab** (`E3_mcp_servers.png`): 3 servers with truthful state —
  `local-ai-studio` CONNECTED+APPROVED "17 tools • 4 res • 3 prompts",
  `shuttrr` CONNECTED+APPROVED "20 tools", `colab-mcp` honest
  "PROTOCOL ONLY (UNPAIRED)… browser pairing & notebook session require
  pairing in Google Colab" with approve date + path + per-row
  Disconnect/Restart/Revoke/Remove. Skills section honest ("No local skills
  installed…"). MCP connection section with copy commands present.
- **Connected Accounts tab** (`E4_connected_accounts.png`): honest
  NOT CONFIGURED for Brave Search API and GitHub PAT, matching
  `studio_plugin_credentials` = 0 rows. Keychain-only copy accurate.
  Save form (plugin dropdown, env-key field, secure placeholder,
  "Save to Keychain") present. **No secret typed by QA** (owner-gated, B3 live).

## PD-QA-009 (P1) — Plugins & Integrations catalogue deadlocks: “0 plugins” forever

**Symptom (live, both apps):** header pill persistently
`0 plugins • 3 MCP`; Discover shows “No matching plugins found in the local
catalogue.” (`E1_discover_empty.png`); Installed shows “No marketplace plugins
installed yet…” (`E2_installed_empty.png`) — while canonical
`registry/studio.db` holds **10 installed + 10 enabled** plugin rows and the
CLI backend returns all 10 as installed.

**Root cause (code + process evidence, no guessing):**
`PluginEcosystemClient.runCLI` (`PluginModels.swift:162-190`) runs:

```swift
try proc.run()
proc.waitUntilExit()                                   // ← blocks first
let out = outPipe.fileHandleForReading.readDataToEndOfFile()
```

The `plugins-summary` JSON is **69,774 bytes**, larger than the 64 KB POSIX
pipe buffer. Python blocks writing at ~64 KB; Swift blocks in
`waitUntilExit()` waiting for exit that needs the write to finish →
**permanent deadlock**; `cataloguePlugins`/`agentActivity` are never assigned
(`ManagementViews.swift:311-318` only assigns on non-nil decode), so the UI
sits at its empty initial state with no error shown.

**Proof:**
- 18 hung `nextgen_cli.py plugins-summary` children observed (CPU time
  0.07–0.09 s frozen, elapsed 1h50m), all parented to the owner app
  PID 68198 (`/Applications/AI Studio.app`); each Integrations visit spawns
  `.task` + `.onAppear` refreshes (`ManagementViews.swift:307-308`) with no
  coalescing — 2 leaked processes per visit.
- Identical CLI invocation from a shell (reader drains concurrently):
  exit 0, 38–70 KB JSON, **10 plugins / 10 installed / 10 enabled**,
  `permissions_state` complete, strict-type-checked against
  `PluginCatalogueItem`/`PluginsSummaryPayload`: **zero violations**.
- The same pattern done correctly exists in `NextGenClient.runRaw`
  (`NextGenClient.swift:34-36`): reads stdout+stderr to EOF *before*
  `waitUntilExit()`. The plugin bridge simply never got that sequencing.

**Impact:** Discover/Installed/Permissions/Activity tabs are permanently
empty in the shipped UI (except via the separate Keychain/MCP code paths,
which is why MCP Servers and Connected Accounts render truthfully);
install/uninstall/permission-set from the GUI can never observe success
(their responses are small, but the refresh after them deadlocks);
every visit leaks 2 zombie Python processes on the owner's machine.

**Fix direction (authorized cycle only):** read pipes before
`waitUntilExit()` (or use `readabilityHandler`), coalesce concurrent
refreshes, surface load failure in UI instead of silent empty state.
Regression test: summary load completes and badge shows `10 plugins`
with no lingering `nextgen_cli` children.

**QA conduct:** did NOT kill the hung processes (they belong to the owner's
running app; killing is an owner-impacting action). Cleanup recommendation
below.

## Minor GUI observations

- **Duplicate Brave row** in Connected Accounts (`E4`): two identical
  “Brave Search API · Plugin: studio-web-search · BRAVE_API_KEY” rows.
  Likely catalogue has both `studio-web-search` and
  `brave-search-official` declaring `BRAVE_API_KEY` while the accounts
  section renders from a fixed list keyed by label. Cosmetic; P3.
  (Catalogue verified: both entries declare `env_keys: ["BRAVE_API_KEY"]`.)
- **Permissions / Activity / Developer tabs uncaptured** (`E5` still shows
  Connected Accounts): segmented-control clicks landed (coordinates
  verified) but post-click captures repeatedly failed the height/size guard
  and the visible tab did not change in the Developer attempt. Honest
  status: NOT VERIFIED visually this session — do not claim them seen.
  Note both tabs render from the same deadlocked `cataloguePlugins`/
  `agentActivity` state, so their content would be empty-state regardless.
- colab-mcp status pill text truncates (“PROTOCOL ONLY (UNP…”) — display
  width only, full note visible below. Cosmetic.

## Classification

| Item | Status |
|---|---|
| E launch / version identity (v1.7.0) | VERIFIED (`E0`) |
| E Discover catalogue | FAILED (PD-QA-009 deadlock → false empty) |
| E Installed list | FAILED (PD-QA-009) |
| E MCP Servers list + states | VERIFIED (`E3`) |
| E Connected Accounts / Keychain UI | VERIFIED structure; honest NOT CONFIGURED; live save BLOCKED (owner secret) |
| E Permissions UI | NOT VERIFIED visually (capture failed ×2; data path deadlocked anyway) |
| E Activity UI | NOT VERIFIED visually (capture failed ×2; data path deadlocked anyway) |
| E Developer tab | NOT VERIFIED (click did not switch) |
| E process cleanup | FAILED — 18 leaked `nextgen_cli` children (owner app); candidate children 83870/83871/83872 are its live MCP servers, not orphans |

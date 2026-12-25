# Phase D — Stage B Findings (Claude Code Desktop, independent)

All lifecycle/gateway tests ran against an isolated temp DB
(`/tmp/pdqa/stageB_lifecycle.py`); canonical DB untouched.

## B1/B4 Plugin lifecycle + permission enforcement — VERIFIED (isolated, live gateway)

- Install `studio-web-fetch`: ok; all 19 categories present, default
  `denied` (`registry.py:517-525`, INSERT OR IGNORE 'denied').
- Gateway deny: `PERMISSION_DENIED` when denied; `APPROVAL_REQUIRED` for
  `allow_once` without `approved_once`; approved_once executes a **live**
  fetch with provenance record (`gateway.py:598-633,655`).
- Model self-grant: `set_permission(..., updated_by="model")` →
  `PRIVILEGE_ESCALATION_BLOCKED` (`registry.py:715-720`).
- Upgrade adding `external_network`: `needs_permission_reapproval=True`,
  plugin disabled; `set_enabled(True)` →
  `PERMISSION_REAPPROVAL_REQUIRED`; rollback restores v1.6.0 manifest.
- Uninstall (`remove_permissions=False`): rows preserved, `installed=0`
  (soft delete; user data untouched).
- Canonical state at baseline: 10 installed plugin rows, **0 credential
  rows** (no Brave/GitHub keys configured — feeds A1 BLOCKED).

## B2 Manifest security — mostly VERIFIED, one hole

Attack battery (10 cases): shell runner, `$(...)` metachar, PYTHONPATH,
DYLD_*, plaintext `token` field, unknown permission, non-native
auto_approve, bad id, non-loopback http — **all rejected with explicit
reasons** (`registry.py:227-301`).

- **PD-QA-004 (P2)**: **path confinement absent.** `validate_manifest`
  accepts `python3 ../../etc/passwd`, absolute paths outside the studio
  root, and arbitrary absolute executables (`/usr/bin/false` validates ok).
  `_resolve_manifest_command` passes non-rooted args through verbatim
  (`registry.py:395-407`). Mitigant: non-native installs land in MCPHub as
  `community` (approval-gated, `registry.py:557-560`), so exploitation
  still needs owner approval — but the manifest layer fails B2's
  traversal/executable expectations. Fix: confine script args to studio
  root (or declared approved roots) and allowlist executables by trust tier.

## B3 Keychain — code-verified; live GUI persistence in Stage E

- SQLite stores only opaque refs (`keychain_service/account`, status) —
  canonical table has **no secret column** (verified schema).
  `keychain.py:79-97`.
- Cross-plugin retrieval denied by identity check
  (`CROSS_PLUGIN_CREDENTIAL_DENIED`, `keychain.py:110-117`).
- Errors never echo secret values.
- **PD-QA-005 (P3)**: secrets passed as CLI argv to
  `security add-generic-password -w <secret>` (`keychain.py:63-68`) —
  visible in same-user `ps` during the call. Swift Security.framework path
  avoids this; the Python bridge should use stdin/API or document the risk.
- `delete_credential` ignores `security` CLI failure (`keychain.py:152-157`).
- Env fallback in `retrieve_for_plugin` (line 135-137): any plugin asking
  for its own env_key gets the process env value — intended, noted.

## Gateway discovery honesty

- **PD-QA-003 (P3)**: `discover_tools` advertises hub-synced MCP tools as
  `permission_level="allow_once"`, `enabled=True`, `available=True`
  regardless of server approval/enabled state (`gateway.py:451-465`).
  Execution still passes hub policy, but advertised availability misleads
  routing/UI. Fix: reflect hub approval + plugin permission state.

## Classification

| Item | Status |
|---|---|
| B1 lifecycle (isolated) | VERIFIED |
| B2 manifest attacks | PARTIAL (PD-QA-004) |
| B3 keychain model | VERIFIED by code; live save/retrieve = Stage E |
| B4 permission enforcement (gateway) | VERIFIED (live allow/deny paths) |

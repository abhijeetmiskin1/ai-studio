# Phase B — macOS Keychain Credential Management & 19-Category Permission Engine

## 1. macOS Keychain Integration
- **Native Swift (`KeychainStore.swift`)**: Uses macOS `Security.framework` (`SecItemAdd`, `SecItemUpdate`, `SecItemCopyMatching`, `SecItemDelete`) with `kSecClassGenericPassword`, service `com.aistudio.plugins.credentials`, account `<plugin_id>:<env_key>`, and `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- **Python Bridge (`integrations/plugins/keychain.py`)**: SQLite (`studio_plugin_credentials`) stores ONLY opaque Keychain reference metadata (`keychain_service`, `keychain_account`, `display_label`, `status`). Plaintext secrets are NEVER persisted to SQLite, manifests, or logs.
- **Cross-Plugin Isolation**: `retrieve_for_plugin(requesting_plugin_id, target_plugin_id, env_key)` and Swift `PluginKeychainStore.retrieve(...)` reject any cross-plugin secret access (`CROSS_PLUGIN_CREDENTIAL_DENIED`).
- **Redaction**: `redact_secrets()` (Python) and `PluginKeychainStore.redactSecrets()` (Swift) scrub `Bearer`, `sk-`, `ghp_`, `github_pat_`, `BSA`, `AIza`, and sensitive dictionary keys before logging or UI rendering.

## 2. 19-Category / 5-Level Permission Engine
- **Categories (19)**: `network_search`, `web_fetch`, `browser_navigation`, `browser_reading`, `browser_interaction`, `browser_downloads`, `browser_uploads`, `browser_authenticated_session`, `local_file_read`, `local_file_write`, `terminal_read_only`, `terminal_write_or_exec`, `github_read`, `github_write`, `database_read`, `database_write`, `external_network`, `account_access`, `credentials_access`.
- **Approval Levels (5)**: `denied` (default), `allow_once`, `allow_conversation`, `allow_plugin`, `allow_persistent`.
- **Enforcement**: Checked independently inside `ToolGateway.execute_tool()`. `PluginRegistry.set_permission()` explicitly blocks `updated_by` in `("model", "agent", "plugin", "web_content")` (`PRIVILEGE_ESCALATION_BLOCKED`).

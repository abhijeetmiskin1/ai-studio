# Security Policy

## Architectural Security Guarantees

- **Loopback-Only Binding**: The Studio API (`127.0.0.1:17802`) and Managed Gateway (`127.0.0.1:17817`) bind exclusively to loopback by default.
- **No Cloud Telemetry**: AI Studio does not phone home or transmit prompts, outputs, or local model inventories to external servers.
- **Secret Isolation**: API tokens and optional Hugging Face tokens are stored outside the repository (macOS Keychain or local `.env` ignored by `.gitignore`). Diagnostic exports (`Self-Diagnostics -> Export JSON`) redact secrets and write with `0600` file permissions.
- **Model Provenance**: Downloads pull directly from official Hugging Face Hub repositories (`huggingface.co`) and verify non-empty downloaded files before marking models installed.

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities. Instead, report them privately via GitHub Security Advisories or direct maintainer contact with:
1. A clear description of the vulnerability and affected files/endpoints.
2. Minimal reproduction steps.
3. Suggested mitigation, if known.

We aim to acknowledge reports within 72 hours and coordinate a fix before public disclosure.

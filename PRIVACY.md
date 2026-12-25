# Privacy Policy

AI Studio is designed to be **local-first and private by default**.

- **Prompts & Conversations**: Stored locally on your Mac (`~/Library/Application Support/AIStudio/conversations.json`). Never uploaded to third-party servers by AI Studio.
- **Generated Media**: Saved locally in your configured Studio outputs directory with user-only permissions (`0600` where applicable).
- **Network Requests**: Outbound network requests occur **only** when you explicitly trigger them:
  - Searching Hugging Face Hub or downloading models (`huggingface.co`).
  - Enabling optional live Web Search or URL/PDF reader tools in Chat.
  - Explicitly connecting an optional third-party observability or hosted chat provider.
- **Diagnostics**: Self-diagnostic bundles are generated locally on demand and redact tokens and personal identifiers before export.

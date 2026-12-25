#!/bin/bash
# Run a PrismML PTQ1_0 GGUF on macOS Metal.
# Usage: prism-run.sh <model.gguf> [prompt] [max_tokens]
set -euo pipefail
ROOT="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BIN="$ROOT/candidate/environments/prism/llama-prism-b12303-ba8becb/llama-cli"
MODEL="${1:?model path required}"
PROMPT="${2:-Reply with exactly: OK}"
TOKENS="${3:-32}"
exec "$BIN" -m "$MODEL" -c 4096 -n "$TOKENS" -p "$PROMPT" --temp 0
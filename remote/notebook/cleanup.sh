#!/bin/bash
# AI Studio remote cleanup guidance (Directive 02 / Worker B).
# Prints instructions only. Does NOT delete user data or stop the runtime.
set -euo pipefail

echo "AI Studio remote cleanup:"
echo "  1. Stop the notebook / runtime in the provider dashboard to end provider billing."
echo "  2. Remote artifacts on the Mac remain under outputs/compute/artifacts (managed by AI Studio)."
echo "  3. The remote manifest (ai_studio_remote_manifest.json) contains no secrets; keep or delete freely."
echo "  4. No inbound port or public tunnel was opened by this package."
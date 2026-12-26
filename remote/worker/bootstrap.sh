#!/bin/bash
# AI Studio remote bootstrap. Read-only; no package installs or model downloads.
set -euo pipefail
cd "$(dirname "$0")"
python3 doctor.py
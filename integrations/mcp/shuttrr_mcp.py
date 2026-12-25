#!/usr/bin/env python3
"""Stdio MCP launcher for the local Shuttrr diffusion engine.

Uses Python standard library only (shutter.mcp_server has zero third-party deps)
so it runs cleanly under /usr/bin/python3 from AI Studio's MCPRegistry, MCPHub,
Claude Desktop, or Cursor without requiring a virtualenv activation.
"""
import os
import sys
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parents[2]
SHUTTRR_DIR = STUDIO_ROOT / "candidate" / "environments" / "shuttrr"

if str(SHUTTRR_DIR) not in sys.path:
    sys.path.insert(0, str(SHUTTRR_DIR))

from shutter.mcp_server import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main(url=os.environ.get("SHUTTER_URL"), api_key=os.environ.get("SHUTTER_API_KEY")))

#!/usr/bin/env bash
# Keep the existing shell entry point for Linux and macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 tools/package.py "$@"

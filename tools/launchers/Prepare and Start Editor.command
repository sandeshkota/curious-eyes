#!/bin/bash
# Double-click in Finder, or run from Terminal.
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
exec "${PYTHON_BIN:-python3}" "$DIR/../project_tasks.py" prepare-and-start "$@"

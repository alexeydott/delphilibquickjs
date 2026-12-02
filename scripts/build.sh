#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# build.sh - convenience wrapper for scripts/build.py.
#
# The build itself lives in build.py (standard library only) so that there
# is exactly one implementation to test; this wrapper just finds a Python
# interpreter and forwards every argument.  All options of build.py work:
#
#   scripts/build.sh                     # Linux64 on Linux, Win32 + Win64 on Windows
#   scripts/build.sh -a win64 -v         # one target, verbose
#   scripts/build.sh --clean --repro     # from scratch, reproducible
#   scripts/build.sh --help              # full option list
#
# Environment: QJS_PYTHON overrides the interpreter search.
# ---------------------------------------------------------------------------
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")

host=$(uname -s)
if [ -n "${QJS_PYTHON:-}" ]; then
  py=$QJS_PYTHON
elif [ "$host" != Linux ] && [ -x "$root/.venv/Scripts/python.exe" ]; then
  py=$root/.venv/Scripts/python.exe
elif [ -x "$root/.venv/bin/python" ]; then
  py=$root/.venv/bin/python
elif command -v python3 >/dev/null 2>&1; then
  py=python3
elif command -v python >/dev/null 2>&1; then
  py=python
else
  printf 'error: no Python found; set QJS_PYTHON or run scripts/build.py directly\n' >&2
  exit 1
fi

exec "$py" "$here/build.py" "$@"

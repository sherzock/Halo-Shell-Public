#!/usr/bin/env bash
# Compatibility: the setups engine is now setup.py (several workspaces, scratchpad and window reuse)
exec python3 "$(dirname "$(readlink -f "$0")")/setup.py" "$@"

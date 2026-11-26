#!/usr/bin/env bash
# Compatibilidad: el motor de los setups ahora es setup.py (varios workspaces, scratchpad y reutilizar ventanas)
exec python3 "$(dirname "$(readlink -f "$0")")/setup.py" "$@"

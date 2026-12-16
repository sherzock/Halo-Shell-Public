"""halotest.py (2026-12-16): what the Python tests share — load a HALO script by path (their names have dashes and
they live in three folders) inside a throwaway HOME, so nothing a test does can touch the real one."""
import importlib.util
import os
import tempfile

HALO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))          # .config/quickshell/halo
HYPR_SCRIPTS = os.path.normpath(os.path.join(HALO, "..", "..", "hypr", "scripts"))

# one fake home for the whole run, set before any script reads ~ at import time
_home = tempfile.mkdtemp(prefix="halo-test-home.")
os.environ["HOME"] = _home
os.environ["XDG_STATE_HOME"] = os.path.join(_home, ".local", "state")
os.environ["XDG_RUNTIME_DIR"] = os.path.join(_home, "run")
os.makedirs(os.environ["XDG_RUNTIME_DIR"], exist_ok=True)


def load(path, name=None):
    """import the script at PATH (relative to HALO, or 'hypr:NAME' for ~/.config/hypr/scripts/NAME)"""
    full = os.path.join(HYPR_SCRIPTS, path[5:]) if path.startswith("hypr:") else os.path.join(HALO, path)
    name = name or os.path.basename(full).replace("-", "_").removesuffix(".py")
    spec = importlib.util.spec_from_file_location(name, full)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

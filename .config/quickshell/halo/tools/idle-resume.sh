#!/bin/sh
# idle-resume.sh (2026-11-26): hypridle's on-resume after ≥ 15 s idle (settings-backend.sh writes the listener).
# The lock (lock/Lock.qml) watches this file: the keys that woke the screen are cleared from the password.
date +%s%N > "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/halo-idle-resume"

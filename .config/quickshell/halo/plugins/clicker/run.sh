#!/usr/bin/env bash
# run.sh [toggle] — the clicker plugin's launcher (2026-12-03). No argument: start the app, or show / hide its
# panel if it runs. toggle ($MOD + F9): start / stop the clicking if it runs, else start the app (it never starts
# clicking on its own).
QML="$(dirname "$(readlink -f "$0")")/shell.qml"
if quickshell ipc -p "$QML" show >/dev/null 2>&1; then
    quickshell ipc -p "$QML" call clicker "$([[ ${1:-} == toggle ]] && echo toggle || echo panel)" >/dev/null 2>&1
else
    setsid -f quickshell -n -p "$QML" >/dev/null 2>&1
fi

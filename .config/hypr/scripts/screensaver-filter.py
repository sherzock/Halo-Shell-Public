#!/usr/bin/env python3
# org.freedesktop.ScreenSaver en lugar de hypridle (ignore_dbus_inhibit = true), para filtrar apps.
# Claude Desktop pide y suelta la inhibición "Capturing" cada 5 s. Cada vez que la cuenta vuelve a 0
# estando inactivo, hypridle recrea sus temporizadores: se pierde el on-resume (la pantalla se queda
# atenuada) y los temporizadores nunca llegan a bloquear, apagar ni suspender.
# El resto de inhibiciones (vídeo y audio de Zen...) pasan a hypridle como inhibidor "idle" de logind.
# Music (2026-11-26, as caelestia): while any MPRIS player is Playing (Spotify, mpv, the lofi radio…) and the
# session is not locked, that counts as one more inhibition: no dim, lock, screen off or suspend. Checked
# every 10 s over D-Bus (no processes); settings.json → idle.music = false turns it off.
import json
import os

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

NAME = "org.freedesktop.ScreenSaver"
PATHS = ("/org/freedesktop/ScreenSaver", "/ScreenSaver")
IGNORED = (("claude-desktop", "Capturing"),)  # (parte del nombre de la app, motivo exacto)
XML = """<node><interface name="org.freedesktop.ScreenSaver">
  <method name="Inhibit"><arg direction="in" type="s"/><arg direction="in" type="s"/><arg direction="out" type="u"/></method>
  <method name="UnInhibit"><arg direction="in" type="u"/></method>
  <method name="GetActive"><arg direction="out" type="b"/></method>
</interface></node>"""

session = Gio.bus_get_sync(Gio.BusType.SESSION)
system = Gio.bus_get_sync(Gio.BusType.SYSTEM)
cookies = {}  # cookie → (dueño, app, motivo, cuenta como inhibición)
watches = {}  # dueño → id de la vigilancia de su nombre en el bus
next_cookie = 1337
logind_fd = None


music = False
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")
LOCKED = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-lock.locked")


def music_playing():
    try:
        with open(SETTINGS) as f:
            if (json.load(f).get("idle") or {}).get("music") is False:
                return False
    except (OSError, ValueError):
        pass
    if os.path.exists(LOCKED):
        return False
    try:
        names = session.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                  "ListNames", None, GLib.VariantType("(as)"), Gio.DBusCallFlags.NONE, 1000, None).unpack()[0]
    except GLib.Error:
        return False
    for n in names:
        if not n.startswith("org.mpris.MediaPlayer2."):
            continue
        try:
            st = session.call_sync(n, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "Get",
                                   GLib.Variant("(ss)", ("org.mpris.MediaPlayer2.Player", "PlaybackStatus")),
                                   GLib.VariantType("(v)"), Gio.DBusCallFlags.NONE, 1000, None).unpack()[0]
        except GLib.Error:
            continue
        if st == "Playing":
            return True
    return False


def check_music():
    global music
    now = music_playing()
    if now != music:
        music = now
        sync_logind()
    return True


def sync_logind():
    global logind_fd
    held = music or any(c[3] for c in cookies.values())
    if held and logind_fd is None:
        reply, fds = system.call_with_unix_fd_list_sync(
            "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "Inhibit",
            GLib.Variant("(ssss)", ("idle", "screensaver-filter", "Application inhibit", "block")),
            GLib.VariantType("(h)"), Gio.DBusCallFlags.NONE, -1, None, None,
        )
        logind_fd = fds.get(reply.unpack()[0])
    elif not held and logind_fd is not None:
        os.close(logind_fd)
        logind_fd = None


def drop_owner(_conn, owner):
    for cookie in [k for k, c in cookies.items() if c[0] == owner]:
        del cookies[cookie]
    Gio.bus_unwatch_name(watches.pop(owner))
    sync_logind()


def on_call(_conn, sender, _path, _iface, method, params, invocation):
    global next_cookie
    if method == "Inhibit":
        app, reason = params.unpack()
        counts = not any(a in app and r == reason for a, r in IGNORED)
        cookie = next_cookie
        next_cookie += 1
        cookies[cookie] = (sender, app, reason, counts)
        if sender not in watches:
            watches[sender] = Gio.bus_watch_name_on_connection(
                session, sender, Gio.BusNameWatcherFlags.NONE, None, drop_owner
            )
        sync_logind()
        invocation.return_value(GLib.Variant("(u)", (cookie,)))
    elif method == "UnInhibit":
        cookies.pop(params.unpack()[0], None)
        sync_logind()
        invocation.return_value(None)
    else:
        invocation.return_value(GLib.Variant("(b)", (False,)))


iface = Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0]
for path in PATHS:
    session.register_object(path, iface, on_call, None, None)
GLib.timeout_add_seconds(10, check_music)
loop = GLib.MainLoop()
Gio.bus_own_name_on_connection(session, NAME, Gio.BusNameOwnerFlags.NONE, None, lambda *_: loop.quit())
loop.run()

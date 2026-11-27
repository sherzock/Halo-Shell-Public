#!/usr/bin/env python3
"""bt-agent.py (2026-11-27): a Bluetooth pairing agent that lives only while you pair (bt-backend.sh pair).

Replaces blueman-applet, which bt-backend.sh used to start on every call and then stayed up for good
(~130 MB with its tray) only to answer pairing questions. This registers a BlueZ Agent1 ("DisplayYesNo")
as the default agent and answers them with notifications:
  - "does the device show 123456?" (numeric comparison): a notice with Pair / Cancel
  - a PIN or passkey to type on the device: shown in a notice
  - a PIN asked from you (old devices): zenity's entry if installed, else "0000" (what most of them use)
  - services of an already paired device: allowed
It quits after 2 minutes, or when BlueZ releases it. No root, no tray.
"""
import shutil
import subprocess
import threading

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

PATH = "/org/halo/btagent"
XML = """<node><interface name="org.bluez.Agent1">
  <method name="Release"/>
  <method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
  <method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
  <method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
  <method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
  <method name="RequestAuthorization"><arg type="o" direction="in"/></method>
  <method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Cancel"/>
</interface></node>"""

bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
loop = GLib.MainLoop()


def name(dev):
    try:
        return bus.call_sync("org.bluez", dev, "org.freedesktop.DBus.Properties", "Get",
                             GLib.Variant("(ss)", ("org.bluez.Device1", "Alias")), GLib.VariantType("(v)"),
                             Gio.DBusCallFlags.NONE, 2000, None).unpack()[0]
    except GLib.Error:
        return "the device"


def notify(title, body, actions=()):
    cmd = ["notify-send", "-a", "Bluetooth", "-u", "normal", "-h", "boolean:suppress-sound:true"]
    for a, label in actions:
        cmd += ["-A", f"{a}={label}"]
    cmd += [title, body]
    if not actions:
        subprocess.Popen(cmd)
        return ""
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=30).stdout.strip()
    except subprocess.TimeoutExpired:
        return ""


def ask(title, text):
    if not shutil.which("zenity"):
        return None
    r = subprocess.run(["zenity", "--entry", "--title", title, "--text", text], capture_output=True, text=True, timeout=60)
    return r.stdout.strip() if r.returncode == 0 else None


def reject(inv):
    inv.return_dbus_error("org.bluez.Error.Rejected", "Rejected")


def handle(method, params, inv):
    if method == "Release":
        inv.return_value(None)
        loop.quit()
    elif method == "RequestPinCode":
        pin = ask("Bluetooth", f"PIN for {name(params[0])} (often 0000):")
        inv.return_value(GLib.Variant("(s)", (pin if pin is not None else "0000",)))
    elif method == "RequestPasskey":
        key = ask("Bluetooth", f"Passkey shown by {name(params[0])}:")
        if key and key.isdigit():
            inv.return_value(GLib.Variant("(u)", (int(key),)))
        else:
            reject(inv)
    elif method in ("DisplayPinCode", "DisplayPasskey"):
        code = params[1] if method == "DisplayPinCode" else f"{params[1]:06d}"
        notify(f"Pairing with {name(params[0])}", f"Type {code} on the device, then Enter")
        inv.return_value(None)
    elif method == "RequestConfirmation":
        a = notify(f"Pair with {name(params[0])}?", f"Check the device shows {params[1]:06d}",
                   [("yes", "Pair"), ("no", "Cancel")])
        inv.return_value(None) if a == "yes" else reject(inv)
    elif method == "RequestAuthorization":
        a = notify(f"Pair with {name(params[0])}?", "It asks to pair with this computer", [("yes", "Pair"), ("no", "Cancel")])
        inv.return_value(None) if a == "yes" else reject(inv)
    else:   # AuthorizeService, Cancel
        inv.return_value(None)


def on_call(_conn, _sender, _path, _iface, method, params, inv):
    # answers that wait on you run in a thread, so BlueZ's other calls (Cancel…) still get through
    threading.Thread(target=handle, args=(method, params.unpack(), inv), daemon=True).start()


bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], on_call, None, None)
mgr = ("org.bluez", "/org/bluez", "org.bluez.AgentManager1")
bus.call_sync(*mgr, "RegisterAgent", GLib.Variant("(os)", (PATH, "DisplayYesNo")), None, Gio.DBusCallFlags.NONE, 3000, None)
bus.call_sync(*mgr, "RequestDefaultAgent", GLib.Variant("(o)", (PATH,)), None, Gio.DBusCallFlags.NONE, 3000, None)
GLib.timeout_add_seconds(120, loop.quit)
try:
    loop.run()
finally:
    try:
        bus.call_sync(*mgr, "UnregisterAgent", GLib.Variant("(o)", (PATH,)), None, Gio.DBusCallFlags.NONE, 2000, None)
    except GLib.Error:
        pass

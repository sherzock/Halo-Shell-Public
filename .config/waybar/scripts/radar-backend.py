#!/usr/bin/env python3
"""Desktop radar (~/.config/quickshell/desktop, RadarWidget): nearby Wi-Fi networks and Bluetooth devices.

  radar-backend.py scan        → JSON {wifi: [{id, name, signal, active}], bt: [{id, name, signal, connected}]}
                                 signal 0-100 (wifi: NetworkManager's; bt: RSSI -100..-35 dBm → 0..100)
  radar-backend.py btscan [s]  → scans for Bluetooth devices for s seconds (8) if the adapter is on,
                                 so BlueZ has recent RSSI values. The widget runs it now and then.

Wi-Fi: only the list NetworkManager already has (no --rescan): it never forces scans.
"""
import json
import re
import subprocess
import sys
import time


def wifi():
    try:
        out = subprocess.run(["nmcli", "-t", "-e", "yes", "-f", "IN-USE,BSSID,SSID,SIGNAL",
                              "dev", "wifi", "list", "--rescan", "no"],
                             capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return []
    nets = {}
    for line in out.splitlines():
        # unescaped ":" separator (the ":" in BSSID and SSID come as "\:")
        parts = [p.replace("\\:", ":").replace("\\\\", "\\") for p in re.split(r"(?<!\\):", line)]
        if len(parts) != 4:
            continue
        inuse, bssid, ssid, sig = parts
        if not ssid:
            continue
        try:
            sig = int(sig)
        except ValueError:
            continue
        # one point per network (eduroam has dozens of antennas): the one with the best signal
        cur = nets.get(ssid)
        active = inuse.strip() == "*"
        if cur is None or sig > cur["signal"] or active:
            nets[ssid] = {"id": ssid, "name": ssid, "signal": sig, "active": active or (cur or {}).get("active", False)}
    return sorted(nets.values(), key=lambda n: (-n["active"], -n["signal"]))[:16]


def bluez():
    import dbus
    bus = dbus.SystemBus()
    return bus, dbus.Interface(bus.get_object("org.bluez", "/"), "org.freedesktop.DBus.ObjectManager")


def bt():
    try:
        _, om = bluez()
        objs = om.GetManagedObjects()
    except Exception:
        return []
    powered = any(bool(i["org.bluez.Adapter1"].get("Powered")) for i in objs.values() if "org.bluez.Adapter1" in i)
    if not powered:
        return []
    devs = []
    for path, ifaces in objs.items():
        d = ifaces.get("org.bluez.Device1")
        if not d:
            continue
        connected = bool(d.get("Connected", False))
        rssi = d.get("RSSI")
        if rssi is None and not connected:
            continue
        name = str(d.get("Alias") or d.get("Name") or d.get("Address"))
        # no real name (only the MAC with dashes) adds nothing to the radar
        if re.fullmatch(r"([0-9A-F]{2}-){5}[0-9A-F]{2}", name):
            continue
        sig = 70 if rssi is None else max(0, min(100, int((int(rssi) + 100) * 100 / 65)))
        devs.append({"id": str(d.get("Address")), "name": name, "signal": sig, "connected": connected})
    return sorted(devs, key=lambda n: (-n["connected"], -n["signal"]))[:10]


def btscan(secs):
    try:
        bus, om = bluez()
        import dbus
        for path, ifaces in om.GetManagedObjects().items():
            a = ifaces.get("org.bluez.Adapter1")
            if not a or not a.get("Powered") or a.get("Discovering"):
                continue
            ad = dbus.Interface(bus.get_object("org.bluez", path), "org.bluez.Adapter1")
            ad.StartDiscovery()
            time.sleep(secs)
            try:
                ad.StopDiscovery()
            except Exception:
                pass
            return
    except Exception:
        pass


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "scan"
    if cmd == "scan":
        print(json.dumps({"wifi": wifi(), "bt": bt()}))
    elif cmd == "btscan":
        btscan(float(sys.argv[2]) if len(sys.argv) > 2 else 8)
    else:
        sys.exit("uso: radar-backend.py scan | btscan [s]")

#!/usr/bin/env python3
"""region.py detect | check | set TZ — zona horaria (Settings → Region, 2026-11-14).

detect  JSON {"current", "detected", "from"}: la zona de la ciudad del tiempo (weather.city, Open-Meteo)
        o, si no hay ciudad, la de la IP (ipinfo.io; con la VPN sale la del servidor).
check   si la detectada no es la actual, aviso con "Change" (al entrar, con region.tz_auto).
set TZ  timedatectl set-timezone TZ: pide la contraseña (agente de polkit), no se puede hacer en silencio.
"""
import json, os, subprocess, sys, urllib.parse, urllib.request

SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "hypr-settings/1.0"})
    with urllib.request.urlopen(req, timeout=8) as r:
        return json.load(r)


def current():
    return subprocess.run(["timedatectl", "show", "-p", "Timezone", "--value"], capture_output=True, text=True).stdout.strip()


def detect():
    try:
        city = ((json.load(open(SETTINGS)).get("weather") or {}).get("city") or "").strip()
    except (OSError, ValueError):
        city = ""
    try:
        if city:
            g = (get("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" + urllib.parse.quote(city)).get("results") or [{}])[0]
            return g.get("timezone", ""), city
        return get("https://ipinfo.io/json").get("timezone", ""), "IP"
    except Exception:
        return "", ""


def main():
    act = sys.argv[1] if len(sys.argv) > 1 else "detect"
    if act == "detect":
        tz, src = detect()
        print(json.dumps({"current": current(), "detected": tz, "from": src}))
    elif act == "check":
        tz, src = detect()
        cur = current()
        if tz and tz != cur:
            r = subprocess.run(["notify-send", "-a", "Settings", "-A", "change=Change", "--wait",
                                "Time zone", f"You seem to be in {tz} ({src}), the clock uses {cur}"],
                               capture_output=True, text=True).stdout.strip()
            if r == "change":
                subprocess.run(["timedatectl", "set-timezone", tz])
    elif act == "set" and len(sys.argv) > 2:
        sys.exit(subprocess.run(["timedatectl", "set-timezone", sys.argv[2]]).returncode)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# weather-backend.py [--force] — tiempo para el menú del reloj (~/.config/quickshell/calendar-menu).
# Imprime JSON: {"loc", "now": {temp, feels, icon, desc, wind, hum}, "hours": [{h, icon, temp}],
#                "days": [{d, icon, max, min, rain}], "updated"}   o {"error": "…"}.
# Datos de Open-Meteo (sin clave). Ubicación: "weather": {"city": "Lisbon"} o {"lat", "lon", "name"}
# en ~/.config/hypr/settings.json; si no hay, la de la IP (ipinfo.io; con la VPN sale la del servidor).
# Caché en ~/.cache/hypr/weather.json, 20 min (la ubicación por IP, 1 día).
# 2026-11-14: Settings → Region → Weather: weather.city ("" = por IP) y weather.units ("c" | "f"); si cambian,
# la caché no vale (campo "sig"). También da "sun": {"rise", "set"} de hoy (luz nocturna automática).
import datetime, json, os, sys, time, urllib.parse, urllib.request

CACHE = os.path.expanduser("~/.cache/hypr")
TTL = 20 * 60
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")

# Códigos WMO → (icono Nerd Font, texto)
SUN, MOON = "\U000F0599", "\U000F0594"
CODES = {
    0: (SUN, "Clear"), 1: ("\U000F0595", "Mostly clear"), 2: ("\U000F0595", "Partly cloudy"),
    3: ("\U000F0590", "Overcast"), 45: ("\U000F0591", "Fog"), 48: ("\U000F0591", "Fog"),
    51: ("\U000F0597", "Light drizzle"), 53: ("\U000F0597", "Drizzle"), 55: ("\U000F0597", "Heavy drizzle"),
    56: ("\U000F0597", "Freezing drizzle"), 57: ("\U000F0597", "Freezing drizzle"),
    61: ("\U000F0597", "Light rain"), 63: ("\U000F0596", "Rain"), 65: ("\U000F0596", "Heavy rain"),
    66: ("\U000F0596", "Freezing rain"), 67: ("\U000F0596", "Freezing rain"),
    71: ("\U000F0598", "Light snow"), 73: ("\U000F0598", "Snow"), 75: ("\U000F0598", "Heavy snow"),
    77: ("\U000F0598", "Snow grains"), 80: ("\U000F0597", "Showers"), 81: ("\U000F0596", "Showers"),
    82: ("\U000F0596", "Heavy showers"), 85: ("\U000F0598", "Snow showers"), 86: ("\U000F0598", "Snow showers"),
    95: ("\U000F0593", "Thunderstorm"), 96: ("\U000F0593", "Thunderstorm"), 99: ("\U000F0593", "Thunderstorm"),
}


def icon(code, day=True):
    i = CODES.get(code, ("\U000F0590", ""))[0]
    return MOON if i == SUN and not day else i


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "hypr-calendar-menu/1.0"})
    with urllib.request.urlopen(req, timeout=8) as r:
        return json.load(r)


def cached(name, ttl):
    p = os.path.join(CACHE, name)
    try:
        if time.time() - os.path.getmtime(p) < ttl:
            with open(p) as f:
                return json.load(f)
    except (OSError, ValueError):
        pass
    return None


def save(name, data):
    os.makedirs(CACHE, exist_ok=True)
    tmp = os.path.join(CACHE, name + ".tmp")
    with open(tmp, "w") as f:
        json.dump(data, f)
    os.replace(tmp, os.path.join(CACHE, name))


def wsettings():
    try:
        with open(SETTINGS) as f:
            return json.load(f).get("weather") or {}
    except (OSError, ValueError):
        return {}


def sig():
    w = wsettings()
    return (w.get("city") or "").strip().lower() + "|" + (w.get("units") or "c")


def location():
    w = wsettings()
    if w.get("city"):
        w["city"] = w["city"].strip()
    if "lat" in w and "lon" in w:
        return w["lat"], w["lon"], w.get("name", "")
    key = "location-" + (w.get("city") or "ip").lower().replace("/", "_") + ".json"
    loc = cached(key, 86400)
    if not loc:
        if w.get("city"):
            r = get("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" + urllib.parse.quote(w["city"]))
            g = (r.get("results") or [None])[0]
            if not g:
                raise RuntimeError("city not found: " + w["city"])
            loc = {"lat": g["latitude"], "lon": g["longitude"], "name": g["name"]}
        else:
            r = get("https://ipinfo.io/json")
            lat, lon = r["loc"].split(",")
            loc = {"lat": float(lat), "lon": float(lon), "name": r.get("city", "")}
        save(key, loc)
    return loc["lat"], loc["lon"], loc["name"]


def fetch():
    lat, lon, name = location()
    fahrenheit = wsettings().get("units") == "f"
    q = urllib.parse.urlencode({
        "latitude": lat, "longitude": lon, "timezone": "auto", "forecast_days": 5,
        "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m,is_day",
        "hourly": "temperature_2m,weather_code,is_day",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset",
        "temperature_unit": "fahrenheit" if fahrenheit else "celsius",
        "wind_speed_unit": "mph" if fahrenheit else "kmh",
    })
    r = get("https://api.open-meteo.com/v1/forecast?" + q)
    c = r["current"]
    now_h = c["time"][:13]
    hi = next((i for i, t in enumerate(r["hourly"]["time"]) if t[:13] == now_h), 0)
    hours = []
    for i in range(hi + 1, min(hi + 1 + 18, len(r["hourly"]["time"])), 3):
        hours.append({"h": r["hourly"]["time"][i][11:16],
                      "icon": icon(r["hourly"]["weather_code"][i], r["hourly"]["is_day"][i]),
                      "temp": round(r["hourly"]["temperature_2m"][i])})
    d = r["daily"]
    days = []
    for i in range(1, min(5, len(d["time"]))):
        days.append({"d": datetime.date.fromisoformat(d["time"][i]).strftime("%a"),
                     "icon": icon(d["weather_code"][i]),
                     "max": round(d["temperature_2m_max"][i]), "min": round(d["temperature_2m_min"][i]),
                     "rain": d["precipitation_probability_max"][i] or 0})
    return {
        "loc": name,
        "now": {"temp": round(c["temperature_2m"]), "feels": round(c["apparent_temperature"]),
                "icon": icon(c["weather_code"], c["is_day"]), "desc": CODES.get(c["weather_code"], ("", ""))[1],
                "wind": round(c["wind_speed_10m"]), "hum": c["relative_humidity_2m"],
                "max": round(d["temperature_2m_max"][0]), "min": round(d["temperature_2m_min"][0])},
        "hours": hours, "days": days, "updated": int(time.time()), "sig": sig(),
        "units": "f" if fahrenheit else "c",
        "sun": {"rise": d["sunrise"][0][11:16], "set": d["sunset"][0][11:16]},
    }


def main():
    data = None if "--force" in sys.argv else cached("weather.json", TTL)
    if data and data.get("sig") != sig():   # otra ciudad u otras unidades
        data = None
    if not data:
        try:
            data = fetch()
            save("weather.json", data)
        except Exception as e:  # sin red: lo último que haya, aunque sea viejo
            data = cached("weather.json", 10 ** 9) or {"error": str(e)[:120]}
    # demo (2026-11-25, HALO's README captures): $XDG_RUNTIME_DIR/halo-demo → no place name in the output
    # (the cache keeps it)
    if os.path.exists(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-demo")) and "loc" in data:
        data = dict(data, loc="")
    print(json.dumps(data, ensure_ascii=False))


main()

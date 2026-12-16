#!/usr/bin/env python3
# weather-backend.py [--force] — weather for the clock menu (~/.config/quickshell/calendar-menu).
# Prints JSON: {"loc", "now": {temp, feels, icon, desc, wind, hum}, "hours": [{h, icon, temp}],
#                "days": [{d, icon, max, min, rain}], "updated"}   or {"error": "…"}.
# Data from Open-Meteo (no key). Location: "weather": {"city": "Lisbon"} or {"lat", "lon", "name"}
# in ~/.config/hypr/settings.json; if missing, the IP's (ipinfo.io; with the VPN it's the server's).
# Cache in ~/.cache/hypr/weather.json, 20 min (the IP location, 1 day).
# 2026-11-14: Settings → Region → Weather: weather.city ("" = by IP) and weather.units ("c" | "f"); if they change,
# the cache is invalid (the "sig" field). It also gives today's "sun": {"rise", "set"} (automatic night light).
# 2026-12-14: the hub's weather detail (hub/Today.qml): "now" also has dir (compass), gust, uv, pressure, vis (km
# or mi), cloud, dew, rain (mm/in today); "hourly" = the next 24 h one by one {h, icon, temp, rain (%), wind};
# "week" = 7 days from today {d, day, icon, desc, max, min, rain (%), mm, uv, wind, rise, set}. "hours" and "days"
# stay as they were for the lock, the start page and the welcome. A cache without "week" is fetched again.
import datetime, json, os, sys, time, urllib.parse, urllib.request

CACHE = os.path.expanduser("~/.cache/hypr")
TTL = 20 * 60
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")

# WMO codes → (Nerd Font icon, text)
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


def compass(deg):
    if deg is None:
        return ""
    return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int((deg % 360) / 45 + 0.5) % 8]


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
        "latitude": lat, "longitude": lon, "timezone": "auto", "forecast_days": 7,
        "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m,is_day,"
                   "wind_direction_10m,wind_gusts_10m,pressure_msl,cloud_cover,dew_point_2m",
        "hourly": "temperature_2m,weather_code,is_day,precipitation_probability,wind_speed_10m,uv_index,visibility",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,"
                 "precipitation_sum,uv_index_max,wind_speed_10m_max",
        "precipitation_unit": "inch" if fahrenheit else "mm",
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
    h = r["hourly"]
    hourly = [{"h": h["time"][i][11:16], "icon": icon(h["weather_code"][i], h["is_day"][i]),
               "temp": round(h["temperature_2m"][i]), "rain": h["precipitation_probability"][i] or 0,
               "wind": round(h["wind_speed_10m"][i] or 0)}
              for i in range(hi, min(hi + 24, len(h["time"])))]
    week = []
    for i in range(len(d["time"])):
        day = datetime.date.fromisoformat(d["time"][i])
        week.append({"d": "Today" if i == 0 else day.strftime("%a"), "day": day.day,
                     "icon": icon(d["weather_code"][i]), "desc": CODES.get(d["weather_code"][i], ("", ""))[1],
                     "max": round(d["temperature_2m_max"][i]), "min": round(d["temperature_2m_min"][i]),
                     "rain": d["precipitation_probability_max"][i] or 0, "mm": round(d["precipitation_sum"][i] or 0, 1),
                     "uv": round(d["uv_index_max"][i] or 0), "wind": round(d["wind_speed_10m_max"][i] or 0),
                     "rise": d["sunrise"][i][11:16], "set": d["sunset"][i][11:16]})
    vis = h["visibility"][hi]
    vis = None if vis is None else round(vis / (1609.34 if fahrenheit else 1000), 1)
    return {
        "loc": name,
        "now": {"temp": round(c["temperature_2m"]), "feels": round(c["apparent_temperature"]),
                "icon": icon(c["weather_code"], c["is_day"]), "desc": CODES.get(c["weather_code"], ("", ""))[1],
                "wind": round(c["wind_speed_10m"]), "hum": c["relative_humidity_2m"],
                "max": round(d["temperature_2m_max"][0]), "min": round(d["temperature_2m_min"][0]),
                "dir": compass(c["wind_direction_10m"]), "gust": round(c["wind_gusts_10m"] or 0),
                "uv": round(h["uv_index"][hi] or 0), "pressure": round(c["pressure_msl"] or 0), "vis": vis,
                "cloud": c["cloud_cover"], "dew": round(c["dew_point_2m"]), "rain": round(d["precipitation_sum"][0] or 0, 1)},
        "hourly": hourly, "week": week,
        "hours": hours, "days": days, "updated": int(time.time()), "sig": sig(),
        "units": "f" if fahrenheit else "c",
        "sun": {"rise": d["sunrise"][0][11:16], "set": d["sunset"][0][11:16]},
    }


def main():
    data = None if "--force" in sys.argv else cached("weather.json", TTL)
    if data and (data.get("sig") != sig() or "week" not in data):   # another city or units, or an old cache
        data = None
    if not data:
        try:
            data = fetch()
            save("weather.json", data)
        except Exception as e:  # offline: whatever there is, even if old
            data = cached("weather.json", 10 ** 9) or {"error": str(e)[:120]}
    # demo (2026-11-25, HALO's README captures): $XDG_RUNTIME_DIR/halo-demo → no place name in the output
    # (the cache keeps it)
    if os.path.exists(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-demo")) and "loc" in data:
        data = dict(data, loc="")
    print(json.dumps(data, ensure_ascii=False))


if __name__ == "__main__":   # tests/ import it (2026-12-16)
    main()

"""weather-backend.py: Open-Meteo's answer → the JSON the hub, the lock, the start page and the welcome read.
No network: get() and location() are replaced by a canned answer."""
import datetime
import unittest

from halotest import load

wb = load("backends/weather-backend.py")

DAYS = 7
START = datetime.datetime(2026, 12, 16, 0, 0)


def answer(now="2026-12-16T10:15"):
    hours = [START + datetime.timedelta(hours=i) for i in range(24 * DAYS)]
    days = [(START + datetime.timedelta(days=i)).date() for i in range(DAYS)]
    return {
        "current": {"time": now, "temperature_2m": 8.4, "apparent_temperature": 5.6, "weather_code": 61,
                    "wind_speed_10m": 12.2, "relative_humidity_2m": 71, "is_day": 1, "wind_direction_10m": 200,
                    "wind_gusts_10m": 30.1, "pressure_msl": 1012.6, "cloud_cover": 80, "dew_point_2m": 3.2},
        "hourly": {"time": [h.strftime("%Y-%m-%dT%H:%M") for h in hours],
                   "temperature_2m": [float(i % 24) for i in range(len(hours))],
                   "weather_code": [0] * len(hours), "is_day": [1 if 8 <= h.hour < 18 else 0 for h in hours],
                   "precipitation_probability": [None if i == 11 else 40 for i in range(len(hours))],
                   "wind_speed_10m": [5.0] * len(hours), "uv_index": [2.4] * len(hours),
                   "visibility": [24000.0] * len(hours)},
        "daily": {"time": [d.isoformat() for d in days], "weather_code": [3] * DAYS,
                  "temperature_2m_max": [13.4] * DAYS, "temperature_2m_min": [-1.2] * DAYS,
                  "precipitation_probability_max": [None] + [70] * (DAYS - 1),
                  "sunrise": [f"{d.isoformat()}T08:29" for d in days], "sunset": [f"{d.isoformat()}T17:48" for d in days],
                  "precipitation_sum": [0.0] + [2.5] * (DAYS - 1), "uv_index_max": [3.1] * DAYS,
                  "wind_speed_10m_max": [20.0] * DAYS},
    }


class Fetch(unittest.TestCase):
    def setUp(self):
        self._get, self._loc = wb.get, wb.location
        wb.get = lambda url: answer()
        wb.location = lambda: (38.7, -9.1, "Testville")

    def tearDown(self):
        wb.get, wb.location = self._get, self._loc

    def test_now(self):
        d = wb.fetch()
        n = d["now"]
        self.assertEqual((n["temp"], n["feels"], n["desc"], n["hum"]), (8, 6, "Light rain", 71))
        self.assertEqual((n["dir"], n["gust"], n["pressure"], n["uv"], n["vis"]), ("S", 30, 1013, 2, 24.0))
        self.assertEqual((n["max"], n["min"], n["rain"]), (13, -1, 0.0))
        self.assertEqual(d["sun"], {"rise": "08:29", "set": "17:48"})

    def test_next_24_hours_start_now(self):
        h = wb.fetch()["hourly"]
        self.assertEqual(len(h), 24)
        self.assertEqual(h[0]["h"], "10:00")
        self.assertEqual(h[1]["rain"], 0)            # Open-Meteo's null → 0
        self.assertEqual(h[0]["temp"], 10)

    def test_week_from_today(self):
        w = wb.fetch()["week"]
        self.assertEqual(len(w), DAYS)
        self.assertEqual((w[0]["d"], w[0]["day"], w[0]["rain"]), ("Today", 16, 0))
        self.assertEqual((w[1]["d"], w[1]["mm"], w[1]["desc"]), ("Thu", 2.5, "Overcast"))

    def test_old_keys_stay(self):   # the lock, the start page and the welcome read these
        d = wb.fetch()
        self.assertEqual(len(d["days"]), 4)
        self.assertTrue(all(k in d["hours"][0] for k in ("h", "icon", "temp")))
        self.assertTrue(all(k in d for k in ("loc", "updated", "sig", "units")))


class Bits(unittest.TestCase):
    def test_compass(self):
        self.assertEqual([wb.compass(x) for x in (0, 22, 23, 90, 180, 337, 359, 360)],
                         ["N", "N", "NE", "E", "S", "N" if 337 / 45 + 0.5 >= 8 else "NW", "N", "N"])
        self.assertEqual(wb.compass(None), "")

    def test_night_sky_gets_the_moon(self):
        self.assertEqual(wb.icon(0, False), wb.MOON)
        self.assertEqual(wb.icon(0, True), wb.SUN)
        self.assertEqual(wb.icon(61, False), wb.CODES[61][0])


if __name__ == "__main__":
    unittest.main()

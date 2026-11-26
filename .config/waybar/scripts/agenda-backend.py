#!/usr/bin/env python3
# agenda-backend.py — eventos para el menú del reloj (~/.config/quickshell/calendar-menu).
#   agenda-backend.py month YYYY-MM          JSON {"days": {"YYYY-MM-DD": [ev…]}, "upcoming": [ev…], "sources": n}
#   agenda-backend.py add YYYY-MM-DD "HH:MM Título"   (o "Título" para todo el día) → evento local
#   agenda-backend.py remove ID              borra un evento local
#   agenda-backend.py calendars              JSON [{"id", "name", "on"}] (Settings → Bar → Calendars)
#   agenda-backend.py toggle CAL             muestra/oculta un calendario ("local" o el id de un .ics)
# month también devuelve "calendars": [{"id", "name", "on"}]; los ocultos (HIDDEN) no aportan eventos
# en ningún sitio (menú, hyprlock…) y sus .ics ni se descargan.
# ev = {"id", "date", "time" ("" = todo el día), "title", "local": bool}; upcoming = hoy y 7 días.
# Fuentes: eventos locales (~/.local/share/hypr/events.json) y calendarios .ics de las URL de
# ~/.config/hypr/calendars.txt (una por línea, # comentarios; p. ej. el enlace de compartir de
# Proton Calendar o la "dirección secreta en formato iCal" de Google). Se descargan cada 15 min
# a ~/.cache/hypr/calendars. Lector .ics mínimo, solo con la librería estándar: DTSTART con TZID,
# UTC o fecha, RRULE (DAILY/WEEKLY/MONTHLY/YEARLY con INTERVAL, COUNT, UNTIL y BYDAY semanal) y EXDATE.
import datetime as dt, hashlib, json, os, re, sys, time, urllib.request, uuid
from zoneinfo import ZoneInfo

LOCAL = os.path.expanduser("~/.local/share/hypr/events.json")
URLS = os.path.expanduser("~/.config/hypr/calendars.txt")
CACHE = os.path.expanduser("~/.cache/hypr/calendars")
HIDDEN = os.path.expanduser("~/.local/share/hypr/calendars-hidden.json")
TTL = 15 * 60
try:  # zona del sistema con sus cambios de hora (no el desfase de hoy)
    with open("/etc/localtime", "rb") as _f:
        TZ = ZoneInfo.from_file(_f)
except OSError:
    TZ = dt.datetime.now().astimezone().tzinfo
DAYS = {"MO": 0, "TU": 1, "WE": 2, "TH": 3, "FR": 4, "SA": 5, "SU": 6}


# --- Eventos locales ---
def load_local():
    try:
        with open(LOCAL) as f:
            return json.load(f)
    except (OSError, ValueError):
        return []


def save_local(evs):
    os.makedirs(os.path.dirname(LOCAL), exist_ok=True)
    with open(LOCAL + ".tmp", "w") as f:
        json.dump(evs, f, ensure_ascii=False, indent=1)
    os.replace(LOCAL + ".tmp", LOCAL)


# --- .ics ---
def load_hidden():
    try:
        with open(HIDDEN) as f:
            return set(json.load(f))
    except (OSError, ValueError):
        return set()


def ics_urls():
    try:
        with open(URLS) as f:
            urls = [l.strip() for l in f if l.strip() and not l.lstrip().startswith("#")]
    except OSError:
        return []
    return [(hashlib.sha1(re.sub(r"^webcal://", "https://", u).encode()).hexdigest()[:16],
             re.sub(r"^webcal://", "https://", u)) for u in urls]


def ics_name(cid, url):
    """X-WR-CALNAME de la copia en caché; si no, el dominio."""
    try:
        with open(os.path.join(CACHE, cid + ".ics"), encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("X-WR-CALNAME:"):
                    n = line.split(":", 1)[1].strip()
                    if n:
                        return n
                if line.startswith("BEGIN:VEVENT"):
                    break
    except OSError:
        pass
    return re.sub(r"^https?://([^/]+).*", r"\1", url)


def calendars():
    hidden = load_hidden()
    cals = [{"id": "local", "name": "Local"}]
    cals += [{"id": cid, "name": ics_name(cid, url)} for cid, url in ics_urls()]
    names = [c["name"] for c in cals]   # dos .ics con el mismo nombre ("My calendar"): numerados
    for c in cals:
        if names.count(c["name"]) > 1:
            c["name"] += " " + str(sum(1 for o in cals[:cals.index(c) + 1] if o["name"] == c["name"]))
        c["on"] = c["id"] not in hidden
    return cals


def fetch_ics(hidden):
    os.makedirs(CACHE, exist_ok=True)
    texts = []
    for cid, url in ics_urls():
        if cid in hidden:
            continue
        p = os.path.join(CACHE, cid + ".ics")
        try:
            if not os.path.exists(p) or time.time() - os.path.getmtime(p) > TTL:
                req = urllib.request.Request(url, headers={"User-Agent": "hypr-calendar-menu/1.0"})
                with urllib.request.urlopen(req, timeout=10) as r:
                    data = r.read()
                with open(p + ".tmp", "wb") as f:
                    f.write(data)
                os.replace(p + ".tmp", p)
        except Exception:
            pass  # sin red: la copia anterior, si hay
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                texts.append(f.read())
        except OSError:
            pass
    return texts


def unfold(text):
    return re.sub(r"\r?\n[ \t]", "", text).splitlines()


def parse_dt(value, params, local=True):
    """→ (datetime en la zona local, o en la suya con local=False, o date; todo_el_día)"""
    value = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return dt.datetime.strptime(value[:8], "%Y%m%d").date(), True
    t = dt.datetime.strptime(value[:15], "%Y%m%dT%H%M%S")
    if value.endswith("Z"):
        t = t.replace(tzinfo=dt.timezone.utc)
    elif "TZID" in params:
        try:
            t = t.replace(tzinfo=ZoneInfo(params["TZID"].strip('"')))
        except Exception:
            t = t.replace(tzinfo=TZ)
    else:
        t = t.replace(tzinfo=TZ)
    return (t.astimezone(TZ) if local else t), False


def parse_ics(text):
    events, ev = [], None
    for line in unfold(text):
        if line == "BEGIN:VEVENT":
            ev = {"exdate": set()}
        elif line == "END:VEVENT":
            if ev and "start" in ev:
                events.append(ev)
            ev = None
        elif ev is not None and ":" in line:
            head, value = line.split(":", 1)
            name, *ps = head.split(";")
            params = dict(p.split("=", 1) for p in ps if "=" in p)
            if name == "DTSTART":
                ev["start"], ev["allday"] = parse_dt(value, params)
                ev["wall"], _ = parse_dt(value, params, local=False)   # hora en la zona del evento
            elif name == "SUMMARY":
                ev["title"] = value.replace("\\,", ",").replace("\\;", ";").replace("\\n", " ").strip()
            elif name == "RRULE":
                ev["rrule"] = dict(p.split("=", 1) for p in value.split(";") if "=" in p)
            elif name == "EXDATE":
                for v in value.split(","):
                    d, _ = parse_dt(v, params)
                    ev["exdate"].add(d if isinstance(d, dt.date) and not isinstance(d, dt.datetime) else d.date())
            elif name == "STATUS" and value.strip() == "CANCELLED":
                ev["cancelled"] = True
            elif name == "RECURRENCE-ID":
                ev["override"] = True
    return [e for e in events if not e.get("cancelled")]


def add_months(d, n):
    y, m = divmod(d.month - 1 + n, 12)
    try:
        return d.replace(year=d.year + y, month=m + 1)
    except ValueError:
        return None  # 31 en un mes de 30, etc.: esa repetición no existe


def occurrences(ev, first, last):
    """Fechas (date) del evento entre first y last (incluidas)."""
    start = ev["start"]
    d0 = start if ev["allday"] else start.date()
    rule = ev.get("rrule")
    if not rule:
        return [d0] if first <= d0 <= last else []
    freq = rule.get("FREQ", "")
    interval = int(rule.get("INTERVAL", "1") or 1)
    count = int(rule["COUNT"]) if "COUNT" in rule else None
    until = None
    if "UNTIL" in rule:
        u, _ = parse_dt(rule["UNTIL"], {})
        until = u if not isinstance(u, dt.datetime) else u.date()
    byday = [DAYS[b[-2:]] for b in rule.get("BYDAY", "").split(",") if b[-2:] in DAYS]
    out, n, i = [], 0, 0
    while i < 5000:
        if freq == "DAILY":
            cands = [d0 + dt.timedelta(days=i * interval)]
        elif freq == "WEEKLY":
            week = d0 - dt.timedelta(days=d0.weekday()) + dt.timedelta(weeks=i * interval)
            cands = sorted(week + dt.timedelta(days=w) for w in (byday or [d0.weekday()]))
            cands = [c for c in cands if c >= d0]
        elif freq == "MONTHLY":
            cands = [add_months(d0, i * interval)]
        elif freq == "YEARLY":
            cands = [add_months(d0, 12 * i * interval)]
        else:
            return [d0] if first <= d0 <= last else []
        i += 1
        for c in cands:
            if c is None:
                continue
            if (until and c > until) or c > last:
                return out
            n += 1
            if count and n > count:
                return out
            if c >= first and c not in ev["exdate"]:
                out.append(c)
    return out


def collect(first, last):
    res = []
    hidden = load_hidden()
    for e in ([] if "local" in hidden else load_local()):
        d = dt.date.fromisoformat(e["date"])
        if first <= d <= last:
            res.append({"id": e["id"], "date": e["date"], "time": e.get("time", ""), "title": e["title"], "local": True})
    for text in fetch_ics(hidden):
        for ev in parse_ics(text):
            if ev.get("override"):
                continue  # instancias movidas: se quedan las de la regla (lector mínimo)
            for d in occurrences(ev, first, last):
                # Cada repetición a la misma hora en la zona del evento (cambios de hora incluidos)
                t = "" if ev["allday"] else dt.datetime.combine(d, ev["wall"].time(), ev["wall"].tzinfo).astimezone(TZ).strftime("%H:%M")
                res.append({"id": "", "date": d.isoformat(), "time": t, "title": ev.get("title", "(no title)"), "local": False})
    res.sort(key=lambda e: (e["date"], e["time"] or "", e["title"]))
    return res


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "month"
    if cmd == "add":
        date, text = sys.argv[2], sys.argv[3].strip()
        dt.date.fromisoformat(date)
        m = re.match(r"^(\d{1,2})[:.](\d{2})\s+(.+)$", text)
        ev = {"id": uuid.uuid4().hex[:8], "date": date, "time": "", "title": text}
        if m and int(m[1]) < 24 and int(m[2]) < 60:
            ev.update(time=f"{int(m[1]):02d}:{m[2]}", title=m[3])
        if ev["title"]:
            save_local(load_local() + [ev])
        return
    if cmd == "remove":
        save_local([e for e in load_local() if e["id"] != sys.argv[2]])
        return
    if cmd == "calendars":
        print(json.dumps(calendars(), ensure_ascii=False))
        return
    if cmd == "toggle":
        hidden = load_hidden() ^ {sys.argv[2]}
        os.makedirs(os.path.dirname(HIDDEN), exist_ok=True)
        with open(HIDDEN + ".tmp", "w") as f:
            json.dump(sorted(hidden), f)
        os.replace(HIDDEN + ".tmp", HIDDEN)
        return
    month = sys.argv[2] if len(sys.argv) > 2 else dt.date.today().strftime("%Y-%m")
    first = dt.date.fromisoformat(month + "-01")
    last = (add_months(first, 1) or first) - dt.timedelta(days=1)
    today = dt.date.today()
    # capturas y vídeos: eventos de ejemplo, no los reales — HYPR_DEMO (scripts/rice-*.sh) o, para HALO, el
    # archivo $XDG_RUNTIME_DIR/halo-demo (tools/readme-*.sh; el backend lo lanza la shell, sin ese env)
    if os.environ.get("HYPR_DEMO") or os.path.exists(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-demo")):
        sample = [(0, "18:30", "Gym"), (1, "", "Dotfiles cleanup"), (2, "10:00", "Dentist"),
                  (4, "21:00", "Concert"), (9, "", "Trip"), (15, "12:00", "Lunch with friends")]
        evs = [{"id": "", "date": (today + dt.timedelta(days=o)).isoformat(), "time": t, "title": n, "local": False}
               for o, t, n in sample]
    else:
        evs = collect(min(first, today), max(last, today + dt.timedelta(days=7)))
    days = {}
    for e in evs:
        if first.isoformat() <= e["date"] <= last.isoformat():
            days.setdefault(e["date"], []).append(e)
    upcoming = [e for e in evs if today.isoformat() <= e["date"] <= (today + dt.timedelta(days=7)).isoformat()]
    sources = len(ics_urls())
    print(json.dumps({"days": days, "upcoming": upcoming[:12], "sources": sources, "calendars": calendars()},
                     ensure_ascii=False))


main()

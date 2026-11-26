#!/usr/bin/env python3
# lyrics-backend.py TÍTULO ARTISTA ÁLBUM DURACIÓN_S URL — letra sincronizada para el menú de música
# (~/.config/quickshell/music-menu). Imprime JSON: {"lines": [{"t": segundos, "text": "…"}], "source": "…"}
# ("lines" vacío si no hay letra sincronizada).
# Orden: un .lrc junto al archivo (si URL es file://), la caché y LRCLIB (lrclib.net, sin clave).
# La caché (~/.cache/hypr-lyrics) guarda también las que no se encuentran, 3 días, para no repetir la búsqueda.
import hashlib, json, os, re, sys, time, urllib.parse, urllib.request

CACHE = os.path.expanduser("~/.cache/hypr-lyrics")
MISS_TTL = 3 * 86400
TAG = re.compile(r"\[(\d+):(\d+(?:[.:]\d+)?)\]")


def parse_lrc(text):
    lines = []
    for raw in text.splitlines():
        stamps = TAG.findall(raw)
        if not stamps:
            continue
        words = TAG.sub("", raw).strip()
        for m, s in stamps:
            lines.append({"t": round(int(m) * 60 + float(s.replace(":", ".")), 2), "text": words})
    lines.sort(key=lambda l: l["t"])
    return lines


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "hypr-music-menu/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=8) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


def clean(title):
    # "Song - Remastered 2011", "Song (feat. X)", "Song [Live]" → "Song"
    title = re.sub(r"\s*[\(\[](feat\.?|ft\.?|with|live|remaster|remastered|radio edit|explicit)[^\)\]]*[\)\]]", "", title, flags=re.I)
    return re.sub(r"\s+-\s+.*(remaster|version|edit|live|mix).*$", "", title, flags=re.I).strip()


def lrclib(title, artist, album, length):
    q = {"track_name": title, "artist_name": artist}
    if album:
        q["album_name"] = album
    if length > 0:
        q["duration"] = round(length)
    hit = get("https://lrclib.net/api/get?" + urllib.parse.urlencode(q))
    if hit and hit.get("syncedLyrics"):
        return hit["syncedLyrics"]
    # Búsqueda más laxa: sin álbum y con el título limpio; la de duración más parecida
    res = get("https://lrclib.net/api/search?" + urllib.parse.urlencode({"track_name": clean(title), "artist_name": artist})) or []
    res = [r for r in res if r.get("syncedLyrics")]
    if length > 0:
        res = [r for r in res if abs((r.get("duration") or 0) - length) < 8]
        res.sort(key=lambda r: abs((r.get("duration") or 0) - length))
    return res[0]["syncedLyrics"] if res else None


def main():
    title, artist, album, length, url = (sys.argv[1:] + [""] * 5)[:5]
    length = float(length or 0)
    out = {"lines": [], "source": ""}
    if not title:
        return out

    if url.startswith("file://"):
        path = os.path.splitext(urllib.parse.unquote(url[7:]))[0] + ".lrc"
        if os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as f:
                return {"lines": parse_lrc(f.read()), "source": "local"}

    os.makedirs(CACHE, exist_ok=True)
    key = hashlib.sha1(f"{artist.lower()}\0{title.lower()}".encode()).hexdigest()
    path = os.path.join(CACHE, key + ".json")
    try:
        with open(path) as f:
            cached = json.load(f)
        if cached["lines"] or time.time() - os.path.getmtime(path) < MISS_TTL:
            return cached
    except (OSError, ValueError, KeyError):
        pass

    try:
        lrc = lrclib(title, artist, album, length)
    except Exception:
        return out          # sin red: no se guarda, se reintenta la próxima vez
    out = {"lines": parse_lrc(lrc) if lrc else [], "source": "lrclib" if lrc else ""}
    with open(path + ".tmp", "w") as f:
        json.dump(out, f)
    os.replace(path + ".tmp", path)
    return out


print(json.dumps(main(), ensure_ascii=False))

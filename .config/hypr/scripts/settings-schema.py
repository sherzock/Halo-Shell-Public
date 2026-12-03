#!/usr/bin/env python3
"""settings-schema.py — ~/.config/hypr/settings.json against settings.schema.json (2026-11-16).

  settings-schema.py validate [FILE]   errors (unknown key, wrong type, value not allowed) and warnings
                                       (outside the usual range); exit 1 on errors. rice doctor / rice check
  settings-schema.py get KEY           the value in settings.json, or the schema default (for scripts)
  settings-schema.py defaults          all defaults as nested JSON
  settings-schema.py docs              docs/settings.md (markdown on stdout)
"""
import difflib
import json
import os
import sys

HYPR = os.path.expanduser("~/.config/hypr")
SCHEMA = os.path.join(HYPR, "settings.schema.json")
SETTINGS = os.path.join(HYPR, "settings.json")


def load(path):
    with open(path) as f:
        return json.load(f)


def flatten(o, prefix="", schema=None):
    """settings.json → {dotted key: value}; a schema "map" key stays one value."""
    out = {}
    for k, v in o.items():
        key = prefix + k
        if isinstance(v, dict) and not (schema and schema.get(key, {}).get("type") == "map"):
            out.update(flatten(v, key + ".", schema))
        else:
            out[key] = v
    return out


def nest(flat):
    root = {}
    for key, v in flat.items():
        o = root
        parts = key.split(".")
        for p in parts[:-1]:
            o = o.setdefault(p, {})
        o[parts[-1]] = v
    return root


def type_ok(t, v):
    if t == "bool":
        return isinstance(v, bool)
    if t == "int":
        return isinstance(v, int) and not isinstance(v, bool)
    if t == "number":
        return isinstance(v, (int, float)) and not isinstance(v, bool)
    if t == "string":
        return isinstance(v, str)
    if t == "list":
        return isinstance(v, list)
    if t == "map":
        return isinstance(v, dict)
    return True


def validate(path):
    keys = load(SCHEMA)["keys"]
    try:
        cfg = load(path)
    except FileNotFoundError:
        print(f"{path}: missing (every setting at its default)")
        return 0
    except json.JSONDecodeError as e:
        print(f"error  {path}: not valid JSON ({e})")
        return 1
    errors, warnings = [], []
    for key, v in flatten(cfg, schema=keys).items():
        s = keys.get(key)
        # plugins.ID.KEY (2026-12-03): a plugin's own settings, declared in its plugin.json (tools/plugins.py checks it)
        if s is None and key.startswith("plugins.") and key.count(".") >= 2:
            continue
        if s is None:
            near = difflib.get_close_matches(key, keys, n=1, cutoff=0.75)
            errors.append(f"{key}: unknown key" + (f" (did you mean {near[0]}?)" if near else ""))
            continue
        t = s["type"]
        if not type_ok(t, v):
            errors.append(f"{key}: should be {t}, is {json.dumps(v)}")
            continue
        vals = list(v.values()) if t == "map" else [v]
        for x in vals:
            if "enum" in s and x not in s["enum"]:
                errors.append(f"{key}: {json.dumps(x)} is not one of {', '.join(json.dumps(e) for e in s['enum'])}")
            elif "presets" in s and x not in s["presets"] and not ("min" in s or "max" in s):
                warnings.append(f"{key}: {json.dumps(x)} is not one Settings offers ({', '.join(map(str, s['presets']))})")
        if t in ("int", "number"):
            if "min" in s and v < s["min"]:
                (errors if s.get("presets") is None else warnings).append(f"{key}: {v} is below {s['min']}")
            if "max" in s and v > s["max"]:
                warnings.append(f"{key}: {v} is above {s['max']} (Settings goes up to {s['max']})")
    for e in errors:
        print(f"error  {e}")
    for w in warnings:
        print(f"warn   {w}")
    if not errors and not warnings:
        print(f"{os.path.basename(path)}: OK ({len(flatten(cfg, schema=keys))} keys set, {len(keys)} known)")
    return 1 if errors else 0


def get(key):
    keys = load(SCHEMA)["keys"]
    if key not in keys:
        print(f"unknown key: {key}", file=sys.stderr)
        return 2
    try:
        flat = flatten(load(SETTINGS), schema=keys)
    except Exception:
        flat = {}
    v = flat.get(key, keys[key]["default"])
    print(v if isinstance(v, str) else json.dumps(v))
    return 0


def docs():
    sch = load(SCHEMA)
    keys = sch["keys"]
    out = ["# Settings", "",
           "Every key of `~/.config/hypr/settings.json`. Generated from `~/.config/hypr/settings.schema.json` by "
           "`rice docs` — edit the schema, not this file. Settings (Super+I) writes the file; a key that isn't in it "
           "has its default. `rice doctor` checks the file against the schema.", ""]
    section = None
    for k, s in keys.items():
        if s.get("section") != section:
            section = s.get("section")
            out += ["", f"## {section}", "", "| Key | Type | Default | Allowed | What |", "|---|---|---|---|---|"]
        allowed = ""
        if "enum" in s:
            allowed = " · ".join(f"`{json.dumps(v)}`" for v in s["enum"])
        elif "min" in s or "max" in s:
            allowed = f"{s.get('min', '')} – {s.get('max', '')}" + (f" (step {s['step']})" if "step" in s else "")
            if "presets" in s:
                allowed += " · offered: " + ", ".join(map(str, s["presets"]))
        elif "presets" in s:
            allowed = "offered: " + ", ".join(f"`{v}`" for v in s["presets"])
        out.append(f"| `{k}` | {s['type']} | `{json.dumps(s['default'], ensure_ascii=False)}` | {allowed} | {s.get('desc', '')} |")
    print("\n".join(out))
    return 0


def main():
    a = sys.argv[1:]
    if not a or a[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    if a[0] == "validate":
        return validate(a[1] if len(a) > 1 else SETTINGS)
    if a[0] == "get" and len(a) == 2:
        return get(a[1])
    if a[0] == "defaults":
        print(json.dumps(nest({k: s["default"] for k, s in load(SCHEMA)["keys"].items()}), indent=2))
        return 0
    if a[0] == "docs":
        return docs()
    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())

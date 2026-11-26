#!/usr/bin/env python3
"""make-sounds.py (2026-11-26): HALO's sounds, synthesised from scratch with numpy (no samples, no scipy: the filters
are written here). Replaces the zen pads of make-sounds-zen.py (4.5 s each). Takes so far: breakbeat, then
"glyph" (LED-interface blips) — the user liked neither and asked how I'd do them from the rice's own look. So:

  light that blooms   every sound starts from almost nothing and opens (a low-pass opening in 40-80 ms), like the
                      boot's point of light — no hard hits
  the eclipse         some close again at the end (the filter shuts: covered) and leave one faint high partial,
                      the corona
  periwinkle          D Lydian: the raised 4th sounds bright, floating, a bit unreal — between blue and violet
  film grain          a very low crackle under the tone, like the grain over every panel
  the horizon         a soft sub under the important ones
  space               detuned voices spread in stereo, a short ping-pong echo; slow, wide, never busy

  notify      a two-note point of light that blooms and leaves a corona (~0.9 s)
  critical    PANIC's ring: two low pulses a tritone apart, opening and shutting fast — the red eclipse breathing
  timer-done  the boot animation as sound: a high point appears, blooms into a wide Lydian chord, the eclipse
              covers it and the corona breathes once (~2.2 s)

Only the sounds HALO plays today: notify, critical, timer-done (timer, pomodoro focus / break end). The interface
sounds (open, close, click…) were taken out on 2026-11-03 and stay out.

    make-sounds.py preview      → ~/.cache/halo/sounds-preview/H-halo/*.wav     make-sounds.py play H   listens
    make-sounds.py build H      → ~/.config/hypr/sounds/{notify,critical,timer-done}.wav
                                  (the previous ones are kept in sounds/previous/ the first time)
"""
import math
import os
import shutil
import subprocess
import sys
import time
import wave

import numpy as np

SR = 48000
rng = np.random.default_rng(170)
OUT = os.path.expanduser("~/.config/hypr/sounds")
PREVIEW = os.path.expanduser("~/.cache/halo/sounds-preview")
NAMES = ["notify", "critical", "timer-done"]


# ---------------------------------------------------------------- dsp
def T(d):
    return np.arange(int(d * SR)) / SR


def noise(d):
    return rng.uniform(-1, 1, int(d * SR))


def biquad(x, kind, f, q=0.707):
    """RBJ biquad; f may be an array (a sweep), coefficients then change every 32 samples."""
    x = np.asarray(x, dtype=float)
    y = np.zeros_like(x)
    fs = np.broadcast_to(np.asarray(f, dtype=float), x.shape)
    x1 = x2 = y1 = y2 = 0.0
    for s in range(0, len(x), 32):
        w = 2 * math.pi * min(max(fs[s], 20.0), SR * 0.45) / SR
        cw, sw = math.cos(w), math.sin(w)
        al = sw / (2 * q)
        if kind == "lp":
            b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
        elif kind == "hp":
            b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
        else:  # bp, 0 dB peak
            b0, b1, b2 = al, 0.0, -al
        a0, a1, a2 = 1 + al, -2 * cw, 1 - al
        b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
        for n in range(s, min(s + 32, len(x))):
            xn = x[n]
            yn = b0 * xn + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2, x1, y2, y1 = x1, xn, y1, yn
            y[n] = yn
    return y


def env(t, decay, attack=0.001):
    return np.minimum(1, t / attack) * np.exp(-t / decay)


def place(buf, x, at, gain=1.0, pan=0.0):
    """mix mono x into stereo buf at time `at` (s), equal-power pan -1..1"""
    i = int(at * SR)
    if i >= len(buf):
        return
    x = x[: len(buf) - i] * gain
    a = (pan + 1) * math.pi / 4
    buf[i:i + len(x), 0] += x * math.cos(a)
    buf[i:i + len(x), 1] += x * math.sin(a)


def finish(buf, rms_db=-19.0, peak_db=-1.0, fade=0.03):
    lvl = np.abs(buf).max(axis=1)
    nz = np.nonzero(lvl > lvl.max() * 10 ** (-50 / 20))[0]      # trim the tail where it falls under -50 dB
    buf = buf[: (nz[-1] + 1) if len(nz) else len(buf)]
    f = min(int(fade * SR), len(buf))
    buf[-f:] *= np.linspace(1, 0, f)[:, None]
    buf[: 48] *= np.linspace(0, 1, 48)[:, None]       # no click at the start
    buf = buf / (np.sqrt(np.mean(buf ** 2)) + 1e-9) * 10 ** (rms_db / 20)   # the same loudness for all of them
    ceil = 10 ** (peak_db / 20)
    return np.where(np.abs(buf) > ceil * 0.7, np.sign(buf) * (ceil * 0.7 + ceil * 0.3 * np.tanh((np.abs(buf) - ceil * 0.7) / (ceil * 0.3))), buf)


# a silent lead-in (2026-11-26): Bluetooth headphones suspend when idle, and waking the link takes a moment —
# the start of the sound was lost ("el sonido de notificación suena cortado"). The user preferred this to keeping
# the link always up. Only on event sounds; not on the ones timed to an animation (unlock, welcome, welcome-out)
# or that must answer at once (volume, hover, select).
PREROLL = 0.4
PREROLL_NAMES = {"notify", "critical", "timer-done", "device-in", "device-out", "privacy-alert", "lock", "rec-on",
                 "rec-off", "focus-on", "focus-off", "game-on", "game-off", "awake-on", "awake-off", "ghost-on",
                 "ghost-off", "lofi-on", "lofi-off"}


def preroll(name, buf):
    return np.vstack([np.zeros((int(PREROLL * SR), 2)), buf]) if name in PREROLL_NAMES else buf


def write(path, buf):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = (np.clip(buf, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ---------------------------------------------------------------- halo voices
def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


D_LYDIAN = [0, 2, 4, 6, 7, 9, 11]          # D E F# G# A B C#


def grain(d, level=0.03):
    """film grain: sparse crackle + a breath of hiss, band-limited so it stays under the tone"""
    n = int(d * SR)
    x = np.zeros(n)
    hits = rng.random(n) < 120 / SR                      # ~120 specks a second
    x[hits] = rng.uniform(-1, 1, hits.sum())
    x = biquad(x, "bp", 3500, 0.8) * 3 + biquad(rng.uniform(-1, 1, n), "bp", 6000, 0.5) * 0.15
    return x * level


def voice(m, d, attack=0.06, decay=None, open_=(700, 6500), shut=None, detune=0.004, fm_index=0.6):
    """one note of light: three detuned soft-FM partials; a low-pass that opens over the attack (the bloom)
    and, with `shut` = (at, to_hz), closes again (the eclipse covering it)"""
    t = T(d)
    f = hz(m)
    x = 0
    for k in (-1, 0, 1):
        ph = 2 * math.pi * f * (1 + k * detune) * t
        x = x + np.sin(ph + fm_index * np.exp(-t / 0.25) * np.sin(2 * ph))
    x /= 3
    cut = open_[0] + (open_[1] - open_[0]) * (1 - np.exp(-t / max(attack, 0.005)))
    if shut:
        at, to = shut
        k = np.clip((t - at) / 0.18, 0, 1)
        cut = cut * (1 - k) + to * k
    a = np.clip(t / attack, 0, 1) ** 2                       # eases in: blooms, doesn't hit
    e = a * (np.exp(-t / decay) if decay else 1.0)
    return biquad(x, "lp", cut, 0.8) * e


def corona(m, d, swell=0.25, breathe=False):
    """the faint high partial left round the eclipse; `breathe` swells it once (the eclipse breathing)"""
    t = T(d)
    a = np.clip(t / swell, 0, 1) * np.exp(-np.clip(t - swell, 0, None) / (d / 3))
    if breathe:
        a = a * (0.55 + 0.45 * np.sin(np.pi * np.clip(t / d, 0, 1)) ** 2)
    return np.sin(2 * math.pi * hz(m) * t) * a * (1 + 0.15 * np.sin(2 * math.pi * 5.5 * t))


def sub(m, d, swell=0.08):
    t = T(d)
    return np.sin(2 * math.pi * hz(m) * t) * np.clip(t / swell, 0, 1) * np.exp(-t / (d / 3))


def pingpong(buf, time_=0.11, fb=0.35, taps=4, wet=0.4):
    """a short stereo ping-pong echo (the only space these get)"""
    n = int(time_ * SR)
    out = np.zeros((len(buf) + n * taps, 2))
    out[: len(buf)] += buf
    g = wet
    for k in range(1, taps + 1):
        out[k * n: k * n + len(buf), k % 2] += buf.mean(axis=1) * g
        g *= fb
    return out


def new(d):
    return np.zeros((int(d * SR), 2))


def wide(buf, x, at, gain, spread=0.35):
    """a voice in stereo: the same note slightly delayed and panned, for width"""
    place(buf, x, at, gain * 0.75, -spread)
    place(buf, x, at + 0.011, gain * 0.75, spread)


# ---------------------------------------------------------------- the halo set
def style_h():
    out = {}
    D5 = 74
    b = new(1.2)                                              # notify: A5 then D6 bloom, a G#6 corona
    wide(b, voice(D5 + 7, 0.8, 0.045, 0.22), 0.0, 0.55)
    wide(b, voice(D5 + 12, 0.8, 0.05, 0.26), 0.07, 0.5, 0.45)
    place(b, corona(D5 + 18 + 12, 0.7, 0.12), 0.1, 0.06)
    place(b, grain(0.6), 0.0, 1.0)
    out["notify"] = finish(pingpong(b, 0.14, 0.3, 3, 0.22), rms_db=-21)
    b = new(1.6)                                              # critical: two tritone pulses that open and shut
    for at in (0.0, 0.42):
        wide(b, voice(D5 - 12, 0.38, 0.03, None, (400, 4200), (0.16, 300), 0.008, 1.2), at, 0.6)
        wide(b, voice(D5 - 6, 0.38, 0.03, None, (400, 4200), (0.16, 300), 0.008, 1.2), at + 0.006, 0.45, 0.5)
        place(b, sub(D5 - 24, 0.4, 0.03), at, 0.5)
    place(b, corona(D5 + 18, 0.6, 0.05), 0.5, 0.05)
    place(b, grain(1.0, 0.04), 0.0, 1.0)
    out["critical"] = finish(pingpong(b, 0.1, 0.25, 2, 0.15), rms_db=-19)
    b = new(3.0)                                              # timer-done: point → bloom → covered → corona breathes
    place(b, corona(D5 + 24, 0.5, 0.35), 0.0, 0.12)                          # the point of light
    chord = [D5 - 12, D5 - 5, D5 + 4, D5 + 11, D5 + 18]                      # D A F# C# G#: Dmaj7(#11)
    for k, m in enumerate(chord):
        wide(b, voice(m, 1.8, 0.09, None, (500, 7000), (0.75, 450), 0.005, 0.5), 0.32 + k * 0.025, 0.42,
             0.2 + 0.12 * k)
    place(b, sub(D5 - 24, 1.4, 0.15), 0.32, 0.4)
    place(b, corona(D5 + 30, 1.6, 0.3, breathe=True), 1.05, 0.08)             # the corona, breathing once
    place(b, grain(2.6, 0.03), 0.0, 1.0)
    out["timer-done"] = finish(pingpong(b, 0.18, 0.35, 4, 0.25), rms_db=-20, fade=0.25)
    return out


def bezier(x, x1, y1, x2, y2):
    """CSS/Qt cubic-bezier easing evaluated at x (0..1 array): the same curves the QML animations use"""
    u = np.linspace(0, 1, 2001)
    bx = 3 * (1 - u) ** 2 * u * x1 + 3 * (1 - u) * u ** 2 * x2 + u ** 3
    by = 3 * (1 - u) ** 2 * u * y1 + 3 * (1 - u) * u ** 2 * y2 + u ** 3
    return np.interp(np.clip(x, 0, 1), bx, by)


def ramp(t, t0, t1, curve=None):
    """0 → 1 between t0 and t1 (an animation's progress), through an easing"""
    x = np.clip((t - t0) / (t1 - t0), 0, 1)
    return curve(x) if curve else x


def style_h_more():
    """2026-11-26, the second batch (the user: "hazme una preview… para el unlock la animación de welcome back,
    que suene acorde"): unlock, lock, volume-0…10, device-in, device-out."""
    out = {}
    D5 = 74
    # ---- unlock: timed to Lock.qml's outro, from unlock() at 0 s:
    #   0–0.2 the square fills · 0.2–1.1 the eclipse grows ×14 (bezier .6,0,.2,1) · 1.1–1.32 the welcome light
    #   (OutQuad) · hold to 1.77 · 1.77–3.17 the light gives way to the desktop (InOutQuad)
    L = 3.4
    t = T(L)
    b = new(L)
    place(b, voice(D5 + 12, 0.3, 0.012, 0.07, (2000, 6000)), 0.0, 0.25)        # the square fills: a drop of light
    grow = ramp(t, 0.2, 1.1, lambda x: bezier(x, 0.6, 0, 0.2, 1))
    fade = 1 - ramp(t, 1.77, 3.17, lambda x: np.where(x < 0.5, 2 * x * x, 1 - (-2 * x + 2) ** 2 / 2))
    air = biquad(rng.uniform(-1, 1, len(t)), "bp", 250 + 5200 * grow, 1.4) * grow ** 1.6 * (t < 1.25)
    air *= np.clip((1.25 - t) / 0.12, 0, 1)                                     # the rise ends as the light lands
    place(b, air, 0.0, 0.35, -0.2)
    place(b, np.roll(air, 480), 0.0, 0.35, 0.2)                                # the other side, a hair later
    rise = sum(np.sin(2 * math.pi * hz(m) * t) for m in (D5 - 24, D5 - 17, D5 - 12)) / 3
    rise = biquad(rise, "lp", 150 + 5000 * grow, 0.9) * (0.15 + 0.85 * grow) * np.clip((1.3 - t) / 0.2, 0, 1)
    place(b, rise, 0.0, 0.4)
    light = new(L)                                                              # the welcome light: Dmaj7(#11)
    for k, m in enumerate([D5 - 12, D5 - 5, D5, D5 + 4, D5 + 11, D5 + 18]):
        wide(light, voice(m, L - 1.1, 0.13, None, (900, 8000)), 1.1 + k * 0.012, 0.36, 0.15 + 0.1 * k)
    place(light, sub(D5 - 24, 1.6, 0.1), 1.1, 0.45)
    for i, m in enumerate([D5 + 24, D5 + 28, D5 + 31, D5 + 30, D5 + 35]):        # sparkle as the light lands
        place(light, corona(m, 0.35, 0.01), 1.12 + i * 0.07, 0.05, (-0.6, 0.5, -0.3, 0.6, 0)[i])
    place(light, corona(D5 + 30, 2.0, 0.2, breathe=True), 1.3, 0.07)
    b += light * fade[:, None]
    place(b, grain(L, 0.025), 0.0, 1.0)
    out["unlock"] = finish(pingpong(b, 0.16, 0.3, 3, 0.18), rms_db=-21, fade=0.2)
    # ---- lock: the light closes to a point and the eclipse shuts over it (~0.9 s)
    b = new(1.2)
    for k, m in enumerate([D5 - 12, D5 - 5, D5 + 4, D5 + 11]):
        x = voice(m, 0.75, 0.015, None, (7000, 7000), (0.05, 260), 0.005, 0.7)
        wide(b, x * np.exp(-T(0.75) / 0.35), k * 0.01, 0.45, 0.15 + 0.1 * k)
    place(b, sub(D5 - 24, 0.5, 0.02), 0.32, 0.6)                               # the eclipse closing: a soft low
    place(b, corona(D5 + 30, 0.5, 0.05), 0.4, 0.05)                             # one point of light left, briefly
    place(b, grain(1.0, 0.03), 0.0, 1.0)
    out["lock"] = finish(pingpong(b, 0.12, 0.25, 2, 0.15), rms_db=-21)
    # ---- volume: a drop of light whose pitch follows the level (D Lydian, D4 at 0 % → D6 at 100 %)
    scale = [D5 - 12 + o + 12 * k for k in range(3) for o in D_LYDIAN]
    for lvl in range(11):
        m = scale[round(lvl * 1.4)]
        b = new(0.16)
        place(b, voice(m, 0.14, 0.008, 0.045, (3000, 7000), None, 0.003, 0.4), 0.0, 0.8)
        out[f"volume-{lvl}"] = finish(b, rms_db=-20, fade=0.02)
    # ---- device in / out: two notes up and opening / down and closing
    b = new(0.7)
    wide(b, voice(D5 + 7, 0.45, 0.03, 0.12), 0.0, 0.5)
    wide(b, voice(D5 + 14, 0.5, 0.035, 0.16), 0.09, 0.45, 0.45)
    place(b, grain(0.5), 0.0, 1.0)
    out["device-in"] = finish(pingpong(b, 0.12, 0.25, 2, 0.15), rms_db=-21)
    b = new(0.7)
    wide(b, voice(D5 + 14, 0.4, 0.02, 0.12, (6000, 6000), (0.05, 700)), 0.0, 0.45)
    wide(b, voice(D5 + 7, 0.5, 0.025, 0.14, (5000, 5000), (0.08, 400)), 0.09, 0.5, 0.45)
    place(b, grain(0.5), 0.0, 1.0)
    out["device-out"] = finish(pingpong(b, 0.12, 0.25, 2, 0.15), rms_db=-21)
    return out


def style_welcome():
    """2026-11-26 (the user: "un audio para el welcome screen, coordinado con las animaciones"). Welcome.qml's
    boot, from replay() at 0 s: the point of light blooms 0–1.1 s (scale bezier .2,.8,.2,1; opacity in .33 s) ·
    at .9 s it dims to 35 % and the eclipse covers it .9–1.6 s (bezier .6,0,.2,1), the orbiting rings fade in
    (.6 s) · at 1.7 s the words come in, .8 s each, staggered: GOOD +50 ms, AFTERNOON +120, the arc +200,
    weather / updates +250, apps A–D +300…+420, stats +450, agenda +500, RESTORE +600."""
    D5 = 74
    L = 4.6
    t = T(L)
    b = new(L)
    ease_out = lambda x: bezier(x, 0.2, 0.8, 0.2, 1)
    # the point of light: a high point that appears with the bloom's opacity
    place(b, corona(D5 + 31, 1.0, 0.33), 0.0, 0.1)
    # the bloom: a Lydian chord opening as the light grows, dimmed to 35 % at .9 s, shut by the eclipse
    grow = ramp(t, 0.0, 1.1, ease_out)
    cover = ramp(t, 0.9, 1.6, lambda x: bezier(x, 0.6, 0, 0.2, 1))
    level = np.clip(t / 0.33, 0, 1) * np.where(t < 0.9, 1.0, 0.35 + 0.65 * (1 - np.clip((t - 0.9) / 0.15, 0, 1)))
    bloom = 0
    for k, m in enumerate([D5 - 12, D5 - 5, D5 + 4, D5 + 11, D5 + 18]):
        ph = 2 * math.pi * hz(m) * t
        bloom = bloom + np.sin(ph + 0.5 * np.exp(-t / 0.4) * np.sin(2 * ph)) * (1 - 0.08 * k)
    cut = 300 + 7000 * grow
    cut = cut * (1 - cover) + 260 * cover                                       # the eclipse closes over it
    bloom = biquad(bloom / 5, "lp", cut, 0.8) * level * (1 - 0.7 * cover)
    place(b, bloom, 0.0, 0.55, -0.15)
    place(b, np.roll(bloom, 520), 0.0, 0.55, 0.15)
    place(b, sub(D5 - 24, 0.9, 0.1), 1.5, 0.5)                                  # the eclipse settles (peak at 1.6 s)
    # the orbiting rings: two faint high tones circling in stereo (orbA 16 s, orbB 10 s, backwards)
    for m, period, sign, g in [(D5 + 19, 16, 1, 0.05), (D5 + 26, 10, -1, 0.035)]:
        ring = corona(m, 3.2, 0.6)
        tr = T(3.2)
        pan = np.sin(sign * 2 * math.pi * (tr / period * 6))                    # a few turns, sped up to be heard
        i = int(0.9 * SR)
        n = min(len(ring), len(b) - i)
        b[i:i + n, 0] += ring[:n] * g * (1 - pan[:n]) / 2 * 1.4
        b[i:i + n, 1] += ring[:n] * g * (1 + pan[:n]) / 2 * 1.4
    # the words: a glint per group, rising through the chord; RESTORE, last and warmest, rings on
    glints = [(0.05, D5 + 12), (0.12, D5 + 16), (0.20, D5 + 19), (0.25, D5 + 23),
              (0.30, D5 + 24), (0.34, D5 + 26), (0.38, D5 + 28), (0.42, D5 + 30),
              (0.45, D5 + 21), (0.50, D5 + 18)]
    for k, (d, m) in enumerate(glints):
        place(b, voice(m, 0.9, 0.05, 0.22, (2500, 7000)), 1.7 + d, 0.12, (-0.6 + 1.2 * (k % 5) / 4))
    for k, m in enumerate([D5 - 12, D5 - 5, D5 + 4, D5 + 7]):                   # RESTORE
        wide(b, voice(m, 2.2, 0.12, 0.7, (600, 4000)), 2.3 + k * 0.015, 0.28, 0.2 + 0.1 * k)
    place(b, grain(L, 0.025), 0.0, 1.0)
    out = {"welcome": finish(pingpong(b, 0.17, 0.3, 3, 0.2), rms_db=-22, fade=0.4)}
    # hover: the faintest drop of light, no echo (it can come many times in a row)
    b = new(0.1)
    place(b, voice(D5 + 26, 0.09, 0.006, 0.025, (4000, 8000), None, 0.002, 0.3), 0.0, 0.8)
    out["hover"] = finish(b, rms_db=-30, fade=0.015)
    # select: a two-note glint that blooms (an app, RESTORE, updates)
    b = new(0.6)
    wide(b, voice(D5 + 12, 0.4, 0.01, 0.1, (3000, 8000)), 0.0, 0.55)
    wide(b, voice(D5 + 19, 0.4, 0.012, 0.12, (3000, 8000)), 0.035, 0.45, 0.5)
    place(b, corona(D5 + 30, 0.3, 0.02), 0.04, 0.05)
    out["select"] = finish(pingpong(b, 0.1, 0.25, 2, 0.15), rms_db=-23)
    # welcome-out: Welcome.qml's exit (`leave` 0 → 1 in 750 ms): words and rings fade 0–.26 s, the eclipse
    # shrinks to a point .1–.65 s (ease in), the screen fades .45–.75 s
    L2 = 1.0
    t = T(L2)
    b = new(L2)
    for k, m in enumerate([D5 + 24, D5 + 19, D5 + 16]):                         # the words leave, falling
        place(b, voice(m, 0.3, 0.008, 0.08, (5000, 8000)), k * 0.06, 0.12, (0.4, 0, -0.4)[k])
    shrink = ramp(t, 0.1, 0.65, lambda x: x ** 2.2)
    chord = sum(np.sin(2 * math.pi * hz(m) * t) for m in (D5 - 12, D5 - 5, D5 + 4)) / 3
    chord = biquad(chord, "lp", 3500 * (1 - shrink) + 200, 0.8) * np.clip(t / 0.06, 0, 1) * (1 - shrink) ** 0.7
    place(b, chord, 0.0, 0.5, -0.1)
    place(b, np.roll(chord, 400), 0.0, 0.5, 0.1)
    place(b, corona(D5 + 31, 0.35, 0.03), 0.6, 0.07)                            # the last point, going out
    place(b, grain(0.8, 0.02), 0.0, 1.0)
    out["welcome-out"] = finish(pingpong(b, 0.12, 0.25, 2, 0.12), rms_db=-24, fade=0.15)
    return out


def style_panels_modes():
    """2026-11-26 (the user: "sonidos para los paneles y para cuando se activen distintos modos"). Panels enter in
    a .62 s cascade (common/Enter.qml) and leave in .3 s; modes flash on the island (Bar.qml modeFlash). Each
    mode has its own gesture; "off" is the same gesture backwards."""
    D5 = 74
    out = {}

    def chord_tone(ms, d, cut, amp, detune=0.004):
        t = T(d)
        x = 0
        for m in ms:
            for k in (-1, 1):
                ph = 2 * math.pi * hz(m) * (1 + k * detune) * t
                x = x + np.sin(ph + 0.4 * np.sin(2 * ph))
        return biquad(x / (2 * len(ms)), "lp", cut, 0.8) * amp

    # (panels open / close: made, then taken out again by the user, 2026-11-26 — panels stay silent)

    # ---- focus: a wide chord narrows to one low D (on) / opens out of it (off)
    L = 1.1
    t = T(L)
    for name, k in (("focus-on", ramp(t, 0.05, 0.8)), ("focus-off", 1 - ramp(t, 0.05, 0.8))):
        b = new(L)
        wide_part = chord_tone([D5 - 5, D5 + 4, D5 + 11, D5 + 18], L, 7000 * (1 - k) + 300, 1 - k)
        centre = chord_tone([D5 - 12], L, 2500, 0.4 + 0.6 * k)
        a = np.clip(t / 0.06, 0, 1) * np.clip((L - t) / 0.3, 0, 1)
        place(b, (wide_part + centre) * a, 0.0, 0.6, -0.1)
        place(b, np.roll((wide_part + centre) * a, 500), 0.0, 0.6, 0.1)
        place(b, grain(L, 0.02), 0.0, 1.0)
        out[name] = finish(pingpong(b, 0.14, 0.25, 2, 0.12), rms_db=-22)

    # ---- game: a fast Lydian run up and a low hit (on) / down, landing soft (off)
    run = [D5 - 12, D5 - 8, D5 - 5, D5 - 1, D5 + 2, D5 + 6, D5 + 9]
    for name, notes in (("game-on", run), ("game-off", run[::-1])):
        b = new(0.9)
        for i, m in enumerate(notes):
            place(b, voice(m + 12, 0.25, 0.006, 0.07, (3000, 8000)), i * 0.035, 0.4, -0.6 + 1.2 * i / 6)
        place(b, sub(D5 - 24 if name == "game-on" else D5 - 29, 0.5, 0.01), 0.26, 0.6)
        out[name] = finish(pingpong(b, 0.09, 0.25, 2, 0.15), rms_db=-21)

    # ---- awake: a high point opens and stays a moment (on) / closes and sinks a little (off)
    L = 1.1
    t = T(L)
    for name, up in (("awake-on", True), ("awake-off", False)):
        b = new(L)
        f = hz(D5 + 24) * (1 if up else 2 ** (-2 / 12 * ramp(t, 0.2, 1.0)))
        x = np.sin(2 * math.pi * np.cumsum(f) / SR)
        a = (ramp(t, 0, 0.35) if up else 1 - ramp(t, 0.1, 1.0)) * np.clip((L - t) / 0.25, 0, 1)
        place(b, x * a * (1 + 0.12 * np.sin(2 * math.pi * 4 * t)), 0.0, 0.25)
        wide(b, voice(D5 + 12, 0.9, 0.2 if up else 0.01, 0.4, (800, 5000)), 0.0, 0.3)
        out[name] = finish(pingpong(b, 0.15, 0.3, 3, 0.15), rms_db=-23)

    # ---- ghost: the chord dissolves into grain (on) / grain gathers into the chord (off)
    L = 1.3
    t = T(L)
    for name, k in (("ghost-on", ramp(t, 0.1, 1.1)), ("ghost-off", 1 - ramp(t, 0.1, 1.1))):
        b = new(L)
        x = chord_tone([D5 - 5, D5 + 4, D5 + 11], L, 5000, 1.0, 0.004 + 0.02 * k)
        a = np.clip(t / 0.08, 0, 1) * np.clip((L - t) / 0.2, 0, 1)
        place(b, x * (1 - k) * a, 0.0, 0.6, -0.15)
        place(b, np.roll(x * (1 - k) * a, 600), 0.0, 0.6, 0.15)
        g = grain(L, 0.16) * (0.15 + k) * a
        place(b, g, 0.0, 1.0, -0.3)
        place(b, np.roll(g, 2000), 0.0, 1.0, 0.3)
        out[name] = finish(pingpong(b, 0.16, 0.3, 3, 0.18), rms_db=-23)

    # ---- lofi: a warm, low-passed chord with tape wobble (on) / the wobble stops, it brightens away (off)
    L = 1.4
    t = T(L)
    for name, on in (("lofi-on", True), ("lofi-off", False)):
        b = new(L)
        wob = 1 + 0.004 * np.sin(2 * math.pi * 0.9 * t) * (1 if on else 1 - ramp(t, 0, 0.6))
        x = 0
        for m in (D5 - 12, D5 - 5, D5 + 4, D5 + 11):
            x = x + np.sin(2 * math.pi * np.cumsum(hz(m) * wob) / SR)
        cut = 1400 if on else 1400 + 4000 * ramp(t, 0.2, 1.0)
        a = (ramp(t, 0, 0.25) * np.clip((L - t) / 0.4, 0, 1)) if on else (1 - ramp(t, 0.3, 1.3)) * np.clip(t / 0.03, 0, 1)
        y = biquad(x / 4, "lp", cut, 0.7) * a
        place(b, y, 0.0, 0.6, -0.1)
        place(b, np.roll(y, 700), 0.0, 0.6, 0.1)
        place(b, grain(L, 0.07 if on else 0.03), 0.0, 1.0)
        out[name] = finish(pingpong(b, 0.18, 0.3, 2, 0.12), rms_db=-23)

    # ---- recording: two short low pulses (on) / one let go (off)
    def pulse(at, b, g=1.0):
        wide(b, voice(D5 - 12, 0.22, 0.008, 0.06, (3000, 3000), (0.03, 300), 0.006, 1.0), at, 0.5 * g)
        wide(b, voice(D5 - 6, 0.22, 0.008, 0.06, (3000, 3000), (0.03, 300), 0.006, 1.0), at, 0.4 * g, 0.5)
    b = new(0.6)
    pulse(0.0, b)
    pulse(0.14, b)
    out["rec-on"] = finish(b, rms_db=-21, fade=0.03)
    b = new(0.6)
    wide(b, voice(D5 - 6, 0.5, 0.01, 0.16, (2500, 2500), (0.05, 250), 0.006, 0.8), 0.0, 0.5)
    out["rec-off"] = finish(pingpong(b, 0.1, 0.2, 2, 0.1), rms_db=-23)

    # ---- privacy alert (mic / camera / screen in use): one tritone pulse, lighter than critical
    b = new(0.8)
    wide(b, voice(D5 - 6, 0.45, 0.02, None, (500, 4500), (0.15, 400), 0.008, 1.1), 0.0, 0.55)
    wide(b, voice(D5, 0.45, 0.02, None, (500, 4500), (0.15, 400), 0.008, 1.1), 0.005, 0.45, 0.5)
    place(b, corona(D5 + 18, 0.4, 0.04), 0.1, 0.05)
    out["privacy-alert"] = finish(pingpong(b, 0.1, 0.25, 2, 0.12), rms_db=-21)
    return out


STYLES = {"H": ("halo", style_h), "M": ("halo-more", style_h_more), "W": ("welcome", style_welcome),
          "P": ("panels-modes", style_panels_modes)}


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "preview"
    arg = (sys.argv[2] if len(sys.argv) > 2 else "").upper()
    if cmd == "preview":
        for k, (name, fn) in STYLES.items():
            for n, buf in fn().items():
                write(f"{PREVIEW}/{k}-{name}/{n}.wav", buf)
                print(f"{k}-{name}/{n}.wav  {len(buf) / SR:.2f} s")
    elif cmd == "play" and arg in STYLES:
        d = f"{PREVIEW}/{arg}-{STYLES[arg][0]}"
        names = NAMES if arg == "H" else ["welcome", "hover", "hover", "select", "welcome-out"] if arg == "W" \
            else ["focus-on", "focus-off", "game-on", "game-off", "awake-on", "awake-off", "ghost-on",
                  "ghost-off", "lofi-on", "lofi-off", "rec-on", "rec-off", "privacy-alert"] if arg == "P" else ["lock", "unlock", "volume-0", "volume-3", "volume-5", "volume-7", "volume-10",
                                          "device-in", "device-out"]
        for n in names:
            print(n)
            subprocess.run(["pw-play", "--volume", "0.5", f"{d}/{n}.wav"])
            time.sleep(0.15 if n.startswith("volume") else 0.6)
    elif cmd == "build" and arg in STYLES:
        prev = f"{OUT}/previous"
        if not os.path.isdir(prev):
            os.makedirs(prev)
            for n in NAMES + ["break-done", "focus-done"]:
                p = f"{OUT}/{n}.wav"
                if os.path.islink(p):
                    os.symlink(os.readlink(p), f"{prev}/{n}.wav")
                elif os.path.exists(p):
                    shutil.copy2(p, prev)
        for n, buf in STYLES[arg][1]().items():
            p = f"{OUT}/{n}.wav"
            if os.path.islink(p):
                os.unlink(p)       # critical.wav was a link to notify.wav: it gets its own sound now
            write(p, preroll(n, buf))
            print(p)
    else:
        print(__doc__.strip().split("\n\n")[-1])
        sys.exit(1)


if __name__ == "__main__":
    main()

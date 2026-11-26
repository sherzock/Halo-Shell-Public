#!/usr/bin/env python3
"""make-grain.py — bake common/grain-{light,dark}.png (2026-11-24).

Tileable 256 px fractal-ish noise; alpha = clamp(1.4*n - .45) like the mockups' feColorMatrix, so the
grain reads as sparse specks at 20 % opacity. light = white specks (screen on dark), dark = black specks
(multiply on paper). Deterministic (seed 7): rerunning gives the same files.
"""
import os
import numpy as np
from PIL import Image

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "common")
rng = np.random.default_rng(7)
N = 256
acc = np.zeros((N, N))
for k, w in ((1, .55), (2, .3), (4, .15)):
    acc += w * np.kron(rng.random((N // k, N // k)), np.ones((k, k)))
n = (acc - acc.min()) / (acc.max() - acc.min())
a = (np.clip(1.4 * n - 0.45, 0, 1) * 255).astype(np.uint8)
for name, v in (("grain-light.png", 255), ("grain-dark.png", 0)):
    img = np.zeros((N, N, 4), np.uint8)
    img[..., :3] = v
    img[..., 3] = a
    Image.fromarray(img, "RGBA").save(os.path.join(out, name), optimize=True)

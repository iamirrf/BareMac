#!/usr/bin/env python3
"""Builds BareMac's app icon: a gold ring and sparkle on near-black.

    /tmp/icons3d /tmp/icon --size 1024 --samples 3000 --only icon-ring,icon-sparkle
    python3 Scripts/make-icon.py /tmp/icon

The ring and sparkle are path-traced by Scripts/icons3d/render.swift. This puts them into
Resources/AppIcon.icon, which macOS 26 and later light themselves, and draws the flat
Resources/AppIcon.icns for older versions from the same pieces.
"""
import subprocess, sys, tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageFilter

SIZE = 1024
TILE = (100, 100, 924, 924)     # the rounded square inside the .icns canvas
ROOT = Path(__file__).resolve().parent.parent / "Resources"
RNG = np.random.default_rng(3)


def grid(size=SIZE):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    return x / (size - 1), y / (size - 1)


def picture(rgb, alpha=None):
    """Floats in 0...1 to an image. A little noise keeps the dark gradients from banding."""
    rgb = np.clip(rgb * 255 + RNG.uniform(-0.5, 0.5, rgb.shape), 0, 255)
    a = np.full(rgb.shape[:2], 255.0) if alpha is None else np.clip(alpha * 255 + RNG.uniform(-0.5, 0.5, rgb.shape[:2]), 0, 255)
    return Image.fromarray(np.dstack([rgb, a]).round().astype(np.uint8))


def glow():
    """Warm light behind the ring, strongest at the upper left where the studio light is."""
    x, y = grid()
    d = np.hypot(x - 0.44, y - 0.42)
    alpha = 0.30 * np.exp(-((d / 0.27) ** 2)) * np.clip((0.62 - d) / 0.3, 0, 1)
    return picture(np.ones((SIZE, SIZE, 3)) * np.array([0.93, 0.70, 0.45]), alpha)


def squircle(box, n=4.6):
    """The macOS icon outline, drawn at four times the size for a clean edge."""
    k = 4
    x0, y0, x1, y1 = (v * k for v in box)
    y, x = np.mgrid[0:SIZE * k, 0:SIZE * k].astype(np.float32)
    inside = np.abs((x - (x0 + x1) / 2) / ((x1 - x0) / 2)) ** n + np.abs((y - (y0 + y1) / 2) / ((y1 - y0) / 2)) ** n <= 1
    return Image.fromarray((inside * 255).astype(np.uint8)).resize((SIZE, SIZE), Image.LANCZOS)


def flat(ring, sparkle, light):
    x, y = grid()
    t = np.clip(0.25 * x + 0.75 * y, 0, 1)[..., None]
    base = picture(np.array([0.155, 0.132, 0.115]) * (1 - t) + np.array([0.030, 0.025, 0.022]) * t)
    base.alpha_composite(light)
    for part in (ring, sparkle):
        shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        shadow.putalpha(part.split()[3].filter(ImageFilter.GaussianBlur(16)).point(lambda v: int(v * 0.6)))
        base.alpha_composite(ImageChops.offset(shadow, 0, 14))
        base.alpha_composite(part)
    mask = squircle(TILE)
    # A hairline of gold along the upper edge, fading to nothing at the foot.
    inner = squircle(tuple(v + d for v, d in zip(TILE, (3, 3, -3, -3))))
    edge = np.asarray(ImageChops.subtract(mask, inner), np.float32) / 255 * np.clip(1.05 - y * 1.1, 0.10, 1) * 0.75
    base.alpha_composite(picture(np.ones((SIZE, SIZE, 3)) * np.array([0.95, 0.80, 0.60]), edge))
    base.putalpha(mask)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow.putalpha(mask.filter(ImageFilter.GaussianBlur(24)).point(lambda v: int(v * 0.35)))
    canvas.alpha_composite(ImageChops.offset(shadow, 0, 14))
    canvas.alpha_composite(base)
    return canvas


def icns(image, target):
    with tempfile.TemporaryDirectory() as folder:
        iconset = Path(folder) / "AppIcon.iconset"
        iconset.mkdir()
        for points in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                name = f"icon_{points}x{points}{'@2x' if scale == 2 else ''}.png"
                image.resize((points * scale,) * 2, Image.LANCZOS).save(iconset / name)
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", target], check=True)


if __name__ == "__main__":
    source = Path(sys.argv[1])
    ring, sparkle = (Image.open(source / f"icon-{name}.png").convert("RGBA") for name in ("ring", "sparkle"))
    light = glow()
    assets = ROOT / "AppIcon.icon" / "Assets"
    for name, layer in (("ring", ring), ("sparkle", sparkle), ("glow", light)):
        layer.save(assets / f"{name}.png", optimize=True)
    image = flat(ring, sparkle, light)
    icns(image, ROOT / "AppIcon.icns")
    if len(sys.argv) > 2:
        image.save(sys.argv[2])

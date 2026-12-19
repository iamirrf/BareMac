import math, numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 4096            # supersampled canvas
OUT = 1024
k = S / 1024

def squircle_mask(size, box, n=4.6):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (xx - (x0 + w / 2)) / (w / 2)
    ny = (yy - (y0 + h / 2)) / (h / 2)
    v = np.abs(nx) ** n + np.abs(ny) ** n
    # soft edge over ~1.5 px at output scale
    edge = 1.5 * k / (w / 2) * n
    a = np.clip((1 - v) / edge + 0.5, 0, 1)
    return Image.fromarray((a * 255).astype(np.uint8), "L")

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))

def gradient(size, top, bottom, angle_deg=0):
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / size
    ang = math.radians(angle_deg)
    t = np.clip((yy * math.cos(ang) + xx * math.sin(ang)), 0, 1)
    arr = np.zeros((size, size, 4), np.float32)
    for c in range(3):
        arr[..., c] = top[c] + (bottom[c] - top[c]) * t
    arr[..., 3] = 255
    return Image.fromarray(arr.astype(np.uint8), "RGBA")

def ring_layer_old(size, color=(255, 255, 255, 255)):
    """A three-quarter ring (a gauge), open at the top right."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2
    r = 238 * k
    w = 62 * k
    start, end = -10, 260 + 20   # degrees, PIL: 0 = 3 o'clock, clockwise
    bbox = (c - r, c - r, c + r, c + r)
    d.arc(bbox, start=start + 0, end=end, fill=color, width=int(w))
    # round caps
    for a in (start, end):
        rad = math.radians(a)
        cx, cy = c + (r - w / 2) * math.cos(rad), c + (r - w / 2) * math.sin(rad)
        d.ellipse((cx - w / 2, cy - w / 2, cx + w / 2, cy + w / 2), fill=color)
    return img

def ring_layer(size, color=(255, 255, 255, 255), dx=0, dy=0):
    """A three-quarter ring (a gauge), open at the top right, drawn from its
    exact geometry so the caps are perfect half circles."""
    c = size / 2
    cx, cy = c + dx * k, c + dy * k
    r, w = 226 * k, 64 * k
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    X, Y = xx - cx, yy - cy
    dist = np.sqrt(X ** 2 + Y ** 2)
    ang = (np.degrees(np.arctan2(Y, X)) + 360) % 360   # 0 = 3 o'clock, clockwise (y down)
    gap_from, gap_to = 278.0, 359.0                    # opening at the top right
    in_band = np.abs(dist - r) <= w / 2
    in_gap = (ang > gap_from) & (ang < gap_to)
    a = (in_band & ~in_gap).astype(np.float32)
    for g in (gap_from, gap_to):
        px, py = r * math.cos(math.radians(g)), r * math.sin(math.radians(g))
        a = np.maximum(a, ((X - px) ** 2 + (Y - py) ** 2 <= (w / 2) ** 2).astype(np.float32))
    img = Image.new("RGBA", (size, size), color[:3] + (0,))
    img.putalpha(Image.fromarray((a * 255).astype(np.uint8), "L"))
    return img

def sparkle_layer(size, color=(255, 255, 255, 255), dx=0, dy=0):
    """A four-point star with curved sides (an astroid), sitting in the opening."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2
    ang0 = math.radians(318.5)
    cx, cy = c + (dx + 226 * math.cos(ang0)) * k, c + (dy + 226 * math.sin(ang0)) * k
    R = 96 * k
    pts = [(cx + R * math.copysign(abs(math.cos(t)) ** 3, math.cos(t)),
            cy + R * math.copysign(abs(math.sin(t)) ** 3, math.sin(t)))
           for t in np.linspace(0, 2 * math.pi, 720)]
    d.polygon(pts, fill=color)
    return img

def sparkle_layer_old(size, color=(255, 255, 255, 255)):
    """A four-point star sitting in the ring's opening."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2
    cx, cy = c + 168 * k, c - 168 * k
    R, r = 118 * k, 26 * k
    pts = []
    for i in range(8):
        ang = math.radians(-90 + i * 45)
        rad = R if i % 2 == 0 else r
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    # smooth the star by drawing it large and blurring slightly, then thresholding
    d.polygon(pts, fill=color)
    small = (cx - 150 * k, cy + 104 * k)
    R2, r2 = 44 * k, 10 * k
    pts2 = []
    for i in range(8):
        ang = math.radians(-90 + i * 45)
        rad = R2 if i % 2 == 0 else r2
        pts2.append((small[0] + rad * math.cos(ang), small[1] + rad * math.sin(ang)))
    d.polygon(pts2, fill=color)
    return img

def soften(layer, radius):
    a = layer.split()[3].filter(ImageFilter.GaussianBlur(radius))
    a = a.point(lambda v: 255 if v > 128 else int(v * 2) if v > 64 else 0)
    out = Image.new("RGBA", layer.size, layer.getpixel((0, 0))[:3] + (0,))
    solid = Image.new("RGBA", layer.size, (255, 255, 255, 255))
    out = Image.composite(solid, Image.new("RGBA", layer.size, (255, 255, 255, 0)), a)
    return out

# ---- Layers for Icon Composer (macOS renders the real glass) ----
DX, DY = -10, 12     # shift the group so ring and star sit optically centred
ring = ring_layer(S, dx=DX, dy=DY)
spark = sparkle_layer(S, dx=DX, dy=DY)
for name, layer in (("ring", ring), ("sparkle", spark)):
    layer.resize((OUT, OUT), Image.LANCZOS).save(f"{name}.png")

# ---- Flat composite for the .icns fallback and older macOS ----
top, bottom = (98, 182, 255), (30, 58, 206)
bg = gradient(S, top, bottom, angle_deg=18)
box = (100 * k, 100 * k, 924 * k, 924 * k)
mask = squircle_mask(S, box)

canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
# drop shadow under the tile
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sh_mask = mask.filter(ImageFilter.GaussianBlur(28 * k)).point(lambda v: int(v * 0.35))
shadow.putalpha(sh_mask)
canvas.alpha_composite(shadow, (0, int(14 * k)))

tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
tile.paste(bg, (0, 0), mask)
# soft top highlight: a light sheen across the upper third
sheen = gradient(S, (255, 255, 255), (255, 255, 255), 0)
sheen_alpha = Image.fromarray((np.clip(1 - np.mgrid[0:S, 0:S][0] / (S * 0.55), 0, 1) ** 2 * 70).astype(np.uint8), "L")
sheen.putalpha(ImageChops.multiply(sheen_alpha, mask))
tile.alpha_composite(sheen)
# glyph: white with a faint shadow for depth
glyph = Image.alpha_composite(ring, spark)
gshadow = Image.new("RGBA", (S, S), (10, 20, 80, 0))
gshadow.putalpha(glyph.split()[3].filter(ImageFilter.GaussianBlur(18 * k)).point(lambda v: int(v * 0.45)))
tile.alpha_composite(gshadow, (0, int(10 * k)))
glyph_fill = gradient(S, (255, 255, 255), (226, 234, 255), 0)
glyph_fill.putalpha(glyph.split()[3])
tile.alpha_composite(glyph_fill)
# hairline rim
rim = Image.new("RGBA", (S, S), (255, 255, 255, 0))
inner = squircle_mask(S, (box[0] + 3 * k, box[1] + 3 * k, box[2] - 3 * k, box[3] - 3 * k))
rim_alpha = ImageChops.subtract(mask, inner).point(lambda v: int(v * 0.35))
rim.putalpha(rim_alpha)
tile.alpha_composite(rim)

canvas.alpha_composite(tile)
canvas.resize((OUT, OUT), Image.LANCZOS).save("icon_1024.png")
print("ok")

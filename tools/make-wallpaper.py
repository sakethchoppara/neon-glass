#!/usr/bin/env python3
"""Render the default "Neon ring" wallpaper: soot ground, soft teal/moss glows, one glowing lime ring.

Usage: python3 tools/make-wallpaper.py [width] [height] [out.png]
"""
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter

W = int(sys.argv[1]) if len(sys.argv) > 1 else 2560
H = int(sys.argv[2]) if len(sys.argv) > 2 else 1440
OUT = sys.argv[3] if len(sys.argv) > 3 else "wallpapers/neon-ring.png"
NEON = (200, 255, 46)
s = W / 1920  # the design was drawn on a 1920x1080 canvas


def layer(draw_fn, blur=0):
    im = Image.new("RGB", (W, H), (0, 0, 0))
    draw_fn(ImageDraw.Draw(im))
    return im.filter(ImageFilter.GaussianBlur(blur)) if blur else im


def scaled(im, k):
    return Image.eval(im, lambda v: int(v * k))


# soft glows, placed as in the mockup
def glows(d):
    for x, y, w, h, col, a in [(-260, 520, 1100, 760, (14, 58, 52), .7),
                               (900, 720, 1000, 600, (18, 48, 31), .6),
                               (1380, -320, 700, 560, NEON, .10)]:
        d.ellipse([x * s, y * s, (x + w) * s, (y + h) * s], fill=tuple(int(v * a) for v in col))


img = ImageChops.add(Image.new("RGB", (W, H), (10, 10, 10)), layer(glows, 140 * s))

# the ring: a wide blurred bloom, a soft halo and a crisp line
cx, cy, r = 1420 * s, 500 * s, 380 * s
box = [cx - r, cy - r, cx + r, cy + r]
bloom = layer(lambda d: d.ellipse(box, outline=NEON, width=int(14 * s)), 26 * s)
line = layer(lambda d: d.ellipse(box, outline=NEON, width=max(2, int(2.5 * s))))
halo = line.filter(ImageFilter.GaussianBlur(4 * s))

# the bloom adds light; the halo and line take the brighter of themselves and what is under them, so the
# line stays exactly lime (adding them all clipped the red channel and turned the ring yellow)
img = ImageChops.add(img, scaled(bloom, .55))
for part, k in [(halo, .9), (line, 1.0)]:
    img = ImageChops.lighter(img, scaled(part, k))

img.save(OUT, optimize=True)
print(f"wrote {OUT} ({W}x{H})")

#!/usr/bin/env python3
"""Draws the Notchpulse app icon and writes AppIcon.png (1024) and AppIcon.icns.

Design: a dark macOS-style rounded square, a black notch hanging from the top
edge, and one orange pulse line running under it. Run from app/:
    python3 scripts/make-icon.py
"""
from PIL import Image, ImageDraw, ImageFilter
import os, sys

SS = 4                      # supersampling for smooth edges
N = 1024 * SS
OUT = os.path.join(os.path.dirname(__file__), "..", "Resources")

def s(v):
    return int(round(v * SS))

def make():
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))

    # macOS icon grid: 824 pt body centred on a 1024 canvas, corner radius ~185.
    body = (s(100), s(100), s(924), s(924))
    radius = s(186)

    # Soft drop shadow.
    shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((body[0], body[1] + s(14), body[2], body[3] + s(14)), radius, fill=(0, 0, 0, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(s(18)))
    img.alpha_composite(shadow)

    # Body: vertical graphite gradient.
    grad = Image.new("RGBA", (N, N))
    gd = ImageDraw.Draw(grad)
    top, bottom = (44, 44, 50), (16, 16, 19)
    for y in range(body[1], body[3]):
        t = (y - body[1]) / (body[3] - body[1])
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        gd.line([(0, y), (N, y)], fill=c + (255,))
    mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(mask).rounded_rectangle(body, radius, fill=255)
    img.paste(grad, (0, 0), mask)

    d = ImageDraw.Draw(img)
    # Thin inner edge highlight.
    d.rounded_rectangle(body, radius, outline=(255, 255, 255, 16), width=s(2))

    # Notch hanging from the top edge (clipped to the body).
    notch = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    nd = ImageDraw.Draw(notch)
    nw, nh = 330, 150
    x0 = 512 - nw / 2
    nd.rounded_rectangle((s(x0), s(100 - 80), s(x0 + nw), s(100 + nh)), s(58), fill=(0, 0, 0, 255))
    # Small camera dot inside the notch.
    nd.ellipse((s(512 - 13), s(160 - 13), s(512 + 13), s(160 + 13)), fill=(28, 30, 40, 255))
    clipped = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    clipped.paste(notch, (0, 0), Image.composite(notch.split()[3], Image.new("L", (N, N), 0), mask))
    img.alpha_composite(clipped)

    # The pulse: a flat line with one heartbeat spike, in Notchpulse orange.
    y = 600
    pts = [(230, y), (420, y), (468, y - 150), (530, y + 120), (580, y - 40), (610, y), (794, y)]
    d.line([(s(x), s(py)) for x, py in pts], fill=(255, 122, 26, 255), width=s(46), joint="curve")
    for x, py in (pts[0], pts[-1]):
        r = 23
        d.ellipse((s(x - r), s(py - r), s(x + r), s(py + r)), fill=(255, 122, 26, 255))

    return img.resize((1024, 1024), Image.LANCZOS)

def main():
    os.makedirs(OUT, exist_ok=True)
    icon = make()
    png = os.path.join(OUT, "AppIcon.png")
    icon.save(png)
    icon.save(os.path.join(OUT, "AppIcon.icns"),
              sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
    print("wrote", png, "and AppIcon.icns")

if __name__ == "__main__":
    sys.exit(main())

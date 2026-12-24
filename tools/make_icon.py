#!/usr/bin/env python3
"""Draw the project icon: a recipe scroll under a targeting reticle.

Writes art/icon-400.png (400x400 RGBA, the CurseForge avatar size). Standard library only.
Every shape is a signed distance field, so edges are anti-aliased without supersampling.

    py -I -B tools/make_icon.py
"""
import math
import os
import struct
import zlib

SIZE = 400
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "art", "icon-400.png")


def hexc(s):
    return tuple(int(s[i:i + 2], 16) / 255 for i in (1, 3, 5))


# Distance functions: negative inside, positive outside, in pixels.
def d_circle(px, py, cx, cy, r):
    return math.hypot(px - cx, py - cy) - r


def d_ring(px, py, cx, cy, r, width):
    return abs(math.hypot(px - cx, py - cy) - r) - width / 2


def d_box(px, py, x0, y0, x1, y1, radius=0.0):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - radius, (y1 - y0) / 2 - radius
    qx, qy = abs(px - cx) - hx, abs(py - cy) - hy
    outside = math.hypot(max(qx, 0), max(qy, 0))
    return outside + min(max(qx, qy), 0) - radius


def d_segment(px, py, ax, ay, bx, by, width):
    abx, aby = bx - ax, by - ay
    t = ((px - ax) * abx + (py - ay) * aby) / (abx * abx + aby * aby)
    t = max(0.0, min(1.0, t))
    return math.hypot(px - (ax + t * abx), py - (ay + t * aby)) - width / 2


def cover(d):
    return max(0.0, min(1.0, 0.5 - d))


C = 200  # reticle centre
RETICLE_RED = hexc("#e2483b")
OUTLINE = hexc("#0d1119")


def reticle(px, py):
    """Distance to the reticle: outer ring, four ticks and a centre dot."""
    d = d_ring(px, py, C, C, 128, 12)
    for ax, ay, bx, by in ((C, 36, C, 104), (C, 296, C, 364), (36, C, 104, C), (296, C, 364, C)):
        d = min(d, d_segment(px, py, ax, ay, bx, by, 12))
    d = min(d, d_ring(px, py, C, C, 54, 5))
    d = min(d, d_circle(px, py, C, C, 6))
    return d


def pixel(px, py):
    # Background: rounded square with a vertical gradient.
    t = py / SIZE
    top, bottom = hexc("#2c3648"), hexc("#141922")
    col = [top[i] * (1 - t) + bottom[i] * t for i in range(3)]
    alpha = cover(d_box(px, py, 0, 0, SIZE, SIZE, 72))

    def paint(c, a):
        for i in range(3):
            col[i] = col[i] * (1 - a) + c[i] * a

    # Soft shadow under the scroll.
    paint((0, 0, 0), 0.35 * cover(d_box(px, py, 128, 112, 292, 312, 10) / 10))

    # Parchment sheet, a little darker toward its edges.
    sheet = d_box(px, py, 122, 104, 278, 296, 4)
    shade = min(1.0, max(0.0, -sheet / 40))
    paint([a * (1 - shade) + b * shade for a, b in zip(hexc("#d9bf86"), hexc("#f0e0b4"))], cover(sheet))

    # Writing on the sheet.
    for y, x1 in ((142, 252), (166, 236), (190, 256), (214, 226), (238, 250), (262, 214)):
        paint(hexc("#a3865a"), cover(d_segment(px, py, 146, y, x1, y, 6)))

    # Rolled ends: wooden rods with a highlight, and darker knobs.
    for ry in (100, 300):
        rod = d_segment(px, py, 108, ry, 292, ry, 34)
        light = max(0.0, min(1.0, (ry - py + 17) / 34))
        paint([a * (1 - light) + b * light for a, b in zip(hexc("#8d6635"), hexc("#d4a865"))], cover(rod))
        for kx in (100, 300):
            paint(hexc("#5e4222"), cover(d_circle(px, py, kx, ry, 13)))
            paint(hexc("#7f5b30"), cover(d_circle(px, py, kx - 2, ry - 2, 8)))

    # Reticle with a dark outline so it reads over both the sheet and the background.
    r = reticle(px, py)
    paint(OUTLINE, 0.85 * cover(r - 4))
    paint(RETICLE_RED, cover(r))

    return col, alpha


def write_png(path, rows):
    raw = b"".join(b"\x00" + bytes(row) for row in rows)

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def main():
    rows = []
    for y in range(SIZE):
        row = []
        for x in range(SIZE):
            col, a = pixel(x + 0.5, y + 0.5)
            row += [round(c * 255) for c in col] + [round(a * 255)]
        rows.append(row)
    write_png(OUT, rows)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()

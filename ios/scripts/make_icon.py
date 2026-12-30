#!/usr/bin/env python3
"""Generates the ZEROCHILL app icon (1024x1024 PNG) with no external libraries.

The mark is the minimal devil insignia: cyan rounded face, two horns, an X eye,
an angry eye and a toothy mouth on OLED black.
"""
import math
import struct
import sys
import zlib
from pathlib import Path

SIZE = 1024


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def mix(a, b, t):
    t = clamp(t)
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def sd_round_box(px, py, cx, cy, hw, hh, r):
    dx = abs(px - cx) - (hw - r)
    dy = abs(py - cy) - (hh - r)
    outside = math.hypot(max(dx, 0.0), max(dy, 0.0))
    inside = min(max(dx, dy), 0.0)
    return outside + inside - r


def sd_circle(px, py, cx, cy, r):
    return math.hypot(px - cx, py - cy) - r


def sd_segment(px, py, ax, ay, bx, by, r):
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    h = clamp((pax * bax + pay * bay) / (bax * bax + bay * bay))
    return math.hypot(pax - bax * h, pay - bay * h) - r


def sd_triangle(px, py, a, b, c):
    # Signed distance to a triangle (negative inside).
    def edge(p, q):
        ex, ey = q[0] - p[0], q[1] - p[1]
        vx, vy = px - p[0], py - p[1]
        t = clamp((vx * ex + vy * ey) / (ex * ex + ey * ey))
        dx, dy = vx - ex * t, vy - ey * t
        return math.hypot(dx, dy), ex * vy - ey * vx

    d1, s1 = edge(a, b)
    d2, s2 = edge(b, c)
    d3, s3 = edge(c, a)
    inside = (s1 <= 0 and s2 <= 0 and s3 <= 0) or (s1 >= 0 and s2 >= 0 and s3 >= 0)
    d = min(d1, d2, d3)
    return -d if inside else d


def horn_left(x, y):
    # Curved horn built from two triangles and a tip circle.
    t1 = sd_triangle(x, y, (300, 420), (268, 215), (420, 330))
    t2 = sd_triangle(x, y, (268, 215), (352, 250), (420, 330))
    tip = sd_circle(x, y, 268, 218, 16)
    return min(t1, t2, tip)


def horn_right(x, y):
    t1 = sd_triangle(x, y, (724, 420), (756, 215), (604, 330))
    t2 = sd_triangle(x, y, (756, 215), (672, 250), (604, 330))
    tip = sd_circle(x, y, 756, 218, 16)
    return min(t1, t2, tip)


def sample(x, y):
    # Coordinates in 1024 space. Returns (r, g, b) in 0..1.
    glow = clamp(1.0 - math.hypot(x - 512, y - 500) / 760.0)
    bg = mix((0, 0, 0), (3, 18, 28), glow * glow)

    face = sd_round_box(x, y, 512, 560, 268, 244, 182)
    horn = min(horn_left(x, y), horn_right(x, y))
    body = min(face, horn)

    if body > 1.0:
        return bg

    # Face gradient: lighter cyan at the top, deep cyan at the bottom.
    t = clamp((y - 300) / 520.0)
    cyan_top = (64, 206, 255)
    cyan_bot = (8, 146, 208)
    fill = mix(cyan_top, cyan_bot, t)

    ink = (7, 11, 17)
    white = (245, 247, 250)

    # Cut-outs on the face.
    x_eye = min(
        sd_segment(x, y, 338, 500, 428, 592, 24),
        sd_segment(x, y, 428, 500, 338, 592, 24),
    )
    angry_eye = sd_segment(x, y, 606, 520, 716, 566, 27)
    mouth = sd_round_box(x, y, 512, 690, 150, 62, 34)
    cut = min(x_eye, angry_eye, mouth)

    color = fill
    if cut < 0:
        color = ink

    # Teeth: white triangles hanging from the top lip and rising from the bottom lip.
    teeth = 1e9
    for i in range(5):
        tx = 378 + i * 54
        teeth = min(teeth, sd_triangle(x, y, (tx, 628), (tx + 46, 628), (tx + 23, 684)))
    for i in range(4):
        tx = 404 + i * 54
        teeth = min(teeth, sd_triangle(x, y, (tx, 752), (tx + 46, 752), (tx + 23, 700)))
    if teeth < 0 and mouth < 0:
        color = white

    # Soft edge between the mark and the background.
    edge = clamp(1.0 - body)  # 1 inside, 0 at the outline
    if body > -1.5:
        color = mix(bg, color, clamp((1.5 - body) / 1.5))

    # Subtle inner highlight along the top of the face.
    if face < 0 and y < 420 and cut > 0 and horn > 0:
        hi = clamp(1.0 - abs(y - 350) / 90.0) * 0.10
        color = mix(color, (255, 255, 255), hi)
    return color


def build():
    rows = []
    for py in range(SIZE):
        row = bytearray()
        row.append(0)  # PNG filter: none
        for px in range(SIZE):
            r, g, b = sample(px + 0.5, py + 0.5)
            row.append(int(clamp(r / 255.0) * 255 + 0.5))
            row.append(int(clamp(g / 255.0) * 255 + 0.5))
            row.append(int(clamp(b / 255.0) * 255 + 0.5))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(kind, data):
        c = struct.pack(">I", len(data)) + kind + data
        return c + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    return png


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "AppIcon-1024.png")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(build())
    print(f"wrote {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()

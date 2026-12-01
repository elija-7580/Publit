# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Painted backgrounds for the In-App Event images (campaign_art.py): gradients, soft light, depth.

backdrop(scene, size, seed) -> RGB image. Scenes: update, xmas, network, dusk, fireworks, alpine, morning, sunny.
No text, nothing that competes with the phone; the App Store lays its own text over the lower part.
"""
import math, random
from PIL import Image, ImageDraw, ImageFilter, ImageChops

YELLOW = (255, 197, 49)
LINES = [(0, 122, 204), (227, 6, 19), (0, 160, 80), (255, 197, 49), (150, 80, 200)]


def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(size, stops, angle=90):
    """Linear gradient through (pos, colour) stops; angle 90 = top to bottom."""
    W, H = size
    n = 512
    strip = Image.new("RGB", (1, n))
    for y in range(n):
        t = y / (n - 1)
        for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
            if p0 <= t <= p1:
                strip.putpixel((0, y), lerp(c0, c1, (t - p0) / max(1e-6, p1 - p0))); break
    diag = int(math.hypot(W, H)) + 4
    g = strip.resize((diag, diag)).rotate(90 - angle, resample=Image.BICUBIC)
    return g.crop(((diag - W) // 2, (diag - H) // 2, (diag - W) // 2 + W, (diag - H) // 2 + H))


def glow(img, x, y, r, col, strength=1.0):
    """Soft light spot added on top (screen blend)."""
    W, H = img.size
    layer = Image.new("RGB", (W, H), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    c = tuple(int(v * strength) for v in col)
    d.ellipse([x - r, y - r, x + r, y + r], fill=c)
    layer = layer.filter(ImageFilter.GaussianBlur(r * 0.6))
    return ImageChops.screen(img, layer)


def bokeh(img, rnd, n, cols, rmin, rmax, blur, alpha=0.7, area=(0, 0, 1, 1)):
    W, H = img.size
    layer = Image.new("RGB", (W, H), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(n):
        x = rnd.uniform(area[0], area[2]) * W; y = rnd.uniform(area[1], area[3]) * H
        r = rnd.uniform(rmin, rmax); c = rnd.choice(cols)
        k = rnd.uniform(.35, 1) * alpha
        d.ellipse([x - r, y - r, x + r, y + r], fill=tuple(int(v * k) for v in c))
    if blur: layer = layer.filter(ImageFilter.GaussianBlur(blur))
    return ImageChops.screen(img, layer)


def transit_lines(img, rnd, cols, width, alpha, glow_px=0, y0=.15, y1=.85):
    """Metro-map strokes with 45° bends and white stations, optionally glowing (night)."""
    W, H = img.size
    u = min(W, H)
    lines = []
    for i, col in enumerate(cols):
        y = int(H * (y0 + (y1 - y0) * i / max(1, len(cols) - 1))); x = -80
        pts = [(x, y)]
        while x < W + 120:
            x += rnd.randint(int(u * .22), int(u * .45)); pts.append((x, y))
            dy = rnd.choice([-1, 1]) * rnd.randint(int(u * .07), int(u * .16))
            if not (H * .05 < y + dy < H * .95): dy = -dy
            x += abs(dy); y += dy; pts.append((x, y))
        lines.append((col, pts))
    if glow_px:
        layer = Image.new("RGB", (W, H), (0, 0, 0)); d = ImageDraw.Draw(layer)
        for col, pts in lines: d.line(pts, fill=col, width=width * 3, joint="curve")
        img = ImageChops.screen(img, layer.filter(ImageFilter.GaussianBlur(glow_px)))
    over = img.copy(); d = ImageDraw.Draw(over)
    for col, pts in lines:
        d.line(pts, fill=col, width=width, joint="curve")
        for p in pts[2:-1:3]:
            r = int(width * .95)
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=(255, 255, 255), outline=col, width=max(3, width // 3))
    return Image.blend(img, over, alpha)


def mountains(img, rnd, layers):
    W, H = img.size
    for base, col, rough in layers:
        d = ImageDraw.Draw(img)
        pts = [(0, H)]
        x = 0; y = H * base
        while x <= W:
            pts.append((x, y))
            x += rnd.uniform(.05, .12) * W
            y = H * base + rnd.uniform(-rough, rough) * H
        pts += [(W, H)]
        d.polygon(pts, fill=col)
    return img


def snow(img, rnd, n, size, blur_layers=((0, .5), (3, .8), (8, 1.0))):
    for blur, k in blur_layers:
        img = bokeh(img, rnd, n // len(blur_layers), [(255, 255, 255)], size * k * .4, size * k, blur, alpha=.85)
    return img


def vignette(img, k=.35):
    W, H = img.size
    m = Image.new("L", (W, H), 0); d = ImageDraw.Draw(m)
    d.ellipse([-W * .25, -H * .25, W * 1.25, H * 1.25], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(min(W, H) * .25))
    dark = Image.new("RGB", (W, H), (0, 0, 0))
    return Image.composite(img, Image.blend(img, dark, k), m)


def fireworks(img, rnd, n):
    W, H = img.size
    u = min(W, H)
    layer = Image.new("RGB", (W, H), (0, 0, 0)); d = ImageDraw.Draw(layer)
    for _ in range(n):
        cx, cy = rnd.uniform(.05, .95) * W, rnd.uniform(.05, .55) * H
        R = rnd.uniform(.08, .2) * u; col = rnd.choice([YELLOW, (255, 255, 255), (255, 120, 160), (120, 200, 255)])
        for a in range(0, 360, rnd.choice([10, 12, 15])):
            t = math.radians(a + rnd.uniform(-3, 3)); r0 = R * rnd.uniform(.25, .4); r1 = R * rnd.uniform(.85, 1.05)
            d.line([(cx + math.cos(t) * r0, cy + math.sin(t) * r0), (cx + math.cos(t) * r1, cy + math.sin(t) * r1)], fill=col, width=max(2, int(u * .004)))
            e = max(2, int(u * .005)); x, y = cx + math.cos(t) * r1, cy + math.sin(t) * r1
            d.ellipse([x - e, y - e, x + e, y + e], fill=col)
    img = ImageChops.screen(img, layer.filter(ImageFilter.GaussianBlur(u * .012)))
    return ImageChops.screen(img, layer)


def garland(img, rnd):
    W, H = img.size
    u = min(W, H)
    layer = Image.new("RGB", (W, H), (0, 0, 0)); d = ImageDraw.Draw(layer)
    for row, (amp, y0) in enumerate([(.05, .08), (.07, .2)]):
        pts = [(x, H * y0 + math.sin(x / W * math.pi * (2.5 + row) + row) * H * amp) for x in range(-20, W + 40, 8)]
        d.line(pts, fill=(60, 50, 30), width=max(2, int(u * .003)))
        for x, y in pts[::6]:
            r = u * .009; c = rnd.choice([YELLOW, (255, 230, 170), (255, 150, 70)])
            d.ellipse([x - r, y - r, x + r, y + r], fill=c)
    img = ImageChops.screen(img, layer.filter(ImageFilter.GaussianBlur(u * .014)))
    return ImageChops.screen(img, layer)


def backdrop(scene, size, seed):
    W, H = size
    rnd = random.Random(seed)
    u = min(W, H)
    land = W > H
    px, py = (W * .74, H * .45) if land else (W * .5, H * .38)   # where the phone sits: light behind it
    if scene == "update":
        img = gradient(size, [(0, (255, 248, 228)), (1, (255, 222, 150))], 120)
        img = transit_lines(img, rnd, LINES[:4], int(u * .022), .35)
        img = glow(img, px, py, u * .55, (255, 255, 240), .9)
    elif scene == "xmas":
        img = gradient(size, [(0, (10, 40, 30)), (.6, (18, 70, 50)), (1, (8, 28, 22))], 100)
        img = bokeh(img, rnd, 70, [YELLOW, (255, 150, 60), (255, 230, 170), (220, 60, 50)], u * .015, u * .07, u * .025, .8)
        img = bokeh(img, rnd, 40, [YELLOW, (255, 230, 170)], u * .004, u * .012, 2, 1.0)
        img = garland(img, rnd)
        img = glow(img, px, py, u * .45, (255, 190, 90), .45)
        img = vignette(img, .4)
    elif scene == "network":
        img = gradient(size, [(0, (8, 12, 28)), (1, (22, 20, 48))], 110)
        img = transit_lines(img, rnd, LINES, int(u * .014), 1.0, glow_px=int(u * .02))
        img = glow(img, px, py, u * .45, (90, 110, 200), .5)
        img = vignette(img, .35)
    elif scene == "dusk":
        img = gradient(size, [(0, (14, 22, 58)), (.55, (70, 52, 120)), (1, (230, 130, 110))], 90)
        img = glow(img, W * .2, H * .2, u * .12, (255, 250, 230), .9)   # moon
        img = mountains(img, rnd, [(.8, (40, 36, 80), .05), (.88, (24, 22, 54), .03)])
        img = snow(img, rnd, 120, u * .009)
        img = glow(img, px, py, u * .4, (255, 200, 160), .35)
    elif scene == "fireworks":
        img = gradient(size, [(0, (4, 6, 18)), (1, (24, 18, 52))], 90)
        img = fireworks(img, rnd, 7)
        img = bokeh(img, rnd, 60, [YELLOW, (255, 255, 255)], u * .002, u * .006, 0, 1.0)
        img = glow(img, px, py, u * .4, (120, 100, 200), .4)
    elif scene == "alpine":
        img = gradient(size, [(0, (120, 175, 230)), (.6, (200, 225, 245)), (1, (245, 250, 255))], 90)
        img = glow(img, W * .82 if not land else W * .25, H * .14, u * .18, (255, 250, 220), .9)
        img = mountains(img, rnd, [(.62, (175, 195, 220), .10), (.72, (140, 165, 200), .08), (.84, (235, 242, 250), .05)])
        img = snow(img, rnd, 90, u * .007)
    elif scene == "morning":
        img = gradient(size, [(0, (255, 214, 170)), (.5, (255, 236, 214)), (1, (246, 244, 240))], 100)
        img = glow(img, W * .15, H * .2, u * .35, (255, 220, 120), .8)
        img = transit_lines(img, rnd, LINES[:3], int(u * .02), .3, y0=.35, y1=.9)
    else:  # sunny
        img = gradient(size, [(0, (255, 214, 90)), (1, (255, 150, 60))], 130)
        img = transit_lines(img, rnd, [(255, 255, 255)] * 3, int(u * .02), .45)
        img = glow(img, px, py, u * .5, (255, 245, 210), .7)
    return img

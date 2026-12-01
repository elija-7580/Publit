#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""The opening banner of the App Store page: one picture across the first three iPhone screenshots.

usage: banner.py RAW_DIR BEZEL_DIR OUT_DIR      (FONT env as compose.py)
Writes OUT_DIR/<lang>/00a-banner.png, 00b-banner.png, 00c-banner.png (1320x2868 each). The phones and the
yellow line run across the joins, so the three read as one when the page opens.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compose  # noqa: E402

W, H = 1320, 2868
TEXT = {
    "de": ("Eine App für", "Nah- und Fernverkehr", "in ganz Europa.", "Abfahrten, Routen und deine Fahrt live. Ohne Konto, ohne Werbung."),
    "en": ("One app for", "local and long-distance", "transit across Europe.", "Departures, routes and your trip live. No account, no ads."),
}
SHOTS = ["as-01-nearby", "as-03-route", "as-10-overview"]   # falls back to as-04-live if there is no overview


def phone(bezels, raw, lang, name, h):
    p = f"{raw}/iphone/{lang}/{name}.png"
    if not os.path.exists(p): p = f"{raw}/iphone/{lang}/as-04-live.png"
    dev = compose.device(bezels, "iphone", Image.open(p))
    s = h / dev.height
    return dev.resize((int(dev.width * s), int(dev.height * s)), Image.LANCZOS)


def shadowed(c, dev, x, y):
    sh = Image.new("L", c.size, 0)
    sh.paste(dev.getchannel("A").point(lambda v: 120 if v > 128 else 0), (x, y + 40))
    sh = sh.filter(ImageFilter.GaussianBlur(60))
    c.paste(Image.new("RGB", c.size, (0, 0, 0)), (0, 0), sh)
    c.paste(dev, (x, y), dev)


def banner(raw, bezels, lang, out):
    ink, bg = (17, 17, 17), (244, 244, 242)
    c = Image.new("RGB", (3 * W, H), bg)
    d = ImageDraw.Draw(c)
    # The publit line: one rail with stations across all three screenshots.
    y = 2380
    pts = [(-20, 300), (180, 300), (180, y), (3 * W + 20, y)]
    d.line(pts, fill=ink, width=14, joint="curve")
    for x in (180, W + 660, 2 * W + 660):
        d.ellipse([x - 40, y - 40, x + 40, y + 40], fill=(255, 197, 49), outline=ink, width=12)
    g = compose.glyph(90, ink); c.paste(g, (260, 170), g)
    d.text((260 + g.width + 26, 170 + 45), "publit", font=compose.font(72, 700), fill=ink, anchor="lm")
    t1, t2, t3, sub = TEXT[lang]
    f = compose.font(118, 800)
    yy = 420
    for line in compose.wrap(d, " ".join((t1, t2, t3)), f, W - 330):
        d.text((260, yy), line, font=f, fill=ink); yy += 138
    yy += 50
    for line in compose.wrap(d, sub, compose.font(58, 450), W - 360):
        d.text((262, yy), line, font=compose.font(58, 450), fill=(102, 102, 107)); yy += 82
    # Phones: one under the text, one across the first join, one across the second.
    top = yy + 80
    a = phone(bezels, raw, lang, SHOTS[0], H - top - 160)
    shadowed(c, a, (W - a.width) // 2 + 60, top)
    b = phone(bezels, raw, lang, SHOTS[1], 2350)
    shadowed(c, b, W + 160, 330)
    e = phone(bezels, raw, lang, SHOTS[2], 2350)
    shadowed(c, e, 2 * W + 180, 330)
    os.makedirs(f"{out}/{lang}", exist_ok=True)
    for i, k in enumerate("abc"):
        c.crop((i * W, 0, (i + 1) * W, H)).save(f"{out}/{lang}/00{k}-banner.png", optimize=True)
    c.resize((3 * W // 4, H // 4)).save(f"docs/appstore/banner-preview-{lang}.png")


if __name__ == "__main__":
    raw, bezels, out = sys.argv[1:4]
    for lang in ("de", "en"): banner(raw, bezels, lang, out)
    print("ok")

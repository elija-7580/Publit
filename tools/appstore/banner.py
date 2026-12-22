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
    "de": ("Eine App für", "Nah- und Fernverkehr", "in ganz Europa.", "Von der Tram bis zum Fernzug, über Grenzen. Deine Fahrt live. Ohne Konto, ohne Werbung."),
    "en": ("One app for", "local and long-distance", "transit across Europe.", "Tram to train, across borders. Your trip live. No account, no ads."),
}
SHOTS = ["as-10-overview", "as-04-live", "as-05-map"]   # route, live trip, map (marketing strategy 9 Dec 2026: explain first); falls back to as-04-live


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


THEMES = {  # background, ink, subtitle, rail
    "light": ((244, 244, 242), (17, 17, 17), (102, 102, 107), (17, 17, 17)),
    "dark":  ((17, 17, 17), (250, 250, 248), (170, 170, 175), (255, 197, 49)),
    "yellow": ((255, 197, 49), (17, 17, 17), (70, 52, 10), (17, 17, 17)),
}


def panorama(raw, bezels, lang, lines, sub, shots, out, names=("00a-banner", "00b-banner", "00c-banner"),
             theme="light", size=118, preview=None, fit=False, lead=1.17):
    """One picture across three screenshots: headline lines + subtitle on the first, three phones across the joins."""
    bg, ink, grey, rail = THEMES[theme]
    c = Image.new("RGB", (3 * W, H), bg)
    d = ImageDraw.Draw(c)
    # The publit line: one rail with stations across all three screenshots.
    y = 2380
    d.line([(-20, 300), (180, 300), (180, y), (3 * W + 20, y)], fill=rail, width=14, joint="curve")
    for x in (180, W + 660, 2 * W + 660):
        d.ellipse([x - 40, y - 40, x + 40, y + 40], fill=(255, 197, 49) if theme != "yellow" else (255, 255, 255), outline=rail, width=12)
    g = compose.glyph(90, ink); c.paste(g, (260, 170), g)
    d.text((260 + g.width + 26, 170 + 45), "publit", font=compose.font(72, 700), fill=ink, anchor="lm")
    if fit:  # short lines: as large as possible while every line stays on one line
        while size > 110 and any(d.textlength(t, font=compose.font(size, 800, lang)) > W - 330 for t in lines): size -= 4
    f = compose.font(size, 800, lang)
    yy = 420
    for text in lines:
        for line in compose.wrap(d, text, f, W - 330):
            d.text((260, yy), line, font=f, fill=ink); yy += int(size * lead)
    yy += 50
    fs = compose.font(58, 450, lang)
    for line in compose.wrap(d, sub, fs, W - 360):
        d.text((262, yy), line, font=fs, fill=grey); yy += int(58 * max(1.42, lead + 0.2))
    # Phones: one under the text, one across the first join, one across the second.
    top = yy + 80
    # At least 1900 px tall: it may run off the bottom edge, like a phone held up into the picture.
    a = phone(bezels, raw, lang, shots[0], max(H - top - 160, 1900 if fit else 0))
    shadowed(c, a, (W - a.width) // 2 + 60, top)
    b = phone(bezels, raw, lang, shots[1], 2350)
    shadowed(c, b, W + 160, 330)
    e = phone(bezels, raw, lang, shots[2], 2350)
    shadowed(c, e, 2 * W + 180, 330)
    os.makedirs(out, exist_ok=True)
    for i, n in enumerate(names):
        c.crop((i * W, 0, (i + 1) * W, H)).save(f"{out}/{n}.png", optimize=True)
    if preview: c.resize((3 * W // 4, H // 4)).save(preview)


def banner(raw, bezels, lang, out):
    if lang in compose.langs.BANNER:
        head, sub = compose.langs.BANNER[lang]
        return panorama(raw, bezels, lang, [head], sub, SHOTS, f"{out}/{lang}", lead=1.4 if lang == "th" else 1.25)
    t1, t2, t3, sub = TEXT[lang]
    panorama(raw, bezels, lang, [" ".join((t1, t2, t3))], sub, SHOTS, f"{out}/{lang}",
             preview=f"docs/appstore/banner-preview-{lang}.png")


if __name__ == "__main__":
    raw, bezels, out = sys.argv[1:4]
    for lang in ("de", "en", *compose.langs.BANNER):
        if os.path.isdir(f"{raw}/iphone/{lang}"): banner(raw, bezels, lang, out)
    print("ok")

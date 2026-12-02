#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Images for App Store In-App Events and Custom Product Pages (docs/appstore/campaigns/).

usage: campaign_art.py BEZEL_DIR [OUT_DIR]          (FONT env = Noto Sans variable font, as compose.py)

- Events (events.json): per event and language an event card (1920x1080) and an event details
  image (1080x1920). No text in the image: the App Store lays the event name and description over it.
  The lower part stays calm for that overlay; the phone sits in the upper/right part.
- Custom Product Pages (pages.json): iPhone 6.9" screenshots (1320x2868) with the page's own captions,
  built with compose.py, always inside Apple's real device bezel.
"""
import json, math, os, random, shutil, sys
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compose  # noqa: E402
import banner  # noqa: E402
from campaign_backdrops import backdrop  # noqa: E402

CAMP = "docs/appstore/campaigns"
RAW = "docs/appstore/raw/iphone"
LINES = [(0, 102, 179), (227, 6, 19), (0, 150, 64), (255, 197, 49)]  # U-Bahn blue, red, green, publit yellow


def lum(c): return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def mix(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def motif(img, kind, seed):
    """Quiet background: transit lines with 45° bends, or lights / snow / sparkles."""
    W, H = img.size
    bg = img.getpixel((0, 0))
    dark = lum(bg) < 128
    d = ImageDraw.Draw(img)
    rnd = random.Random(seed)
    u = min(W, H)
    if kind == "rails":
        for i, col in enumerate(LINES):
            c = mix(bg, col, 0.55 if dark else 0.35)
            y = int(H * (0.18 + 0.2 * i)); x = -50
            pts = [(x, y)]
            while x < W + 100:
                x += rnd.randint(int(u * .25), int(u * .5)); pts.append((x, y))
                dy = rnd.choice([-1, 1]) * rnd.randint(int(u * .08), int(u * .18)); x += abs(dy); y += dy; pts.append((x, y))
            w = int(u * .035)
            d.line(pts, fill=c, width=w, joint="curve")
            for p in pts[1:-1:2]:
                r = int(w * .9); d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=bg, outline=c, width=max(4, w // 3))
    else:
        n = {"lights": 90, "snow": 140, "sparkle": 70}[kind]
        for _ in range(n):
            x, y = rnd.random() * W, rnd.random() * H * .8
            if kind == "lights":
                r = rnd.randint(int(u * .006), int(u * .014)); c = mix(bg, (255, 197, 49), rnd.uniform(.5, 1))
            elif kind == "snow":
                r = rnd.randint(int(u * .004), int(u * .012)); c = mix(bg, (255, 255, 255) if dark else (120, 150, 175), rnd.uniform(.3, .8))
            else:
                r = rnd.randint(int(u * .003), int(u * .01)); c = mix(bg, rnd.choice([(255, 197, 49), (255, 255, 255)]), rnd.uniform(.5, 1))
            d.ellipse([x - r, y - r, x + r, y + r], fill=c)
        if kind == "lights":  # a garland across the top
            pts = [(x, int(H * .1 + math.sin(x / W * math.pi * 3) * H * .05)) for x in range(-20, W + 40, 20)]
            d.line(pts, fill=mix(bg, (255, 255, 255), .25), width=max(3, int(u * .004)))
            for x, y in pts[::5]:
                r = int(u * .011); d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 197, 49))
    return img


def phone(bezels, shot):
    return compose.device(bezels, "iphone", Image.open(shot))


def place(c, dev, height, cx, top):
    s = height / dev.height
    dev = dev.resize((int(dev.width * s), int(dev.height * s)), Image.LANCZOS)
    fx = int(cx - dev.width / 2)
    W, H = c.size
    sh = Image.new("L", (W, H), 0)
    sh.paste(dev.getchannel("A").point(lambda v: 120 if v > 128 else 0), (fx, top + int(height * .015)))
    sh = sh.filter(ImageFilter.GaussianBlur(int(height * .02)))
    c.paste(Image.new("RGB", (W, H), (0, 0, 0)), (0, 0), sh)
    c.paste(dev, (fx, top), dev)


def event_art(bezels, ev, lang, out):
    shot = f"{RAW}/{lang}/{ev['shot']}.png"
    dev = phone(bezels, shot)
    scene = ev.get("scene", "update")
    # Card 16:9: phone on the right, cut off at the bottom like it is held up; left part free for the title overlay.
    c = backdrop(scene, (1920, 1080), ev["id"])
    place(c, dev, int(1080 * 1.35), 1430, 90)
    c.save(f"{out}/{ev['id']}-{lang}-card.png", optimize=True)
    # Details 9:16: phone in the upper part, the lower part stays calmer for the text overlay.
    c = backdrop(scene, (1080, 1920), ev["id"] + "d")
    place(c, dev, 1500, 540, 110)
    c.save(f"{out}/{ev['id']}-{lang}-details.png", optimize=True)


def page_art(bezels, page, out):
    for lang in ("de", "en"):
        od = f"{out}/{page['id']}/iphone/{lang}"
        shutil.rmtree(od, ignore_errors=True); os.makedirs(od, exist_ok=True)
        hero = page.get("hero")
        if hero:  # the opening picture across the first three screenshots, in the page's own colours
            lines, sub = hero[lang]
            banner.panorama("docs/appstore/raw", bezels, lang, lines, sub, hero["shots"], od,
                            names=("00a-hero", "00b-hero", "00c-hero"), theme=hero.get("theme", "light"), size=170, fit=True)
        for i, (shot, dt, ds, et, es) in enumerate(page["slides"], 1):
            if shot == "europe":
                shutil.copy(f"docs/appstore/mockups/iphone/{lang}/08-europe.png", f"{od}/{i:02d}-europe.png"); continue
            scene = "dark" if shot.endswith("dark") else f"cpp-{page['id']}-{i}"
            compose.CAP[scene] = (dt, ds, et, es)
            compose.compose(bezels, f"{RAW}/{lang}/{shot}.png", scene, lang, "iphone", f"{od}/{i:02d}-{shot[6:]}.png")


if __name__ == "__main__":
    bezels = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else f"{CAMP}/art"
    os.makedirs(f"{out}/events", exist_ok=True)
    for ev in json.load(open(f"{CAMP}/events.json"))["events"]:
        for lang in ("de", "en"):
            event_art(bezels, ev, lang, f"{out}/events")
    for p in json.load(open(f"{CAMP}/pages.json"))["pages"]:
        page_art(bezels, p, f"{out}/pages")
    print("ok")

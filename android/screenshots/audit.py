#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""UI audit: a screenshot of every main screen of the screenshot build, for a check of the whole app
against docs/design/README.md without a device (workflow android-ui-audit.yml).

  python3 audit.py --apk app-x86_64-screenshots.apk --out out --server http://127.0.0.1:8765

Uses the emulator set-up and demo data of capture.py. English runs with the 12-hour clock
("12:59 PM"), German with 24 hours and its long words; both light and dark. Nothing is checked:
a screen that is not reached is just missing (and logged), so one step never hides the rest.
Writes out/audit/<lang>-<theme>-<nn>-<screen>.png and out/audit/log.txt.
"""
import argparse, datetime as dt, json, os, re, sys, time
import xml.etree.ElementTree as ET
from zoneinfo import ZoneInfo

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from capture import Device, adb, http, log, screencap, shell  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
CATALOG = json.load(open(os.path.join(ROOT, "Sources", "Shared", "Localizable.xcstrings"), encoding="utf-8"))["strings"]


def t(key, lang):
    if lang == "en":
        return key
    try:
        return CATALOG[key]["localizations"][lang]["stringUnit"]["value"]
    except KeyError:
        return key


class Walk:
    def __init__(self, dev, out, prefix):
        self.dev, self.out, self.prefix, self.n = dev, out, prefix, 0

    def shot(self, name):
        self.n += 1
        img, png = screencap()
        path = os.path.join(self.out, f"{self.prefix}-{self.n:02d}-{name}.png")
        open(path, "wb").write(png)
        log("shot", os.path.basename(path))

    def nodes(self):
        for _ in range(3):
            shell("uiautomator dump /data/local/tmp/ui.xml", check=False, timeout=30)
            xml = adb("exec-out", "cat", "/data/local/tmp/ui.xml", check=False, timeout=30)
            try:
                return list(ET.fromstring(xml).iter("node"))
            except ET.ParseError:
                time.sleep(1)
        return []

    @staticmethod
    def centre(node):
        a, b, c, d = map(int, re.findall(r"\d+", node.get("bounds", "[0,0][0,0]")))
        return (a + c) // 2, (b + d) // 2, b

    def tap(self, *, text=None, desc=None, pattern=None, below=0, wait=2.0):
        """Taps the first node whose text (or content description) is or matches the given one."""
        for node in self.nodes():
            x, y, top = self.centre(node)
            if top < below:
                continue
            tx, ds = node.get("text", ""), node.get("content-desc", "")
            if (text and tx.strip() == text) or (desc and ds.strip() == desc) or (pattern and re.search(pattern, tx)):
                shell(f"input tap {x} {y}")
                time.sleep(wait)
                return True
        log("not found", text or desc or pattern)
        return False

    def swipe(self, up=True):
        shell("input swipe 672 2200 672 900 400" if up else "input swipe 672 900 672 2200 400")
        time.sleep(1.5)

    def back(self):
        shell("input keyevent 4")
        time.sleep(1.5)


def run(dev, a, cfg, lang, theme, day):
    locale = "en-US" if lang == "en" else "de-AT"
    shell(f"settings put system time_12_24 {'12' if lang == 'en' else '24'}", check=False)
    shell(f"cmd uimode night {'yes' if theme == 'dark' else 'no'}", check=False)
    w = Walk(dev, a.out, f"{lang}-{theme}")

    def fresh(seed_live=False, offset=0):
        http(f"{a.server}/_demo/scene?offset={offset}")
        http(f"{a.server}/_demo/reset")
        dev.fix = (cfg["here"]["lat"], cfg["here"]["lon"])
        dev.reset_app(locale)
        if seed_live:
            dev.seed_live(a.server, cfg["live"])
        time.sleep(3)
        dev.set_clock(day, cfg["clock"])
        dev.demo_mode()

    # Nearby, a stop, a ride from it.
    fresh()
    dev.start({"start": "main"})
    time.sleep(14)
    w.shot("nearby")
    w.swipe(); w.shot("nearby-2")
    w.swipe(); w.shot("nearby-3")
    w.swipe(False); w.swipe(False)
    if w.tap(pattern=r"^(Universität|Siegestor)", below=500, wait=6):
        w.shot("stop")
        w.swipe(); w.shot("stop-2")
        if w.tap(pattern=r"^(U6|U3|Bus|Tram|\d+)$", below=900, wait=6):
            w.shot("ride")
            w.swipe(); w.shot("ride-2")
            w.back()
        w.back()

    # Plan: the form, results, a route.
    w.tap(text=t("Plan", lang), wait=3)
    w.shot("plan-form")
    dev.start({"link": "publit://place?lat=48.3538&lon=11.7861&name=Flughafen%20M%C3%BCnchen"})
    time.sleep(14)
    w.shot("plan-results")
    w.swipe(); w.shot("plan-results-2")
    if w.tap(pattern=r"\d{1,2}:\d{2}( ?[AP]M)?\s*[–-]", below=700, wait=5) or w.tap(pattern=r"\d+ ?min", below=1100, wait=5):
        w.shot("route")
        for i in range(2, 5):
            w.swipe(); w.shot(f"route-{i}")
        w.back()
    w.swipe(False); w.swipe(False)
    if w.tap(text=t("Route options", lang), wait=3):
        w.shot("route-options")
        w.swipe(); w.shot("route-options-2")
        w.back()

    # Tickets, Saved.
    if w.tap(text=t("Tickets", lang), wait=3):
        w.shot("tickets")
        w.swipe(); w.shot("tickets-2")
        w.swipe(False)
        if w.tap(text=t("Add ticket", lang), wait=3) or w.tap(desc=t("Add ticket", lang), wait=3):
            w.shot("ticket-add")
            w.back()
    if w.tap(text=t("Saved", lang), wait=3):
        w.shot("saved")
        w.swipe(); w.shot("saved-2")

    # Settings and every category.
    if w.tap(desc=t("Settings", lang), wait=3) or w.tap(text=t("Settings", lang), wait=3):
        w.shot("settings")
        w.swipe(); w.shot("settings-2")
        w.swipe(False)
        for key in ["General", "Travel preferences", "Offline timetables", "Map", "Notifications", "Data", "Diagnostics", "About"]:
            name = t(key, lang)
            if not w.tap(text=name, below=300, wait=2):
                w.swipe()
                if not w.tap(text=name, below=300, wait=2):
                    continue
            slug = key.lower().replace(" ", "-")
            w.shot(f"settings-{slug}")
            w.swipe(); w.shot(f"settings-{slug}-2")
            w.back()
        w.back()

    # The station map.
    fresh()
    dev.start({"start": "main"})
    time.sleep(10)
    dev.start({"link": "publit://map"})
    time.sleep(12)
    w.shot("map")

    # The live trip: panel down, up.
    fresh(seed_live=True, offset=-18)
    dev.start({"link": f"publit://trip/{cfg['live']['id']}"})
    time.sleep(14)
    w.shot("live")
    w.swipe(); w.shot("live-2")
    w.swipe(); w.shot("live-3")
    w.swipe(); w.shot("live-4")

    # What's new.
    fresh()
    dev.start({"start": "main"})
    time.sleep(8)
    dev.start({"link": "publit://whatsnew"})
    time.sleep(5)
    w.shot("whatsnew")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apk", required=True)
    ap.add_argument("--out", default="out")
    ap.add_argument("--server", default="http://127.0.0.1:8765")
    ap.add_argument("--langs", default="en,de")
    ap.add_argument("--themes", default="light,dark")
    a = ap.parse_args()
    cfg = json.load(open(os.path.join(HERE, "scenes.json"), encoding="utf-8"))
    diag = os.path.join(a.out, "diagnostics"); os.makedirs(diag, exist_ok=True)
    a.out = os.path.join(a.out, "audit"); os.makedirs(a.out, exist_ok=True)
    day = dt.datetime.now(ZoneInfo("Europe/Berlin")).date()
    dev = Device(cfg, diag)
    dev.setup()
    dev.install(a.apk)
    for theme in a.themes.split(","):
        for lang in a.langs.split(","):
            try:
                run(dev, a, cfg, lang, theme, day)
            except Exception as e:  # keep the other passes
                log("FAILED", lang, theme, e)
                try: screencap()[0].save(f"{diag}/{lang}-{theme}-failed.png")
                except Exception: pass
    log("done", len(os.listdir(a.out)), "screenshots")
    return 0


if __name__ == "__main__":
    sys.exit(main())

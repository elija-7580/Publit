#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Checks docs/appstore/campaigns/aso.json without any App Store Connect access.

- name and subtitle at most 30 characters, keywords at most 100 bytes, promo 170, description 4000
- keywords: comma-separated without spaces around commas, no empty entries, no duplicates
- no keyword repeats a word of the name or subtitle (Apple indexes those already, a repeat wastes room)
- de-DE and en-GB share no word: the German and Austrian stores index both, so a shared word is wasted
- en-AU keywords add to en-GB (UK store), es-MX keywords to en-US (US store): no repeats there either
- no trademarked words Apple may reject in keywords (guideline 2.3.7)
Exit code 1 on any problem.
"""
import json, re, sys

PATH = "docs/appstore/campaigns/aso.json"
# Locales that the same storefront indexes together (Germany and Austria: German + English (UK)).
CROSS = [("de-DE", "en-GB")]
# Extra locales a storefront indexes next to its own (UK: en-AU, US: es-MX). Their shown texts copy the main
# locale, so only their keyword field must not repeat a word of the main locale.
CROSS_KEYWORDS = [("en-GB", "en-AU"), ("en-US", "es-MX")]
TRADEMARKS = {"interrail", "eurail", "nightjet", "öbb", "obb", "db", "sbb", "flixbus", "omio", "trainline", "moovit"}


def words(s):
    return {w for w in re.split(r"[\s,:&+/]+", s.lower()) if w}


def check(cfg):
    problems = []
    for loc, t in cfg.items():
        for key, limit in (("name", 30), ("subtitle", 30), ("promo", 170), ("description", 4000)):
            if len(t.get(key, "")) > limit:
                problems.append(f"{loc}: {key} has {len(t[key])} characters, limit {limit}")
        kw = t.get("keywords", "")
        if len(kw.encode()) > 100:
            problems.append(f"{loc}: keywords have {len(kw.encode())} bytes, limit 100")
        entries = kw.split(",")
        if any(e != e.strip() or not e for e in entries):
            problems.append(f"{loc}: keywords need commas without spaces and no empty entries")
        lower = [e.lower() for e in entries]
        if len(set(lower)) != len(lower):
            problems.append(f"{loc}: duplicate keywords {sorted({e for e in lower if lower.count(e) > 1})}")
        repeated = words(kw) & (words(t.get("name", "")) | words(t.get("subtitle", "")))
        if repeated:
            problems.append(f"{loc}: keywords repeat name or subtitle: {sorted(repeated)}")
        brands = words(kw) & TRADEMARKS
        if brands:
            problems.append(f"{loc}: trademarked words in keywords: {sorted(brands)}")
    for a, b in CROSS:
        if a in cfg and b in cfg:
            wa = words(cfg[a]["keywords"]) | words(cfg[a]["name"]) | words(cfg[a]["subtitle"])
            wb = words(cfg[b]["keywords"]) | words(cfg[b]["name"]) | words(cfg[b]["subtitle"])
            shared = (wa & wb) - {"publit"}
            if shared:
                problems.append(f"{a} and {b} share words (both indexed in the same stores): {sorted(shared)}")
    for a, b in CROSS_KEYWORDS:
        if a in cfg and b in cfg:
            wa = words(cfg[a]["keywords"]) | words(cfg[a]["name"]) | words(cfg[a]["subtitle"])
            shared = words(cfg[b]["keywords"]) & wa
            if shared:
                problems.append(f"{b} keywords repeat words of {a} (indexed in the same store): {sorted(shared)}")
    return problems


if __name__ == "__main__":
    cfg = {k: v for k, v in json.load(open(PATH)).items() if not k.startswith("_")}
    problems = check(cfg)
    for p in problems:
        print(p)
    print(f"{len(cfg)} store languages checked, {len(problems)} problems")
    sys.exit(1 if problems else 0)

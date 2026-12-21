#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""areas.json from a review of the licences of all timetables (a CSV file kept outside this repository).

    python3 make_areas.py licences.csv transitous/ > areas.json

`licences.csv` holds a verdict per timetable; only "ja" (open licence, or terms that allow passing the data on) is
taken. Run it again when licences change, look at the difference, commit it.
"""
import csv, json, os, re, sys
from collections import defaultdict

# id: (name as shown in English; the apps name the country themselves), time zone
COUNTRIES = {
    "at": ("Austria", "Europe/Vienna"), "be": ("Belgium", "Europe/Brussels"), "bg": ("Bulgaria", "Europe/Sofia"),
    "ch": ("Switzerland", "Europe/Zurich"), "cy": ("Cyprus", "Asia/Nicosia"), "cz": ("Czechia", "Europe/Prague"),
    "de": ("Germany", "Europe/Berlin"), "dk": ("Denmark", "Europe/Copenhagen"), "ee": ("Estonia", "Europe/Tallinn"),
    "es": ("Spain", "Europe/Madrid"), "fi": ("Finland", "Europe/Helsinki"), "fr": ("France", "Europe/Paris"),
    "gr": ("Greece", "Europe/Athens"), "hr": ("Croatia", "Europe/Zagreb"), "hu": ("Hungary", "Europe/Budapest"),
    "ie": ("Ireland", "Europe/Dublin"), "is": ("Iceland", "Atlantic/Reykjavik"), "it": ("Italy", "Europe/Rome"),
    "lt": ("Lithuania", "Europe/Vilnius"), "lu": ("Luxembourg", "Europe/Luxembourg"), "lv": ("Latvia", "Europe/Riga"),
    "nl": ("Netherlands", "Europe/Amsterdam"), "no": ("Norway", "Europe/Oslo"), "pl": ("Poland", "Europe/Warsaw"),
    "pt": ("Portugal", "Europe/Lisbon"), "ro": ("Romania", "Europe/Bucharest"), "se": ("Sweden", "Europe/Stockholm"),
    "si": ("Slovenia", "Europe/Ljubljana"), "sk": ("Slovakia", "Europe/Bratislava"),
}
# Larger operators are missing because their timetable has no licence (or a non-commercial one): the apps say so.
PARTIAL = {"bg", "es", "fr", "gr", "hr", "hu", "it", "lt", "pl", "pt", "ro", "si", "sk"}


def main(licences, transitous):
    credit = {}
    for f in os.listdir(os.path.join(transitous, "feeds")):
        if f.endswith(".json"):
            for s in json.load(open(os.path.join(transitous, "feeds", f))).get("sources", []):
                text = (s.get("license") or {}).get("attribution-text")
                if text:
                    credit[f"{f[:-5]}/{s['name']}"] = text
    feeds = defaultdict(dict)
    for r in csv.DictReader(open(licences)):
        country = r["region"].split("-")[0]
        if r["spec"] != "gtfs" or r["commercial"] != "ja" or r["source"] == "extras.json" or country not in COUNTRIES:
            continue
        # "…-2026", "…-2027": the yearly file changes its name, the pattern does not.
        name = re.sub(r"-20\d\d$", "-20*", f"{r['region']}_{r['feed']}")
        terms = r["spdx"] or r["licence_url"].split("/")[2] if r["spdx"] or "//" in r["licence_url"] else "open"
        who = credit.get(f"{r['region']}/{r['feed']}") or r["feed"].replace("-", " ").replace("_", " ")
        if country == "at":
            who = "Mobilitätsverbünde Österreich OG, data.mobilitaetsverbuende.at"
        feeds[country].setdefault(name, f"{who} ({terms})" if country != "at" else who)
    areas = [{"id": c, "country": c.upper(), "name": COUNTRIES[c][0], "timezone": COUNTRIES[c][1], "partial": c in PARTIAL,
              "feeds": [{"file": k, "credit": v} for k, v in sorted(feeds[c].items())]} for c in COUNTRIES if feeds[c]]
    print('{"areas": [')
    print(",\n".join(json.dumps({k: v for k, v in a.items() if k != "feeds"}, ensure_ascii=False)[:-1] + ', "feeds": [\n  '
                     + ",\n  ".join(json.dumps(f, ensure_ascii=False) for f in a["feeds"]) + "\n]}" for a in areas))
    print("]}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])

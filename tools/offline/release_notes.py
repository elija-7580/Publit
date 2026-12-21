#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""The text of the GitHub release that holds the offline timetables: who the data is from, under which licence.

    python3 release_notes.py dist/catalog.json > notes.md
"""
import json, sys

areas = json.load(open(sys.argv[1]))["areas"]
print("Timetables for planning without a network in Publit (Settings → Data → Offline timetables). Nothing to install here: "
      "the apps download these files themselves. Built every week by `.github/workflows/offline-timetables.yml` from open "
      "timetable data; format and limits in `docs/offline-timetables.md`.\n")
print("The timetables were converted: calendars, running times and stop names are kept, everything else is left out. "
      "Each file stays under the licences of its sources, named below; files with ODbL sources are offered under the ODbL.\n")
print("| Country | Edition | Valid until | Download | Sources |\n|---|---|---|---|---|")
for a in sorted(areas, key=lambda a: a["name"]):
    sources = "; ".join(a["sources"]).replace("|", "/")
    name = a["name"] + (" (some operators missing)" if a.get("partial") else "")
    print(f"| {name} | {a['built'][:10]} | {a['validUntil']} | {a['bytes'] / 1e6:.1f} MB | {sources} |")

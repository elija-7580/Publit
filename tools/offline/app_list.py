#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""The countries both apps know without asking anyone (the card on Plan), from the published files:

    python3 tools/offline/app_list.py [dist/]        # without a folder: what is online now, about 230 MB

Writes OfflineAreas.json for iOS and Android. Run it when countries were added; sizes may be a few weeks old.

"Which country is this?" is the file with the most departures around a place: the boxes of countries overlap at every
border. Counted per quarter of a degree of latitude and longitude (with whole degrees Luxembourg shared a cell with Metz
and was taken for France, with half ones Maastricht with Liège). Per cell only the countries that matter there are kept:
those with at least a fifth of the departures the largest one has.
"""
import json, os, struct, sys, urllib.request, zlib
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
TARGETS = ["Sources/Models/OfflineAreas.json", "android/app/src/main/assets/OfflineAreas.json"]
URL = "https://github.com/elija-7580/Publit/releases/download/offline-timetables/"
FEWEST = 20         # departures in a cell; fewer say nothing about the country


def read(name):
    if len(sys.argv) > 1:
        return open(os.path.join(sys.argv[1], name), "rb").read()
    return urllib.request.urlopen(URL + name).read()


def departures(packed):
    """Departures per cell ("192,65"), from the search section of a file (docs/offline-timetables.md)."""
    raw = zlib.decompress(packed, -15)
    table = {}
    for i in range(struct.unpack_from("<I", raw, 12)[0]):
        section, offset, size = struct.unpack_from("<III", raw, 16 + 12 * i)
        table[section] = (offset, size // 4)
    column = lambda section, kind: np.frombuffer(raw, kind, table[section][1], table[section][0])
    stop, count = column(81, "<u4"), column(82, "<u4")
    cells = {}
    for row, col, n in zip(*(np.floor(column(s, "<i4")[stop] / 1e6 * 4).astype(int).tolist() for s in (10, 11)), count.tolist()):
        cells[f"{row},{col}"] = cells.get(f"{row},{col}", 0) + n
    return {cell: n for cell, n in sorted(cells.items()) if n >= FEWEST}


areas = sorted(json.loads(read("catalog.json"))["areas"], key=lambda a: a["id"])
most = {}
for a in areas:
    a["near"] = departures(read(a["file"]))
    for cell, n in a["near"].items():
        most[cell] = max(n, most.get(cell, 0))
for a in areas:
    a["near"] = {cell: n for cell, n in a["near"].items() if n * 5 >= most[cell]}
lines = [json.dumps({k: a[k] for k in ("id", "country", "name", "bytes", "near")}, ensure_ascii=False, separators=(",", ":")) for a in areas]
for target in TARGETS:
    with open(os.path.join(ROOT, target), "w") as fh:
        fh.write("[\n" + ",\n".join(lines) + "\n]\n")
print(len(lines), "countries,", sum(map(len, lines)) // 1000, "KB")

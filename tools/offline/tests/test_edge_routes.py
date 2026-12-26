# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

"""Check both production routers and the independent reference against hand-computed UTC answers."""
import argparse
import base64
from datetime import date, datetime
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_packs
from oracle import Network, Query

FIRST, DAYS = date(2027, 3, 22), 14
AREA = dict(id="xx", country="AT", name="Edges", timezone="Europe/Vienna", sources=[])


def fixture(path):
    # B and D straddle 47.5°: 222 m, i.e. 240 s walking. Other pairs require a vehicle.
    stops = {s: (46+i/100, 16.4, "Europe/Vienna") for i, s in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXY")}
    stops.update(B=(47.499, 16.4, "Europe/Vienna"), D=(47.501, 16.4, "Europe/Vienna"),
                 F=(51.08, 1.17, "Europe/London"), G=(50.96, 1.86, "Europe/Paris"))
    trips, times = [], []

    def ride(schedule, service="daily", route="1"):
        key = str(len(trips))
        trips.append(f"{route},{service},{key}\n")
        for seq, token in enumerate(schedule.split()):
            stop, clock = token[0], token[1:]
            flag = int(stop == "V")
            times.append(f"{key},{stop},{seq},{clock}:00,{clock}:00,{flag},{flag}\n")

    ride("A08:00 B08:10")
    ride("B08:11 C08:18")  # misses the two-minute change
    ride("B08:12 C08:20")
    ride("D08:13 E08:18")  # misses the walk
    ride("D08:14 E08:22")
    ride("R09:00 X09:10 R09:20 Y09:30 R09:40")
    ride("U10:00 V10:10 W10:20")
    ride("F08:00 G08:20", route="2")
    ride("H24:05 I25:05")
    ride("H00:10 I00:15")  # overtakes yesterday's slow service
    ride("O00:10 P00:20", "spring")
    ride("T48:30 Q48:45", "first")
    ride("L24:10 M24:20", "last")

    with ZipFile(path, "w") as z:
        z.writestr("agency.txt", "agency_id,agency_name,agency_timezone\n1,Local,Europe/Vienna\n2,Channel,UTC\n")
        z.writestr("stops.txt", "stop_id,stop_name,stop_lat,stop_lon,stop_timezone\n" +
                   "".join(f"{key},{key},{lat},{lon},{zone}\n" for key, (lat, lon, zone) in stops.items()))
        z.writestr("routes.txt", "route_id,agency_id,route_short_name,route_type\n1,1,B,3\n2,2,R,2\n")
        z.writestr("calendar.txt", "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\n"
                   "daily,1,1,1,1,1,1,1,20270322,20270404\n")
        z.writestr("calendar_dates.txt", "service_id,date,exception_type\n"
                   "daily,20270329,2\nspring,20270328,1\nfirst,20270322,1\nlast,20270404,1\n")
        z.writestr("trips.txt", "route_id,service_id,trip_id\n" + "".join(trips))
        z.writestr("stop_times.txt", "trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type,drop_off_type\n"
                   + "".join(times))


# Origin/destination, time asked, arrive-by, optimum, max transfers. UTC, not the machine's time zone.
CASES = [
    ("AC", "03-22 07:00", False, "03-22 07:20", 1),
    ("AC", "03-22 07:20", True, "03-22 07:00", 1),
    ("AC", "03-22 07:00", False, None, 0),
    ("AE", "03-22 07:00", False, "03-22 07:22", 1),
    ("AE", "03-22 07:22", True, "03-22 07:00", 1),
    ("RY", "03-22 08:11", False, "03-22 08:30", 0),
    ("RY", "03-22 08:30", True, "03-22 08:20", 0),
    ("UV", "03-22 09:00", False, None, 0),
    ("VW", "03-22 09:20", True, None, 0),
    ("UW", "03-22 09:00", False, "03-22 09:20", 0),
    ("FG", "03-27 08:00", False, "03-27 08:20", 0),
    ("FG", "03-28 08:20", True, "03-28 08:00", 0),
    ("HI", "03-22 23:00", False, "03-22 23:15", 0),
    ("HI", "03-23 00:05", True, "03-22 23:10", 0),
    ("OP", "03-27 22:20", True, "03-27 22:10", 0),  # March 28 service before civil midnight
    ("AB", "03-29 05:55", False, "03-30 06:10", 0),  # Easter Monday removed
    ("TQ", "03-23 23:25", False, "03-23 23:45", 0),
    ("LM", "04-04 22:09", False, "04-04 22:20", 0),
    ("LM", "04-04 22:11", False, None, 0),
    ("AB", "04-10 06:00", True, None, 0),
]


def epoch(utc):
    return int(datetime.fromisoformat(f"2027-{utc}+00:00").timestamp()) if utc else None


def check(folder, runners):
    source, pack = folder / "test.zip", folder / "test.timetable"
    fixture(source)
    net = Network(FIRST, DAYS, AREA["timezone"])
    net.read(source, "edge")
    net.index()
    feed = build_packs.read_feed(source, "edge", FIRST, DAYS, AREA["timezone"])
    _, sections = build_packs.build(AREA, [feed], FIRST, DAYS)
    pack.write_bytes(build_packs.serialise(sections))

    lines = []
    for pair, when, back, expected, limit in CASES:
        keys = ["edge_" + s for s in pair]
        q = Query(*(net.lookup[key] for key in keys), epoch(when), back, 120, limit)
        found = net.solve(q)
        assert found == epoch(expected), ("oracle", pair, when, expected, found)
        ids = [base64.b64encode(k.encode()).decode() for k in keys]
        lines.append("\t".join([*ids, str(q.epoch), str(int(back)), "120", str(limit)]) + "\n")

    previous = None
    for name in ("swift-router", "kotlin-router"):
        out = subprocess.check_output([runners / name, pack], input="".join(lines), text=True, timeout=60)
        answers = [json.loads(row)["journeys"] for row in out.splitlines()]
        for case, journeys in zip(CASES, answers, strict=True):
            pair, when, back, expected, limit = case
            best = (max((j["departure"] for j in journeys), default=None) if back else
                    min((j["arrival"] for j in journeys), default=None))
            assert best == epoch(expected), (name, case, journeys)
            for j in journeys:
                rides = j["rides"]
                assert 1 <= len(rides) <= limit + 1 and j["departure"] <= j["arrival"]
                assert rides[0]["calls"][0][0] == "edge_" + pair[0] and rides[-1]["calls"][-1][0] == "edge_" + pair[1]
                assert all(r["short"] == ("R" if pair == "FG" else "B") for r in rides)
        assert previous is None or previous == answers, "Swift and Kotlin differ"
        previous = answers
    print(len(CASES), "edge cases passed on GTFS, Swift and Kotlin")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runners", required=True, type=Path)
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder), parser.parse_args().runners.resolve())

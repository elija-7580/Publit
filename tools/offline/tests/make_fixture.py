#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""A small made-up valley as an offline timetable, for the tests of the builder and of both apps' readers:

    python3 tools/offline/tests/make_fixture.py            # checks the builder, compares with the fixtures
    python3 tools/offline/tests/make_fixture.py --write    # writes the fixtures again (after a change of the format)

Bus 1: Almdorf → Mühle → Talstadt Bahnhof, hourly. Train R 5: Talstadt Bahnhof → Bergstadt Hbf, hourly, ten minutes
after the bus. Bus 9 runs all the way without a change, but slower. The night bus leaves at 24:30 (half past midnight).
A second feed repeats the train under other IDs.
"""
import datetime as dt, io, json, os, sys, tempfile, zipfile
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "..")
sys.path.insert(0, os.path.join(HERE, ".."))
import build_packs as b  # noqa: E402

FIRST, DAYS = dt.date(2027, 3, 22), 14          # the clocks go forward on Sunday 28 March 2027
FIXTURES = [os.path.join(ROOT, "Tests", "Fixtures", "offline_mini.timetable"),
            os.path.join(ROOT, "android", "app", "src", "test", "resources", "offline_mini.timetable")]

STOPS = """stop_id,stop_name,stop_lat,stop_lon,parent_station,platform_code
alm,Almdorf Straßenweg,47.0000,11.0000,,
mue,Mühle,47.0200,11.0300,,
tb,Talstadt Bahnhof,47.0400,11.0600,,
S,Talstadt,47.0410,11.0610,,
tz,Talstadt,47.0410,11.0610,S,2
bh,Bergstadt Hbf,47.2000,11.3000,,1
"""


def feed(name, routes, trips, times, stops=STOPS):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as z:
        z.writestr("agency.txt", "agency_id,agency_name,agency_timezone\n1,%s,Europe/Vienna\n" % name)
        z.writestr("stops.txt", stops)
        z.writestr("routes.txt", "route_id,agency_id,route_short_name,route_long_name,route_type,route_color,route_text_color\n" + routes)
        z.writestr("trips.txt", "trip_id,route_id,service_id,trip_headsign,trip_short_name\n" + trips)
        z.writestr("stop_times.txt", "trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type,drop_off_type\n" + times)
        z.writestr("calendar.txt", "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\n"
                                   "wk,1,1,1,1,1,0,0,20270101,20271231\nall,1,1,1,1,1,1,1,20270101,20271231\n")
        z.writestr("calendar_dates.txt", "service_id,date,exception_type\nwk,20270329,2\n")      # Easter Monday
    return data.getvalue()


def clock(minutes):
    return "%02d:%02d:00" % (minutes // 60, minutes % 60)


def feeds():
    trips = times = ""
    for h in range(6, 20):
        t = h * 60
        trips += f"b{h},1,wk,,\n"
        times += "".join(f"b{h},{s},{i},{clock(t + a)},{clock(t + d)},,\n" for i, (s, a, d) in enumerate([("alm", 0, 0), ("mue", 10, 11), ("tb", 20, 20)]))
        trips += f"r{h},5,all,Bergstadt,R {100 + h}\n"
        times += f"r{h},tz,1,{clock(t + 30)},{clock(t + 30)},0,1\nr{h},bh,2,{clock(t + 55)},{clock(t + 55)},1,0\n"
        trips += f"d{h},9,wk,Bergstadt,\n"
        times += f"d{h},alm,1,{clock(t + 5)},{clock(t + 5)},,\nd{h},bh,2,{clock(t + 95)},{clock(t + 95)},,\n"
    trips += "n1,N,all,Nachtbus,\n"
    times += f"n1,alm,1,{clock(1470)},{clock(1470)},,\nn1,tb,2,{clock(1490)},{clock(1490)},,\n"
    valley = feed("Talbus", "1,1,1,,3,,\n5,1,R 5,Talbahn,103,E2002A,FFFFFF\n9,1,9,,3,,\nN,1,N,,3,,\n", trips, times)
    copy_trips = "".join(f"x{h},7,all,Bergstadt,\n" for h in range(6, 20))
    copy_times = "".join(f"x{h},tz,1,{clock(h * 60 + 30)},{clock(h * 60 + 30)},,\nx{h},bh,2,{clock(h * 60 + 55)},{clock(h * 60 + 55)},,\n" for h in range(6, 20))
    return {"at-valley": valley, "at-railway": feed("Bahn", "7,1,R5,,103,,\n", copy_trips, copy_times)}


def make():
    area = dict(id="xx", name="Valley", country="AT", timezone="Europe/Vienna", sources=["Talbus, CC BY 4.0"], partial=True)
    read = []
    with tempfile.TemporaryDirectory() as folder:
        for tag, data in feeds().items():
            path = os.path.join(folder, tag + ".zip")
            with open(path, "wb") as fh:
                fh.write(data)
            read.append(b.read_feed(path, tag, FIRST, DAYS, area["timezone"]))
    meta, sections = b.build(area, read, FIRST, DAYS, built=dt.datetime(2027, 3, 21, 3, tzinfo=dt.timezone.utc))
    return meta, dict(sections), b.serialise(sections)


def check(meta, s):
    assert meta["trips"] == 14 * 3 + 1, "the railway's copies of the train are dropped"
    assert meta["stops"] == 5, "the station itself has no departures"
    assert meta["validUntil"] == "2027-04-04"
    starts, offsets = s[40], s[33]
    assert all((np.diff(starts[a:z]) >= 0).all() for a, z in zip(offsets[:-1], offsets[1:])), "trips of a pattern in order"
    text = bytes(s[2]).decode()
    assert "almdorf strenweg" not in text and "almdorf strassenweg" in text and "muhle" in text, "names are folded for the search"
    assert b.fold("Straßgang Łódź, Ottakringer Straße") == "strassgang lodz ottakringer str"
    bits = np.unpackbits(s[50].reshape(-1, 2), axis=1, bitorder="little")[:, :DAYS]
    weekdays = min(bits.tolist(), key=sum)
    assert weekdays == [1, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 0, 0], "weekdays without Easter Monday"


def check_europe():
    """A train the region calls "C3" and the railway "TER" is one train; of a feed for all of Europe an area only takes
    the trips that call there."""
    stop = "stop_id,stop_name,stop_lat,stop_lon,stop_timezone\n"
    alps = stop + "w,Wien,48.2,16.4,Europe/Vienna\ng,Graz,47.1,15.4,Europe/Vienna\n"
    europe = alps + "p,Praha,50.1,14.4,Europe/Prague\nb,Brno,49.2,16.6,Europe/Prague\n"
    ride = lambda trip, a, z, t: f"{trip},{a},1,{clock(t)},{clock(t)},,\n{trip},{z},2,{clock(t + 150)},{clock(t + 150)},,\n"
    parts = {"region": feed("Region", "1,1,C3,,103,,\n", "a,1,all,,\n", ride("a", "w", "g", 480), alps),
             "railway": feed("Railway", "1,1,TER,,2,,\n", "a,1,all,,\nb,1,all,,\n", ride("a", "w", "g", 480) + ride("b", "w", "g", 540), alps),
             "coaches": feed("Coaches", "1,1,X1,,200,,\n", "a,1,all,,\nb,1,all,,\n", ride("a", "p", "b", 480) + ride("b", "p", "w", 480), europe)}
    area = dict(id="yy", name="Alps", country="AT", timezone="Europe/Vienna", sources=[])
    with tempfile.TemporaryDirectory() as folder:
        read = []
        for tag, data in parts.items():
            path = os.path.join(folder, tag + ".zip")
            with open(path, "wb") as fh:
                fh.write(data)
            read.append(b.read_feed(path, tag, FIRST, DAYS, area["timezone"], area["timezone"] if tag == "coaches" else None))
    meta, _ = b.build(area, read, FIRST, DAYS)
    assert meta["trips"] == 3, "two trains and the coach that comes to Vienna, not the one within Czechia"


def check_catalogue():
    def entry(area, trips, built="2027-03-22", until="2027-06-01"):
        return {"id": area, "trips": trips, "built": built + "T03:00:00Z", "validUntil": until, "format": b.VERSION}
    old = [entry("aa", 100, "2027-03-15"), entry("bb", 100, "2027-03-15"), entry("cc", 100, "2027-03-15"), entry("dd", 100, "2027-01-01", "2027-03-01")]
    entries, warnings = b.catalogue([entry("aa", 90), entry("bb", 10), entry("ee", 5)], old, FIRST)
    assert [(e["id"], e["trips"]) for e in entries] == [("aa", 90), ("bb", 100), ("cc", 100), ("ee", 5)]
    assert len(warnings) == 2, "a shrunken and a missing area; one that has run out simply goes"


if __name__ == "__main__":
    meta, sections, raw = make()
    check(meta, sections)
    check_europe()
    check_catalogue()
    for path in FIXTURES:
        if "--write" in sys.argv:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as fh:
                fh.write(raw)
        elif open(path, "rb").read() != raw:
            sys.exit(f"{path} differs from what the builder writes: run with --write and check both apps' readers")
    print("ok,", len(raw), "bytes,", json.dumps(meta, ensure_ascii=False))

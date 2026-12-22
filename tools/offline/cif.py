#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Great Britain's trains: Network Rail's schedule (JSON, one record per line) → GTFS for build_packs.py.

    python3 cif.py CIF_ALL_FULL_DAILY_toc-full.json.gz stations.csv national-rail.gtfs.zip [--first 2027-01-01] [--days 120]

The schedule: "NWR Schedule" on https://raildata.org.uk (Open Government Licence 3, free account). stations.csv: the
railway stations of NaPTAN, https://naptan.api.dft.gov.uk/v1/access-nodes?dataFormat=csv&atcoAreaCodes=910 (Open
Government Licence 3); the schedule itself has no coordinates.
"""
import argparse, csv, datetime as dt, gzip, io, json, zipfile

OPERATORS = {
    "AW": "Transport for Wales", "CC": "c2c", "CH": "Chiltern Railways", "CS": "Caledonian Sleeper", "EM": "East Midlands Railway",
    "ES": "Eurostar", "GC": "Grand Central", "GN": "Great Northern", "GR": "LNER", "GW": "Great Western Railway", "GX": "Gatwick Express",
    "HT": "Hull Trains", "HX": "Heathrow Express", "IL": "Island Line", "LD": "Lumo", "LE": "Greater Anglia", "LM": "West Midlands Trains",
    "LO": "London Overground", "ME": "Merseyrail", "NT": "Northern", "SE": "Southeastern", "SN": "Southern", "SR": "ScotRail",
    "SW": "South Western Railway", "TL": "Thameslink", "TP": "TransPennine Express", "TW": "Tyne and Wear Metro", "VT": "Avanti West Coast",
    "XC": "CrossCountry", "XR": "Elizabeth line",
}
ELSEWHERE = {"LT"}              # London Underground: comes with the buses' data
LONG_DISTANCE = {"CS", "ES", "GC", "GR", "HT", "LD", "VT", "XC"}
STATUS = {"P": 2, "1": 2, "B": 714, "5": 714, "S": 4, "4": 4}      # train, bus, ship; timetabled and short-term. Freight has others
STRONGEST = "CNOP"              # on one day a cancellation beats a new schedule beats an overlay beats the permanent one


def opened(path):
    with open(path, "rb") as fh:
        packed = fh.read(2) == b"\x1f\x8b"
    return gzip.open(path, "rt", encoding="utf-8") if packed else open(path, encoding="utf-8")


def stations(path):
    """TIPLOC, the railway's own place code → (name, latitude, longitude)."""
    out = {}
    with open(path, encoding="utf-8-sig", newline="") as fh:
        for r in csv.DictReader(fh):
            if r["StopType"] == "RLY" and r["Latitude"] and r["Status"] != "inactive":
                out[r["ATCOCode"][4:]] = (r["CommonName"].removesuffix(" Rail Station"), r["Latitude"], r["Longitude"])
    return out


def runs(schedule, first, days):
    """The packed days a schedule stands for, as numbers from `first`."""
    start = (dt.date.fromisoformat(schedule["schedule_start_date"][:10]) - first).days
    end = (dt.date.fromisoformat(schedule["schedule_end_date"][:10]) - first).days
    week = schedule["schedule_days_runs"]           # Monday first
    return {d for d in range(max(start, 0), min(end, days - 1) + 1) if week[(first.weekday() + d) % 7] == "1"}


def calls(schedule):
    """[(TIPLOC, arrival, departure)] in minutes after midnight, only where the public timetable lets passengers on or off."""
    out, before = [], 0
    for place in schedule["schedule_segment"].get("schedule_location") or []:
        times = []
        for kind in ("public_arrival", "public_departure"):
            value = place.get(kind)
            if value:
                minute = int(value[:2]) * 60 + int(value[2:4])
                while minute < before:          # past midnight
                    minute += 24 * 60
                before = minute
                times.append(minute)
            else:
                times.append(None)
        if times != [None, None]:
            out.append((place["tiploc_code"], *times))
    return out


def convert(source, naptan, target, first, days):
    coordinates, crs, schedules = stations(naptan), {}, {}
    with opened(source) as fh:
        for line in fh:
            if line.startswith('{"TiplocV1"'):
                r = json.loads(line)["TiplocV1"]
                if r.get("crs_code"):
                    crs[r["tiploc_code"]] = r["crs_code"]
            elif line.startswith('{"JsonScheduleV1"'):
                r = json.loads(line)["JsonScheduleV1"]
                if r["transaction_type"] != "Create":
                    continue
                active = runs(r, first, days)
                if not active:
                    continue
                cancelled = r["CIF_stp_indicator"] == "C"
                passenger = not cancelled and r.get("train_status") in STATUS and r.get("atoc_code") not in ELSEWHERE
                # A freight or empty run may still replace a passenger train on a day, so it is kept without calls.
                schedules.setdefault(r["CIF_train_uid"], []).append(
                    (STRONGEST.index(r["CIF_stp_indicator"]), active, r.get("atoc_code"), r.get("train_status"), calls(r) if passenger else [],
                     r.get("schedule_segment", {}).get("signalling_id") or ""))
    # One station can have several places (Clapham Junction, St Pancras): its three-letter code holds them together.
    station, position = {}, {}
    for tiploc, place in coordinates.items():
        code = crs.get(tiploc, tiploc)
        station[tiploc] = code
        position.setdefault(code, place)
    for tiploc, code in crs.items():
        if code in position:
            station.setdefault(tiploc, code)
    services, routes, trips, stop_times, used, unknown = {}, {}, [], [], set(), {}
    for uid, versions in schedules.items():
        taken = set()
        for _, active, operator, status, stops, headcode in sorted(versions, key=lambda v: v[0]):
            active, taken = active - taken, taken | active
            for tiploc, *_ in stops:
                if tiploc not in station:
                    unknown[tiploc] = unknown.get(tiploc, 0) + 1
            stops = [(station[t], a, d) for t, a, d in stops if t in station]
            if not active or len(stops) < 2:
                continue
            service = services.setdefault(frozenset(active), len(services))
            kind = STATUS[status]
            kind = 102 if kind == 2 and operator in LONG_DISTANCE else 106 if kind == 2 else kind
            route = routes.setdefault((operator, kind), len(routes))
            trip = len(trips)
            trips.append((route, service, trip, position[stops[-1][0]][0], headcode))
            for i, (code, arr, dep) in enumerate(stops):
                used.add(code)
                clock = lambda m: f"{m // 60:02}:{m % 60:02}:00"
                stop_times.append((trip, clock(dep if arr is None else arr), clock(arr if dep is None else dep), code, i,
                                   1 if dep is None else 0, 1 if arr is None else 0))
    agencies = sorted({o for o, _ in routes}, key=str)
    name = lambda o: OPERATORS.get(o, "National Rail")
    files = {
        "agency.txt": [("agency_id", "agency_name", "agency_url", "agency_timezone")] + [(o, name(o), "https://www.nationalrail.co.uk", "Europe/London") for o in agencies],
        "stops.txt": [("stop_id", "stop_name", "stop_lat", "stop_lon")] + [(c, *position[c]) for c in sorted(used)],
        "routes.txt": [("route_id", "agency_id", "route_short_name", "route_long_name", "route_type")]
                      + [(i, o, name(o), "Replacement bus" if kind == 714 else "", kind) for (o, kind), i in routes.items()],
        "trips.txt": [("route_id", "service_id", "trip_id", "trip_headsign", "trip_short_name")] + trips,
        "stop_times.txt": [("trip_id", "arrival_time", "departure_time", "stop_id", "stop_sequence", "pickup_type", "drop_off_type")] + stop_times,
        "calendar_dates.txt": [("service_id", "date", "exception_type")]
                              + [(i, (first + dt.timedelta(d)).strftime("%Y%m%d"), 1) for active, i in services.items() for d in sorted(active)],
    }
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
        for file, rows in files.items():
            out = io.StringIO()
            csv.writer(out, lineterminator="\n").writerows(rows)
            z.writestr(file, out.getvalue())
    return len(trips), unknown


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("schedule"), p.add_argument("stations"), p.add_argument("target")
    p.add_argument("--first", type=dt.date.fromisoformat, default=dt.date.today() - dt.timedelta(1))
    p.add_argument("--days", type=int, default=120)
    a = p.parse_args()
    count, unknown = convert(a.schedule, a.stations, a.target, a.first, a.days)
    print(count, "trips; places without a position:", sorted(unknown.items(), key=lambda x: -x[1])[:20])

#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Timetables in the Italian NeTEx profile, level 1 (https://www.cciss.it/nap/mmtis/public/) → GTFS for build_packs.py.

    python3 netex.py IT-IT-TRENITALIA_L1.xml.gz trenitalia.gtfs.zip

Reads what a timetable needs: stops, lines, journeys with their times, and the days they run.
"""
import csv, datetime as dt, gzip, io, sys, zipfile
import xml.etree.ElementTree as ET

NS = "{http://www.netex.org.uk/netex}"
# Name of a line → GTFS route type, first match counts; everything else on rails is a regional train.
TRAINS = [("freccialink", 3), ("freccia", 101), ("italo", 101), ("notte", 105), ("euronight", 105), ("intercity", 102), ("eurocity", 102)]


def text(node, path):
    found = node.find("/".join(NS + p for p in path.split("/")))
    return (found.text or "").strip() if found is not None else ""


def ref(node, path):
    found = node.find("/".join(NS + p for p in path.split("/")))
    return found.get("ref") if found is not None else None


def readable(name):
    """"PORTOGRUARO CAORLE" → "Portogruaro Caorle"; names already in small letters stay."""
    return name.title() if name.isupper() else name


def clock(node, kind):
    """A passing time as GTFS writes it, after midnight as 24:10:00."""
    value = text(node, kind + "Time")
    if not value:
        return ""
    hours, rest = value[:8].split(":", 1)
    return f"{int(hours) + 24 * int(text(node, kind + 'DayOffset') or 0):02}:{rest}"


def days(first, bits):
    start = dt.date.fromisoformat(first[:10])
    return [(start + dt.timedelta(i)).strftime("%Y%m%d") for i, bit in enumerate(bits) if bit == "1"]


def read(source):
    """Everything wanted from the file, in one pass: the nationwide one has 300 MB of text."""
    operators, stops, places, lines, patterns, periods, runs, journeys = {}, {}, {}, {}, {}, {}, {}, []
    opened = gzip.open(source) if open(source, "rb").read(2) == b"\x1f\x8b" else open(source, "rb")
    with opened as fh:
        for _, node in ET.iterparse(fh):
            kind = node.tag.removeprefix(NS)
            if kind == "Operator":
                operators[node.get("id")] = text(node, "Name")
            elif kind == "StopPlace":
                places[node.get("id")] = (text(node, "Name"), text(node, "Centroid/Location/Latitude"), text(node, "Centroid/Location/Longitude"))
            elif kind == "PassengerStopAssignment":
                stops[ref(node, "ScheduledStopPointRef")] = ref(node, "StopPlaceRef")
            elif kind == "Line":
                lines[node.get("id")] = (text(node, "Name"), text(node, "PublicCode"), text(node, "TransportMode"), ref(node, "OperatorRef"))
            elif kind == "ServiceJourneyPattern":
                calls = {p.get("id"): (int(p.get("order")), ref(p, "ScheduledStopPointRef"), text(p, "ForBoarding") != "false", text(p, "ForAlighting") != "false")
                         for p in node.iter(NS + "StopPointInJourneyPattern")}
                patterns[node.get("id")] = (ref(node, "RouteView/LineRef"), calls)
            elif kind == "UicOperatingPeriod":
                periods[node.get("id")] = days(text(node, "FromDate"), text(node, "ValidDayBits"))
            elif kind == "DayTypeAssignment":
                runs.setdefault(ref(node, "DayTypeRef"), []).append(ref(node, "OperatingPeriodRef"))
            elif kind == "ServiceJourney":
                times = [(ref(t, "StopPointInJourneyPatternRef"), clock(t, "Arrival"), clock(t, "Departure")) for t in node.iter(NS + "TimetabledPassingTime")]
                journeys.append((node.get("id"), text(node, "Name"), ref(node, "ServiceJourneyPatternRef"), ref(node, "FlexibleLineView/LineRef"),
                                 [d.get("ref") for d in node.iter(NS + "DayTypeRef")], times))
            else:
                continue
            node.clear()
    return operators, stops, places, lines, patterns, periods, runs, journeys


def convert(source, target):
    operators, stops, places, lines, patterns, periods, runs, journeys = read(source)
    routes, trips, stop_times, dates, used = {}, [], [], [], set()
    for n, (_, name, pattern, line, day_types, times) in enumerate(journeys):
        own_line, calls = patterns[pattern]
        title, code, mode, operator = lines[line or own_line]
        if "_" in code:             # Italo has a line for every train: "9959_#7" and "1063_9959_#7" are train 9959
            title, code, name = operators[operator], "Italo", [part for part in code.split("_") if part.isdigit()][-1]
        route_type = next((t for part, t in TRAINS if part in title.lower()), 106) if mode == "rail" else 3
        route = routes.setdefault((title, code, mode, operator), (len(routes), route_type))[0]
        active = sorted({d for kind in day_types for period in runs.get(kind, []) for d in periods[period]})
        times.sort(key=lambda t: calls[t[0]][0])        # Italo writes them in any order
        timed = [(stops[calls[point][1]], calls[point][2:], arr or dep, dep or arr) for point, arr, dep in times]
        if not active or len(timed) < 2:
            continue
        dates += [(n, d, 1) for d in active]
        trips.append((route, n, n, readable(places[timed[-1][0]][0]), name))
        for i, (place, (on, off), arr, dep) in enumerate(timed):
            used.add(place)
            stop_times.append((n, arr, dep, place, i, 0 if on else 1, 0 if off else 1))
    agency = {o: i for i, o in enumerate(dict.fromkeys(k[3] for k in routes))}
    files = {
        "agency.txt": [("agency_id", "agency_name", "agency_url", "agency_timezone")]
                      + [(i, readable(operators[o]), "https://www.cciss.it/nap/mmtis/public/", "Europe/Rome") for o, i in agency.items()],
        "stops.txt": [("stop_id", "stop_name", "stop_lat", "stop_lon")] + [(p, readable(places[p][0]), *places[p][1:]) for p in sorted(used)],
        "routes.txt": [("route_id", "agency_id", "route_short_name", "route_long_name", "route_type")]
                      + [(i, agency[o], code, title, t) for (title, code, _, o), (i, t) in routes.items()],
        "trips.txt": [("route_id", "service_id", "trip_id", "trip_headsign", "trip_short_name")] + trips,
        "stop_times.txt": [("trip_id", "arrival_time", "departure_time", "stop_id", "stop_sequence", "pickup_type", "drop_off_type")] + stop_times,
        "calendar_dates.txt": [("service_id", "date", "exception_type")] + dates,
    }
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
        for name, rows in files.items():
            out = io.StringIO()
            csv.writer(out, lineterminator="\n").writerows(rows)
            z.writestr(name, out.getvalue())
    return len(trips)


if __name__ == "__main__":
    print(convert(sys.argv[1], sys.argv[2]), "trips")

#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""The readers of formats other than GTFS, each with a tiny made-up file: python3 tools/offline/tests/readers.py"""
import csv, datetime as dt, io, json, os, sys, tempfile, zipfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import cif, netex


def rows(path, name):
    with zipfile.ZipFile(path) as z:
        return list(csv.DictReader(io.StringIO(z.read(name).decode())))


def trips(path):
    """[(operator, number, headsign, days, [(stop, arrival, departure, pickup, drop-off)])]"""
    routes, agencies = {r["route_id"]: r for r in rows(path, "routes.txt")}, {a["agency_id"]: a["agency_name"] for a in rows(path, "agency.txt")}
    names = {s["stop_id"]: s["stop_name"] for s in rows(path, "stops.txt")}
    dates, calls = {}, {}
    for r in rows(path, "calendar_dates.txt"):
        dates.setdefault(r["service_id"], []).append(r["date"][4:])
    for r in rows(path, "stop_times.txt"):
        calls.setdefault(r["trip_id"], []).append((names[r["stop_id"]], r["arrival_time"][:5], r["departure_time"][:5], r["pickup_type"] + r["drop_off_type"]))
    return sorted((agencies[routes[t["route_id"]]["agency_id"]], t["trip_short_name"], t["trip_headsign"], dates[t["service_id"]], calls[t["trip_id"]])
                  for t in rows(path, "trips.txt"))


def check(name, found, wanted):
    if found != wanted:
        raise SystemExit(f"{name}:\n  found  {found}\n  wanted {wanted}")


def schedule(uid, kind, start, end, days, places, status="P", operator="GW"):
    keys = ("tiploc_code", "public_arrival", "public_departure")
    return {"JsonScheduleV1": {"CIF_train_uid": uid, "CIF_stp_indicator": kind, "transaction_type": "Create", "schedule_start_date": start,
                               "schedule_end_date": end, "schedule_days_runs": days, "atoc_code": operator, "train_status": status,
                               "schedule_segment": {"signalling_id": "1A01", "schedule_location": [dict(zip(keys, p)) for p in places]}}}


def test_cif(folder):
    """Weekdays only, one day changed, one cancelled; past midnight; freight, passing points and the Underground stay out."""
    normal = [("PADTON", None, "2330"), ("PASSING", None, None), ("RDNG4AB", "2355", "2357"), ("BRSTLTM", "0045", None)]
    late = [("PADTON", None, "2345"), ("BRSTLTM", "0110", None)]
    records = [
        {"TiplocV1": {"tiploc_code": "RDNGSTN", "crs_code": "RDG"}}, {"TiplocV1": {"tiploc_code": "RDNG4AB", "crs_code": "RDG"}},
        schedule("A1", "P", "2026-12-14", "2027-05-14", "1111100", normal),
        schedule("A1", "O", "2027-01-05", "2027-01-05", "0100000", late),
        schedule("A1", "C", "2027-01-06", "2027-01-06", "0010000", []),
        schedule("F1", "P", "2026-12-14", "2027-05-14", "1111100", normal, status="F"),
        schedule("U1", "P", "2026-12-14", "2027-05-14", "1111100", normal, operator="LT"),
    ]
    source, naptan, target = (os.path.join(folder, n) for n in ("cif.json", "naptan.csv", "cif.zip"))
    with open(source, "w") as fh:
        fh.writelines(json.dumps(r) + "\n" for r in records)
    with open(naptan, "w") as fh:
        fh.write("ATCOCode,CommonName,Latitude,Longitude,StopType,Status\n9100PADTON,London Paddington Rail Station,51.516,-0.176,RLY,active\n"
                 "9100RDNGSTN,Reading Rail Station,51.459,-0.972,RLY,active\n9100BRSTLTM,Bristol Temple Meads Rail Station,51.449,-2.580,RLY,active\n")
    cif.convert(source, naptan, target, dt.date(2027, 1, 2), 7)
    check("cif", trips(target), [
        ("Great Western Railway", "1A01", "Bristol Temple Meads", ["0104", "0107", "0108"],
         [("London Paddington", "23:30", "23:30", "01"), ("Reading", "23:55", "23:57", "00"), ("Bristol Temple Meads", "24:45", "24:45", "10")]),
        ("Great Western Railway", "1A01", "Bristol Temple Meads", ["0105"],
         [("London Paddington", "23:45", "23:45", "01"), ("Bristol Temple Meads", "25:10", "25:10", "10")])])


def test_netex(folder):
    """One train as Italo writes it: a line of its own, calls in any order, past midnight."""
    place = lambda i, name: (f'<StopPlace id="P{i}"><Name>{name}</Name><Centroid><Location><Longitude>9.{i}</Longitude><Latitude>45.{i}</Latitude></Location></Centroid></StopPlace>'
                             f'<PassengerStopAssignment><ScheduledStopPointRef ref="S{i}"/><StopPlaceRef ref="P{i}"/></PassengerStopAssignment>')
    point = lambda i, order: f'<StopPointInJourneyPattern id="J{i}" order="{order}"><ScheduledStopPointRef ref="S{i}"/></StopPointInJourneyPattern>'
    time = lambda i, inner: f'<TimetabledPassingTime><StopPointInJourneyPatternRef ref="J{i}"/>{inner}</TimetabledPassingTime>'
    xml = ('<PublicationDelivery xmlns="http://www.netex.org.uk/netex"><Operator id="O"><Name>Italo</Name></Operator>'
           + place(1, "MILANO CENTRALE") + place(2, "Bologna AV") + place(3, "Roma Termini")
           + '<Line id="L"><Name>1063_9959_#7</Name><TransportMode>rail</TransportMode><PublicCode>1063_9959_#7</PublicCode><OperatorRef ref="O"/></Line>'
           + '<ServiceJourneyPattern id="JP"><RouteView><LineRef ref="L"/></RouteView><pointsInSequence>' + point(3, 3) + point(1, 1) + point(2, 2)
           + '</pointsInSequence></ServiceJourneyPattern><UicOperatingPeriod id="U"><FromDate>2026-12-30T00:00:00</FromDate><ValidDayBits>1011</ValidDayBits></UicOperatingPeriod>'
           + '<DayTypeAssignment><OperatingPeriodRef ref="U"/><DayTypeRef ref="D"/></DayTypeAssignment><ServiceJourney id="V"><Name>MC_</Name>'
           + '<dayTypes><DayTypeRef ref="D"/></dayTypes><ServiceJourneyPatternRef ref="JP"/><passingTimes>'
           + time(3, "<ArrivalTime>00:20:00</ArrivalTime><ArrivalDayOffset>1</ArrivalDayOffset>") + time(1, "<DepartureTime>21:00:00</DepartureTime>")
           + time(2, "<ArrivalTime>22:05:00</ArrivalTime><DepartureTime>22:08:00</DepartureTime>") + "</passingTimes></ServiceJourney></PublicationDelivery>")
    source, target = os.path.join(folder, "it.xml"), os.path.join(folder, "it.zip")
    with open(source, "w") as fh:
        fh.write(xml)
    netex.convert(source, target)
    check("netex", trips(target), [("Italo", "9959", "Roma Termini", ["1230", "0101", "0102"],
                                    [("Milano Centrale", "21:00", "21:00", "00"), ("Bologna AV", "22:05", "22:08", "00"), ("Roma Termini", "24:20", "24:20", "00")])])


with tempfile.TemporaryDirectory() as folder:
    test_cif(folder)
    test_netex(folder)
print("ok")

"""Trenord static GTFS -> the train runs of a service day, keyed for ViaggiaTreno lookups.

Trenord's GTFS (dati.lombardia.it, CC-BY-4.0, imported by Transitous as `Lombardia-Trenord`)
uses RFI station codes as stop_id (`S01700` = Milano Centrale), the same codes ViaggiaTreno
uses. The train number is the part after " - " in trip_short_name ("RE_6 - 2625" -> 2625).
Replacement buses (route_type 3, short names like "2625A") are not in ViaggiaTreno and are skipped.
"""
from __future__ import annotations

import csv
import datetime as dt
import io
import re
import zipfile
from dataclasses import dataclass

TRAIN_NUMBER = re.compile(r" - (\d{1,6})$")
BUS_ROUTE_TYPES = {"3", "700", "714"}
WEEKDAYS = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")


@dataclass(frozen=True)
class StopTime:
    stop_id: str
    stop_sequence: int
    arrival_s: int  # GTFS time in seconds since service-day midnight, may exceed 24 h
    departure_s: int


@dataclass(frozen=True)
class Run:
    trip_id: str
    train_number: str
    service_date: dt.date
    stops: tuple[StopTime, ...]

    @property
    def origin(self) -> str:
        return self.stops[0].stop_id

    @property
    def first_departure_s(self) -> int:
        return self.stops[0].departure_s

    @property
    def last_arrival_s(self) -> int:
        return self.stops[-1].arrival_s


def gtfs_seconds(value: str) -> int:
    h, m, s = (int(x) for x in value.split(":"))
    return h * 3600 + m * 60 + s


def train_number(trip_short_name: str) -> str | None:
    match = TRAIN_NUMBER.search(trip_short_name.strip())
    return match.group(1) if match else None


def _rows(files: dict[str, str], name: str) -> list[dict[str, str]]:
    return list(csv.DictReader(io.StringIO(files.get(name, ""))))


class Timetable:
    """Parsed once per GTFS download; `runs_on(date)` is cheap afterwards."""

    def __init__(self, files: dict[str, str]) -> None:
        routes = {r["route_id"]: r for r in _rows(files, "routes.txt")}
        self._trips: dict[str, tuple[str, str]] = {}  # trip_id -> (service_id, train_number)
        for t in _rows(files, "trips.txt"):
            number = train_number(t.get("trip_short_name", ""))
            if number and routes.get(t["route_id"], {}).get("route_type") not in BUS_ROUTE_TYPES:
                self._trips[t["trip_id"]] = (t["service_id"], number)

        self._added: dict[str, set[str]] = {}
        self._removed: set[tuple[str, str]] = set()
        for c in _rows(files, "calendar_dates.txt"):
            if c["exception_type"] == "1":
                self._added.setdefault(c["date"], set()).add(c["service_id"])
            elif c["exception_type"] == "2":
                self._removed.add((c["service_id"], c["date"]))
        # Trenord ships only calendar_dates.txt today; calendar.txt is honoured if it appears.
        self._weekly = _rows(files, "calendar.txt")

        stops: dict[str, list[StopTime]] = {}
        for r in _rows(files, "stop_times.txt"):
            if r["trip_id"] in self._trips:
                stops.setdefault(r["trip_id"], []).append(StopTime(
                    r["stop_id"], int(r["stop_sequence"]),
                    gtfs_seconds(r["arrival_time"]), gtfs_seconds(r["departure_time"])))
        self._stops = {k: tuple(sorted(v, key=lambda s: s.stop_sequence)) for k, v in stops.items()}

    @classmethod
    def from_zip(cls, data: bytes) -> "Timetable":
        wanted = ("routes.txt", "trips.txt", "calendar_dates.txt", "calendar.txt", "stop_times.txt")
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            names = set(z.namelist())
            return cls({n: z.read(n).decode("utf-8-sig") for n in wanted if n in names})

    def _services_on(self, day: dt.date) -> set[str]:
        key = day.strftime("%Y%m%d")
        active = set(self._added.get(key, set()))
        weekday = WEEKDAYS[day.weekday()]
        for c in self._weekly:
            if c.get(weekday) == "1" and c["start_date"] <= key <= c["end_date"]:
                active.add(c["service_id"])
        return {s for s in active if (s, key) not in self._removed}

    def runs_on(self, day: dt.date) -> list[Run]:
        services = self._services_on(day)
        return [Run(trip_id, number, day, self._stops[trip_id])
                for trip_id, (service_id, number) in self._trips.items()
                if service_id in services and trip_id in self._stops]

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Independent GTFS reference. No imports from the builder and no knowledge of the binary file."""
from array import array
from collections import Counter, defaultdict
import csv
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta
from functools import lru_cache
import io
import math
from typing import NamedTuple
from zipfile import ZipFile
from zoneinfo import ZoneInfo

import numpy as np

from dijkstra import earliest

csv.field_size_limit(8 * 1024**2)


@dataclass(frozen=True)
class Query:
    origin: int
    destination: int
    epoch: int
    back: bool = False
    change: int = 120
    transfers: int = 6


class Stop(NamedTuple):
    key: str
    lat: float
    lon: float
    parent: str
    zone: str


class Trip(NamedTuple):
    service: int
    short: str
    long: str
    name: str
    tag: str
    route: str
    key: str
    rail: bool


def rows(archive, table, columns):
    member = next((p for p in archive.namelist() if not p.startswith('__MACOSX')
                   and p.rsplit('/', 1)[-1].lower() == table + '.txt'), None)
    if member is None:
        return
    with archive.open(member) as f:
        reader = csv.reader(io.TextIOWrapper(f, encoding='utf-8-sig', newline='', errors='replace'))
        header = [s.strip() for s in next(reader, [])]
        fields = [header.index(c) if c in header else -1 for c in columns.split()]
        for row in reader:
            if row:
                yield tuple(row[i].strip() if 0 <= i < len(row) else '' for i in fields)


@lru_cache(maxsize=200000)
def clock(value):
    if not value:
        return -1
    try:
        h, m, s, *_ = [int(x) for x in value.split(':')] + [0]
        if 0 <= h < 596523 and 0 <= m < 60 and 0 <= s < 60:
            return 3600*h + 60*m + s
    except ValueError:
        pass
    return -1


@lru_cache(maxsize=None)
def start(zone, day):
    return int(datetime.combine(day, time(12), ZoneInfo(zone)).timestamp()) - 43200


def distance(a, b):
    return math.hypot(a.lat - b.lat, (a.lon - b.lon)*math.cos(math.radians((a.lat + b.lat)/2))) * 111195


class Network:
    def __init__(self, first, days, timezone):
        self.first, self.days, self.zone = first, days, timezone
        self.dates = [first + timedelta(days=n) for n in range(days)]
        self.exceptions = {}
        self.exception_dates = set()
        self.stops, self.trips, self.services = [], [], []
        self.rules = defaultdict(list)
        self.skipped = Counter()
        self.offset = array('i', [0])
        self.columns = [array('i') for _ in range(4)]
        self.feeds = []

    def calendars(self, z):
        weekdays = 'monday tuesday wednesday thursday friday saturday sunday'
        service, exceptions = defaultdict(set), defaultdict(set)
        dates = {d.strftime('%Y%m%d'): i for i, d in enumerate(self.dates)}
        for sid, begin, end, *week in rows(z, 'calendar', 'service_id start_date end_date ' + weekdays):
            service[sid].update(i for day, i in dates.items()
                                if begin <= day <= end and week[self.dates[i].weekday()] == '1')
        for sid, day, kind in rows(z, 'calendar_dates', 'service_id date exception_type'):
            if day in dates:
                i = dates[day]
                exceptions[sid].add(i)
                self.exception_dates.add(i)
                if kind == '1':
                    service[sid].add(i)
                elif kind == '2':
                    service[sid].discard(i)
        return service, exceptions

    def read(self, path, tag, zone_filter=None):
        with ZipFile(path) as z:
            try:
                self._read(z, tag, zone_filter)
            except csv.Error as error:
                raise ValueError(f'{tag}: {error}') from error
            self.feeds.append(tag)

    def _read(self, z, tag, zone_filter):
        active, exceptions = self.calendars(z)
        if not any(active.values()):
            self.skipped['no service in window'] += 1
            return
        agencies = dict(rows(z, 'agency', 'agency_id agency_timezone'))
        default = next(iter(agencies.values()), self.zone) or self.zone
        routes = {r: (a, s, l, mode == '2' or (mode.isdigit() and 100 <= int(mode) < 200))
                  for r, a, s, l, mode in
                  rows(z, 'routes', 'route_id agency_id route_short_name route_long_name route_type')}
        stops = {}
        for key, lat, lon, parent, tz in rows(z, 'stops', 'stop_id stop_lat stop_lon parent_station stop_timezone'):
            try:
                y, x = float(lat), float(lon)
                if not (-90 <= y <= 90 and -180 <= x <= 180):
                    raise ValueError
            except ValueError:
                self.skipped['invalid coordinates'] += 1
                continue
            if key and key not in stops:
                stops[key] = len(self.stops)
                self.stops.append(Stop(tag+'_'+key, y, x, tag+'_'+parent if parent else '', tz))
        for a, b, kind, seconds, r1, r2, t1, t2 in rows(
                z, 'transfers', 'from_stop_id to_stop_id transfer_type min_transfer_time '
                                'from_route_id to_route_id from_trip_id to_trip_id'):
            if a and b and kind in ('', '0', '1', '2', '3'):
                self.rules[tag+'_'+a, tag+'_'+b].append((r1, r2, t1, t2, -1 if kind == '3' else (int(seconds) if kind == '2' and seconds.isdigit() else 0)))
        templates, ids, services = [], {}, {}
        for key, route, sid, name in rows(z, 'trips', 'trip_id route_id service_id trip_short_name'):
            if not active.get(sid) or route not in routes or key in ids:
                continue
            agency, short, long, rail = routes[route]
            zone = agencies.get(agency) or default
            if (sid, zone) not in services:
                services[sid, zone] = len(self.services)
                if exceptions.get(sid):
                    self.exceptions[len(self.services)] = sorted(exceptions[sid])
                self.services.append({d: start(zone, self.dates[d]) for d in sorted(active[sid])})
            ids[key] = len(templates)
            templates.append(Trip(services[sid, zone], short, long, name, tag, route, key, rail))
        freq = defaultdict(list)
        for key, begin, end, headway, exact in rows(z, 'frequencies', 'trip_id start_time end_time headway_secs exact_times'):
            freq[key]  # Never treat a frequency template itself as a scheduled trip.
            if exact == '1' and headway.isdigit() and int(headway) > 0 and clock(begin) >= 0:
                freq[key].extend(range(clock(begin), clock(end), int(headway)))
            else:
                self.skipped['unscheduled frequency'] += 1

        # Flat numeric buffers keep a national stop_times.txt out of the Python object heap.
        raw = array('i')
        bad = set()
        for key, seq, stop, a, b, pick, drop in rows(
                z, 'stop_times', 'trip_id stop_sequence stop_id arrival_time departure_time pickup_type drop_off_type'):
            if key not in ids or stop not in stops:
                continue
            if not seq.isdecimal() or len(seq) > 10 or int(seq) > 2147483647:
                bad.add(ids[key])
                continue
            raw.extend((ids[key], int(seq), stops[stop], clock(a or b), clock(b or a),
                        int(pick in ('1', '2')) + 2*int(drop in ('1', '2'))))
        if not raw:
            return
        del ids, stops, routes
        calls = np.frombuffer(raw, dtype=np.int32).reshape(-1, 6)
        order = np.lexsort((calls[:, 1], calls[:, 0])).astype(np.int32)
        limits = np.cumsum(np.bincount(calls[:, 0], minlength=len(templates)), dtype=np.int32)
        limits = np.insert(limits, 0, 0)
        # Gather sorted rows a block at a time instead of copying the entire largest feed.
        end = 0
        for i, trip in enumerate(templates):
            lo, hi = int(limits[i]), int(limits[i+1])
            if hi-lo < 2:
                continue
            if hi > end:
                begin, end = lo, max(hi, lo + 250000)
                block = calls[order[begin:end], 1:]
            ordered = block[lo-begin:hi-begin]
            if i in bad or (ordered[1:, 0] == ordered[:-1, 0]).any():
                self.skipped['invalid sequence'] += 1
                continue
            part = ordered[:, 1:].tolist()
            if zone_filter and not any(self.stops[c[0]].zone == zone_filter for c in part):
                continue
            if any(row[1] < 0 for row in part):
                timed = [j for j, row in enumerate(part) if row[1] >= 0]
                if len(timed) < 2:
                    self.skipped['no timed endpoints'] += 1
                    continue
                for a, b in zip(timed, timed[1:]):
                    for j in range(a+1, b):
                        t = ((b-j)*part[a][2] + (j-a)*part[b][1]) // (b-a)
                        part[j][1:] = [t, t, 3]  # no boarding or alighting on an estimated pass
                part = part[timed[0]:timed[-1]+1]
            if any(a < 0 or d < a or (j and a < part[j-1][2]) for j, (_, a, d, _) in enumerate(part)):
                self.skipped['incomplete or nonmonotone trip'] += 1
                continue
            for departure in freq.get(trip.key, (part[0][2],)):
                delta = departure - part[0][2]
                self.trips.append(trip)
                for col, values in enumerate(zip(*part)):
                    if delta and col in (1, 2):
                        values = (v + delta for v in values)
                    self.columns[col].extend(values)
                self.offset.append(self.offset[-1] + len(part))

    def index(self):
        if not self.trips:
            raise ValueError('no independent scheduled trips')
        self.stop, self.arr, self.dep, self.flags = self.columns
        last = [max(service) for service in self.services]
        self.last_service = max(last[t.service] for t in self.trips)
        # A previous service date may still have active vehicles, even for GTFS times >= 72:00.
        # Derive the lookback from the actual calls and agency calendars.
        latest = {}
        for i, trip in enumerate(self.trips):
            v = self.arr[self.offset[i+1] - 1]
            latest[trip.service] = max(v, latest.get(trip.service, v))
        self.last_arrival = max(self.services[s][last[s]] + v for s, v in latest.items())
        self.lookback = max(2, max(self.day(base + v) - day for s, v in latest.items()
                                   for day, base in self.services[s].items()))
        self.lookup = {s.key: i for i, s in enumerate(self.stops)}
        self.by_stop = np.argsort(np.frombuffer(self.stop, dtype=np.int32), kind='stable').astype(np.int32)
        self.begin = np.cumsum(np.bincount(self.stop, minlength=len(self.stops)), dtype=np.int32)
        self.begin = np.insert(self.begin, 0, 0)
        self.owner = np.repeat(np.arange(len(self.trips), dtype=np.int32), np.diff(self.offset))
        self.service = array('i', (t.service for t in self.trips))
        self.grid, self.parents = defaultdict(list), defaultdict(list)
        for i, s in enumerate(self.stops):
            if self.begin[i] == self.begin[i+1]:
                continue
            self.grid[int(s.lat*100), int(s.lon*100)].append(i)
            if s.parent:
                self.parents[s.parent].append(i)

    def day(self, epoch):
        return (datetime.fromtimestamp(epoch, ZoneInfo(self.zone)).date() - self.first).days

    @lru_cache(maxsize=400000)
    def walks(self, i):
        s = self.stops[i]
        y, x = int(s.lat*100), int(s.lon*100)
        width = math.ceil(.45/max(.01, math.cos(math.radians(s.lat))))
        near = set(self.parents.get(s.parent, ()))
        for r in range(y-1, y+2):
            for c in range(x-width, x+width+1):
                near.update(self.grid.get((r, c), ()))
        result = []
        for j in sorted(near - {i}):
            t = self.stops[j]
            metres = distance(s, t)
            if metres <= 500 or (s.parent and s.parent == t.parent and metres < 2000):
                result.append((j, max(60, int(int(metres) * (1.3/1.2)))))
        return result

    @lru_cache(maxsize=200000)
    def changes(self, i, back):
        # Apply unconditional stop/parent rules here. Trip-specific restrictions need an actual
        # pair of vehicle IDs, and are checked separately against every returned chain.
        result = []
        for j, seconds in [(i, 0), *self.walks(i)]:
            if self.rules:
                a, b = (self.stops[j], self.stops[i]) if back else (self.stops[i], self.stops[j])
                rules = []
                for x in {a.key, a.parent} - {''}:
                    for y in {b.key, b.parent} - {''}:
                        for r, s, t, u, limit in self.rules.get((x, y), ()):
                            rules.append(((x == a.key)+(y == b.key), any((r, s, t, u)), limit))
                if rules and not any(specific for _, specific, _ in rules):
                    rank = max(k for k, _, _ in rules)
                    limits = [v for k, _, v in rules if k == rank]
                    if -1 in limits:
                        continue
                    seconds = max(seconds, max(limits))
            result.append((j, seconds))
        return result

    def solve(self, q):
        today = self.day(q.epoch)
        if today < 0 or (today > self.last_service and q.epoch > self.last_arrival):
            return None
        days = range(max(0, today-self.lookback), min(self.days, today+2))
        if not days:
            return None
        # Absolute agency service times, even on a day when noon and midnight have different offsets.
        bases = np.array([[s.get(day, 0) for day in days] for s in self.services], dtype=np.int64)
        answer = earliest(q, self.changes, self.stop, self.arr, self.dep, self.flags, self.offset,
                        self.owner, self.by_stop, self.begin, self.service, bases)
        return None if answer is None else int(answer)

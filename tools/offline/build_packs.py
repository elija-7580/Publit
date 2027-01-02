#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Offline timetables for the apps: GTFS feeds of an area → one compact file the phone plans routes with.

    python3 build_packs.py --area at --out dist/ [--cache gtfs/] [--days 92]
    python3 build_packs.py --catalog dist/ [--previous old/catalog.json]

Which feeds an area uses, and under which licence, stands in areas.json. Only feeds whose licence allows passing the
data on are listed there. The feeds come from Transitous' public copies (https://api.transitous.org/gtfs/), and from the
publisher itself where an entry names a "url" (with "reader": in another format, see netex.py and cif.py).
The file format is described in docs/offline-timetables.md; readers: Sources/Offline/OfflinePack.swift and
android/.../offline/OfflinePack.kt. Needs polars and numpy.
"""
import argparse, datetime as dt, fnmatch, hashlib, html, io, json, os, re, shutil, struct, sys, tempfile, time, unicodedata, urllib.parse
import urllib.request, zipfile, zlib
from collections import Counter
import numpy as np
import polars as pl

BASE = "https://api.transitous.org/gtfs/"
AGENT = os.environ.get("OFFLINE_TIMETABLES_AGENT", "offline-timetable-builder/1.0")   # the workflow names Publit
HERE = os.path.dirname(os.path.abspath(__file__))
MAGIC = b"PUBLITOT"
VERSION = 1
NONE = 0xFFFFFFFF
UNIT = 10                       # seconds per step of a trip's running times
TRANSFER_METRES = 500           # changes between stops on foot, as the crow flies
TRANSFER_NEIGHBOURS = 24
KEEP_SHARE = 0.6                # an edition with fewer trips than this share of the last one is not published
RAILWAY = ["RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL", "SUBURBAN"]
MODES = ["WALK", "TRAM", "SUBWAY", "RAIL", "BUS", "FERRY", "CABLE_CAR", "AERIAL_LIFT", "FUNICULAR", "HIGHSPEED_RAIL",
         "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL", "SUBURBAN", "COACH", "AIRPLANE", "OTHER"]


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, file=sys.stderr, flush=True)


# --- Feeds ------------------------------------------------------------------------------------------------------------

def nfc(s):
    return unicodedata.normalize("NFC", s)


def feed_index():
    """File name → (size, date) of every timetable Transitous offers."""
    req = urllib.request.Request(BASE, headers={"User-Agent": AGENT})
    page = urllib.request.urlopen(req, timeout=60).read().decode("utf-8", "replace")
    found = re.findall(r'href="([^"]+\.gtfs\.zip)">.*?</a>\s+(\S+ \S+)\s+(\d+)', page)
    return {nfc(urllib.parse.unquote(html.unescape(h))): (int(size), date) for h, date, size in found}


def download(name, cache, url=None, needed=True):
    """The timetable `name` from Transitous, or from the publisher's own address."""
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, ("own-" if url else "") + name.replace("/", "_"))
    if os.path.exists(path):
        return path
    for attempt in range(4 if needed else 2):
        try:
            req = urllib.request.Request(url or BASE + urllib.parse.quote(name), headers={"User-Agent": AGENT})
            with urllib.request.urlopen(req, timeout=120) as res, open(path + ".part", "wb") as fh:
                while chunk := res.read(1 << 20):
                    fh.write(chunk)
            os.replace(path + ".part", path)
            return path
        except OSError as e:
            log("retry", name, e)
            time.sleep(5 * (attempt + 1))
    if not needed:              # a small publisher's server that is down must not cost the whole country its timetable
        raise ValueError(f"cannot download {url}")
    raise SystemExit(f"cannot download {name}")


def timetable(src, name, cache, first, days):
    """The GTFS file `name` of an entry in areas.json. "reader": the publisher has another format, translated here;
    "stations": the address of a second file with the places, where the timetable has none."""
    url, reader = src.get("url"), src.get("reader")
    needed = not url or src.get("needed", False)
    if not reader:
        return download(name, cache, url, needed)
    target = os.path.join(cache, "read-" + name.replace("/", "_"))
    if os.path.exists(target):
        return target
    raw = download(name + "." + reader, cache, url, needed)
    try:
        if reader == "netex":
            import netex
            count = netex.convert(raw, target + ".part")
        elif reader == "cif":
            import cif
            count, unknown = cif.convert(raw, download(name + ".stations", cache, src["stations"], needed), target + ".part", first, days)
            log(name, len(unknown), "places without a position:", sorted(unknown.items(), key=lambda x: -x[1])[:20])
        else:
            raise SystemExit(f"{name}: no reader called {reader}")
        if not count:
            raise ValueError("no trips")
    except Exception as e:      # whatever a changed format breaks: write() goes on without this feed, unless it is a large one
        raise (SystemExit if needed else ValueError)(f"{name}: {reader}: {type(e).__name__} {e}") from e
    os.replace(target + ".part", target)
    log(name, count, "trips read from", reader)
    return target


def column_names(head):
    names = [c.strip().strip('"').strip() for c in head.removeprefix(b"\xef\xbb\xbf").decode("utf-8", "replace").strip().split(",")]
    return [c if names.count(c) == 1 else f"{c}#{i}" for i, c in enumerate(names)]


def table(z, name, columns):
    """The wanted columns of one GTFS file as strings (missing ones null), or None when the file is missing."""
    entry = next((n for n in z.namelist() if n.split("/")[-1].lower() == name and not n.startswith("__MACOSX")), None)
    if entry is None or z.getinfo(entry).file_size == 0:
        return None
    raw = z.read(entry)
    if raw.startswith(b"\xef\xbb\xbf"):
        raw = raw[3:]
    names = column_names(raw[:raw.find(b"\n") if b"\n" in raw else len(raw)])
    df = pl.read_csv(io.BytesIO(raw), has_header=False, skip_rows=1, infer_schema=False,
                     encoding="utf8-lossy", truncate_ragged_lines=True, low_memory=False,
                     schema={c: pl.String for c in names})
    df = df.select([(pl.col(c).str.strip_chars() if c in df.columns else pl.lit(None, pl.String)).alias(c) for c in columns])
    return df.with_columns([pl.when(pl.col(c) == "").then(None).otherwise(pl.col(c)).alias(c) for c in columns])


def seconds(col):
    p = pl.col(col).str.split_exact(":", 2)
    f = lambda i: p.struct.field(f"field_{i}").str.strip_chars().cast(pl.Int32, strict=False)
    return f(0) * 3600 + f(1) * 60 + f(2).fill_null(0)


def mode_of(t):
    """GTFS route_type (also the extended ones) → the mode names of the routing API."""
    t = int(t) if t and t.lstrip("-").isdigit() else 3
    basic = {0: "TRAM", 1: "SUBWAY", 2: "RAIL", 3: "BUS", 4: "FERRY", 5: "CABLE_CAR", 6: "AERIAL_LIFT", 7: "FUNICULAR", 11: "BUS", 12: "SUBWAY"}
    if t in basic:
        return basic[t]
    ext = {101: "HIGHSPEED_RAIL", 102: "LONG_DISTANCE", 103: "REGIONAL_RAIL", 105: "NIGHT_RAIL", 106: "REGIONAL_RAIL", 109: "SUBURBAN"}
    if t in ext:
        return ext[t]
    for low, high, m in ((100, 199, "RAIL"), (200, 299, "COACH"), (300, 399, "SUBURBAN"), (400, 699, "SUBWAY"), (700, 899, "BUS"),
                         (900, 999, "TRAM"), (1000, 1099, "FERRY"), (1100, 1199, "AIRPLANE"), (1200, 1299, "FERRY"),
                         (1300, 1399, "AERIAL_LIFT"), (1400, 1499, "FUNICULAR")):
        if low <= t <= high:
            return m
    return "OTHER"


def service_days(z, first, days):
    """Service id → bool array over the packed days."""
    out = {}
    base = [first + dt.timedelta(d) for d in range(days)]
    number = np.array([d.year * 10000 + d.month * 100 + d.day for d in base])
    weekday = np.array([d.weekday() for d in base])
    names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    cal = table(z, "calendar.txt", ["service_id", "start_date", "end_date"] + names)
    if cal is not None:
        for r in cal.iter_rows():
            if not (r[0] and r[1] and r[2] and r[1].isdigit() and r[2].isdigit()):
                continue
            mask = np.array([r[3 + d] == "1" for d in range(7)])
            out[r[0]] = mask[weekday] & (number >= int(r[1])) & (number <= int(r[2]))
    dates = table(z, "calendar_dates.txt", ["service_id", "date", "exception_type"])
    if dates is not None:
        slot = {int(n): i for i, n in enumerate(number)}
        for sid, date, kind in dates.iter_rows():
            i = slot.get(int(date)) if date and date.isdigit() else None
            if sid is None:
                continue
            bits = out.setdefault(sid, np.zeros(days, bool))
            if i is not None:
                bits[i] = kind == "1"
    return out


def last_day(services):
    used = [int(np.flatnonzero(b)[-1]) for b in services.values() if b.any()]
    return max(used) if used else -1


def utc_offset(tz, day):
    from zoneinfo import ZoneInfo
    return int(dt.datetime(day.year, day.month, day.day, 12, tzinfo=ZoneInfo(tz)).utcoffset().total_seconds())


def read_feed(path, tag, first, days, area_tz, only_zone=None):
    """One feed as (stops, routes, trips, times), with times in seconds after the service day began in `area_tz`.
    `only_zone`: of a feed for all of Europe, only the trips that call at a stop in this time zone."""
    z = zipfile.ZipFile(path)
    services = service_days(z, first, days)
    active = [s for s, b in services.items() if b.any()]
    if not active:
        return None
    agency = table(z, "agency.txt", ["agency_id", "agency_name", "agency_timezone"])
    agencies = {r[0] or "": r[1] for r in agency.iter_rows()} if agency is not None else {}
    zones = {r[0] or "": r[2] for r in agency.iter_rows() if r[2]} if agency is not None else {}
    default_zone = next(iter(zones.values()), area_tz) if len(set(zones.values())) <= 1 else None
    routes = table(z, "routes.txt", ["route_id", "agency_id", "route_short_name", "route_long_name", "route_type", "route_color", "route_text_color"])
    only = next(iter(agencies.values())) if len(agencies) == 1 else None
    routes = routes.filter(pl.col("route_id").is_not_null()).unique("route_id", keep="first", maintain_order=True)
    routes = routes.with_columns(
        pl.col("agency_id").map_elements(lambda a: agencies.get(a, only), return_dtype=pl.String, skip_nulls=False).alias("agency"),
        pl.col("agency_id").map_elements(lambda a: zones.get(a or "", default_zone), return_dtype=pl.String, skip_nulls=False).alias("zone"),
        pl.col("route_type").map_elements(mode_of, return_dtype=pl.String, skip_nulls=False).alias("mode"))
    trips = table(z, "trips.txt", ["trip_id", "route_id", "service_id", "trip_headsign", "trip_short_name"])
    trips = trips.filter(pl.col("service_id").is_in(active)).unique("trip_id", keep="first", maintain_order=True)
    trips = trips.join(routes.select("route_id", "mode", "zone"), on="route_id", how="inner", maintain_order="left").with_row_index("t")
    stops = table(z, "stops.txt", ["stop_id", "stop_name", "stop_lat", "stop_lon", "parent_station", "platform_code", "stop_timezone"])
    names = dict(zip(stops["stop_id"], stops["stop_name"]))
    stops = stops.filter(pl.col("stop_id").is_not_null()).unique("stop_id", keep="first", maintain_order=True).with_columns(
        pl.col("stop_lat").cast(pl.Float64, strict=False), pl.col("stop_lon").cast(pl.Float64, strict=False),
        pl.coalesce("stop_name", pl.col("parent_station").replace_strict(names, default=None, return_dtype=pl.String), "stop_id").alias("stop_name")).with_row_index("i")
    st = stop_times(z, trips, stops)
    if only_zone:
        here = st.join(stops.filter(pl.col("stop_timezone") == only_zone).select("i"), on="i", how="semi").select("t").unique()
        st = st.join(here, on="t", how="semi", maintain_order="left")
        trips = trips.join(here, on="t", how="semi", maintain_order="left")
        if not len(trips):
            return None
    if st["arr"].null_count():
        st = fill_gaps(st)
    # Never move a broken timetable's stops forward to make it look like a usable trip.
    previous = pl.col("t") == pl.col("t").shift()
    invalid = st.filter(pl.col("seq").is_null() | (pl.col("arr") > pl.col("dep")) |
                        (previous & ((pl.col("seq") <= pl.col("seq").shift()) | (pl.col("arr") < pl.col("dep").shift()))))
    if len(invalid):
        bad = invalid.select("t").unique()
        log(tag, "WARNING dropping", len(bad), "trips with invalid sequence or backwards times")
        st = st.join(bad, on="t", how="anti", maintain_order="left")
        trips = trips.join(bad, on="t", how="anti", maintain_order="left")
    freq = table(z, "frequencies.txt", ["trip_id", "start_time", "end_time", "headway_secs", "exact_times"])
    if freq is not None and len(freq):
        trips, st = expand_frequencies(trips, st, freq)
    if not len(trips):
        return None
    trips, st, services = local_times(trips, st, services, area_tz, first, days)
    z.close()
    return dict(tag=tag, stops=stops, routes=routes, trips=trips, times=st, services=services)


def stop_times(z, trips, stops):
    """The calls of `trips` as numbers (trip "t", stop "i"), by trip and order. Germany's and Switzerland's file is
    several gigabytes of text: it goes through the disk, piece by piece, and only the numbers wanted are ever in memory."""
    entry = next(n for n in z.namelist() if n.split("/")[-1].lower() == "stop_times.txt" and not n.startswith("__MACOSX"))
    wanted = ["trip_id", "stop_id", "stop_sequence", "arrival_time", "departure_time", "pickup_type", "drop_off_type"]
    with tempfile.TemporaryDirectory() as scratch:
        path = os.path.join(scratch, "stop_times.csv")
        with z.open(entry) as src, open(path, "wb") as fh:
            shutil.copyfileobj(src, fh, 1 << 22)
        with open(path, "rb") as fh:
            names = column_names(fh.readline())
        text = lambda c: pl.col(c).str.strip_chars() if c in names else pl.lit(None, pl.String).alias(c)
        rows = pl.scan_csv(path, has_header=False, skip_rows=1, encoding="utf8-lossy", truncate_ragged_lines=True, low_memory=True,
                           schema={c: pl.String for c in names}).select([text(c) for c in wanted])
        rows = rows.join(trips.lazy().select("trip_id", "t"), on="trip_id", how="inner").join(stops.lazy().select("stop_id", "i"), on="stop_id", how="inner")
        st = rows.select("t", "i", pl.col("stop_sequence").cast(pl.Int32, strict=False).alias("seq"),
                         seconds("arrival_time").alias("arr"), seconds("departure_time").alias("dep"),
                         pl.col("pickup_type").is_in(["1", "2"]).fill_null(False).alias("nopick"),
                         pl.col("drop_off_type").is_in(["1", "2"]).fill_null(False).alias("nodrop")).collect(engine="streaming")
    return st.sort("t", "seq").with_columns(pl.coalesce("arr", "dep").alias("arr"), pl.coalesce("dep", "arr").alias("dep"))


def fill_gaps(st):
    """Keep through rides, but never offer an interpolated call as a scheduled departure or arrival.
    Use the running interval, excluding dwell on both sides. Trim untimed ends, never cross trips."""
    missing = pl.col("arr").is_null()
    known = pl.when(~missing).then(pl.col("pos")).otherwise(None)
    bounds = st.with_columns(pl.int_range(pl.len(), dtype=pl.Int64).alias("pos")).with_columns(
        known.forward_fill().over("t").alias("lo"), known.backward_fill().over("t").alias("hi"),
        pl.col("dep").forward_fill().over("t").alias("before"), pl.col("arr").backward_fill().over("t").alias("after"))
    bounds = bounds.drop_nulls(["lo", "hi"])
    elapsed = (pl.col("after") - pl.col("before")) * (pl.col("pos") - pl.col("lo"))
    estimate = (pl.col("before") + elapsed // (pl.col("hi") - pl.col("lo")).clip(lower_bound=1)).cast(pl.Int32)
    return bounds.with_columns(pl.col("arr", "dep").fill_null(estimate),
                               pl.col("nopick", "nodrop") | missing).select(st.columns)


def local_times(trips, st, services, area_tz, first, days):
    """Match agency noon minus twelve hours to the pack's noon minus twelve hours, per service date.
    When offsets change relative to one another, a trip gets disjoint calendars, one per shift (v1)."""
    shifts = {}
    for zone in trips["zone"].unique():
        if not zone:
            raise ValueError("ambiguous agency time zone")
        try:
            dates = [first + dt.timedelta(i) for i in range(days)]
            offsets = np.array([utc_offset(area_tz, d) - utc_offset(zone, d) for d in dates]) if zone != area_tz else np.zeros(days, int)
        except KeyError as e:
            raise ValueError(f"unknown agency time zone {zone}") from e
        shifts[zone] = {int(k): offsets == k for k in np.unique(offsets)}

    # Most feeds need no split, so avoid joining large stop_times tables.
    uniform = set().union(*shifts.values())
    if len(uniform) == 1:
        offset = uniform.pop()
        if offset:
            st = st.with_columns(pl.col("arr", "dep") + offset)
        return trips, st, services

    masks, rows = {}, []
    for sid, zone in trips.select("service_id", "zone").unique(maintain_order=True).iter_rows():
        for offset, dates in shifts[zone].items():
            active = dates & services[sid]
            if active.any():
                key = str(len(masks))
                masks[key] = active
                rows.append((sid, zone, offset, key))
    split = pl.DataFrame(rows, schema={"service_id": pl.String, "zone": pl.String, "offset": pl.Int32, "key": pl.String}, orient="row")
    copies = trips.join(split, on=["service_id", "zone"]).sort("t", "offset").with_row_index("new")
    st = st.join(copies.select("t", "new", "offset"), on="t").with_columns(
        pl.col("new").alias("t"), pl.col("arr", "dep") + pl.col("offset")).select(st.columns).sort("t", "seq")
    trips = copies.with_columns(pl.col("new").alias("t"), pl.col("key").alias("service_id")).select(trips.columns)
    return trips, st, masks


def expand_frequencies(trips, st, freq):
    """Only exact_times=1 specifies departures. The template itself is never a scheduled trip."""
    templates = freq.join(trips.select("trip_id", "t"), on="trip_id", how="inner")
    if not len(templates):
        return trips, st
    pattern = templates["t"].unique()
    ordinary = trips.filter(~pl.col("t").is_in(pattern.implode()))
    regular = st.filter(~pl.col("t").is_in(pattern.implode()))
    f = templates.filter(pl.col("exact_times") == "1").with_columns(
        seconds("start_time").alias("a"), seconds("end_time").alias("b"),
        pl.col("headway_secs").cast(pl.Int32, strict=False).alias("h")).drop_nulls(["a", "b", "h"]).filter(
            (pl.col("h") > 0) & (pl.col("a") < pl.col("b")))
    if len(f) < len(templates):
        log("WARNING omitting", len(templates) - len(f), "inexact or invalid frequency windows")
    if not len(f):
        return ordinary, regular
    starts = f.select("t", pl.int_ranges("a", "b", pl.col("h")).alias("start")).explode("start").drop_nulls()
    starts = starts.with_columns((pl.int_range(pl.len(), dtype=pl.UInt32) + trips["t"].max() + 1).cast(pl.UInt32).alias("new"))
    first = st.group_by("t").agg(pl.col("dep").first().alias("d0"))
    more = starts.join(first, on="t").join(st, on="t").with_columns(
        (pl.col("arr") - pl.col("d0") + pl.col("start")).cast(pl.Int32).alias("arr"),
        (pl.col("dep") - pl.col("d0") + pl.col("start")).cast(pl.Int32).alias("dep"))
    copies = starts.join(trips, on="t").with_columns(pl.col("new").alias("t")).select(trips.columns)
    # pack() uses searchsorted. Trip and call rows must have the same ordering after joins.
    trips = pl.concat([ordinary, copies]).sort("t")
    st = pl.concat([regular, more.with_columns(pl.col("new").alias("t")).select(st.columns)]).sort("t", "seq")
    return trips, st


# --- Area -------------------------------------------------------------------------------------------------------------

class Strings:
    def __init__(self):
        self.index, self.list = {"": 0}, [""]

    def add(self, s):
        s = s or ""
        i = self.index.get(s)
        if i is None:
            i = self.index[s] = len(self.list)
            self.list.append(s)
        return i

    def column(self, values):
        return np.fromiter((self.add(v) for v in values), np.uint32)


SPECIAL = str.maketrans({"ß": "ss", "ł": "l", "ø": "o", "đ": "d", "ð": "d", "æ": "ae", "œ": "oe", "ı": "i", "þ": "th"})


def fold(name):
    """A stop name as it is searched: lower case, without accents, only letters and digits, "straße" as "str".
    The apps fold what is typed the same way (OfflinePack.fold)."""
    s = unicodedata.normalize("NFD", name.lower().translate(SPECIAL))
    s = "".join(c if c.isalnum() else " " for c in s if unicodedata.category(c) != "Mn")
    return " ".join(w[:-4] if w.endswith("strasse") else w for w in s.split())


def stations(names, lat, lon, calls):
    """Stops of the same name near each other are one search result: (folded name, busiest stop, departures)."""
    groups = {}
    for i in np.argsort(-calls, kind="stable").tolist():
        places = groups.setdefault(names[i], [])
        for place in places:
            j = place[0]
            if abs(lat[i] - lat[j]) < 0.012 and abs(lon[i] - lon[j]) < 0.018:
                place[1] += int(calls[i])
                break
        else:
            places.append([i, int(calls[i])])
    folded = {n: fold(n or "") for n in groups}
    return sorted((folded[n], i, c) for n, places in groups.items() for i, c in places if folded[n])


def color(value):
    return int(value, 16) if value and re.fullmatch(r"[0-9a-fA-F]{6}", value) else NONE


def build(area, feeds, first, days, built=None):
    """All feeds of an area → sections of the file, and what the catalogue says about it."""
    strings = Strings()
    stops, routes, trips, times, service_list, service_index = [], [], [], [], [], {}
    stop_base = route_base = trip_base = 0
    for feed in feeds:
        tag = feed["tag"]
        s = feed["stops"].drop_nulls(["stop_lat", "stop_lon"])
        st = feed["times"].join(s.select("i"), on="i", how="semi", maintain_order="left")
        count = st.group_by("t").len().filter(pl.col("len") >= 2).select("t")
        st = st.join(count, on="t", how="semi", maintain_order="left")
        tr = feed["trips"].join(count, on="t", how="semi", maintain_order="left").with_columns(pl.int_range(pl.len(), dtype=pl.UInt32).alias("n"))
        if not len(tr):
            continue
        used = st["i"].unique().sort()
        s = s.filter(pl.col("i").is_in(used.implode())).with_columns(pl.int_range(pl.len(), dtype=pl.UInt32).alias("n") + stop_base)
        r = feed["routes"].join(tr.select("route_id").unique(), on="route_id", how="semi", maintain_order="left").with_columns(pl.int_range(pl.len(), dtype=pl.UInt32).alias("rn") + route_base)
        st = st.join(s.select("i", pl.col("n").alias("stop")), on="i", maintain_order="left").join(tr.select("t", "n"), on="t", maintain_order="left")
        times.append(st.select((pl.col("n") + trip_base).alias("trip"), "stop", "arr", "dep", "nopick", "nodrop"))
        svc = []
        for sid in tr["service_id"]:
            key = feed["services"][sid].tobytes()
            k = service_index.get(key)
            if k is None:
                k = service_index[key] = len(service_list)
                service_list.append(feed["services"][sid])
            svc.append(k)
        tr = tr.join(r.select("route_id", "rn", "route_short_name"), on="route_id", maintain_order="left")
        trips.append(tr.select((pl.col("n") + trip_base).alias("trip"), pl.col("rn").alias("route"), pl.Series("service", svc, pl.UInt32),
                               "trip_headsign", "trip_short_name", "route_short_name", "mode"))
        stops.append(s.select(pl.col("stop_id").alias("raw"), pl.lit(tag).alias("tag"), "stop_name", "stop_lat", "stop_lon", "parent_station", "platform_code"))
        routes.append(r.select("route_short_name", "route_long_name", "mode", "route_color", "route_text_color", "agency"))
        stop_base += len(s); route_base += len(r); trip_base += len(tr)
        log(area["id"], tag, f"{len(s)} stops, {len(r)} lines, {len(tr)} trips, {len(st)} times")
    if not trips:
        raise SystemExit(f"{area['id']}: no trips")
    stops, routes, trips, times = pl.concat(stops), pl.concat(routes), pl.concat(trips), pl.concat(times)
    trips, times, service_list, dropped = without_copies(trips, times, stops, service_list)
    log(area["id"], f"{dropped} trips were copies of the same ride in another feed")
    return pack(area, strings, stops, routes, trips, times, service_list, first, days, built or dt.datetime.now(dt.timezone.utc))


def without_copies(trips, times, stops, service_list):
    """Remove a redundant feed only when one retained feed covers every trip on every service date.
    A partially overlapping feed must keep its own stop IDs, including through services and changes."""
    ends = times.group_by("trip", maintain_order=True).agg(pl.col("dep").first(), pl.col("arr").last(),
        pl.col("stop").first().alias("a"), pl.col("stop").last().alias("b"), pl.len().alias("calls"))
    t = trips.join(ends, on="trip", maintain_order="left")
    lat, lon = stops["stop_lat"].to_numpy(), stops["stop_lon"].to_numpy()
    name = t["route_short_name"].fill_null("").str.to_lowercase().str.replace_all(r"[^\p{L}\p{N}]", "")
    # The same train can have a local line number and a national railway label.
    rail = t["mode"].is_in(RAILWAY)
    keys = t.select("dep", "arr", pl.when(rail).then(pl.lit("railway")).otherwise(pl.col("mode")).alias("mode"),
                    pl.when(rail).then(pl.lit("")).otherwise(name).alias("name"))
    groups = keys.with_row_index("row").group_by("dep", "arr", "mode", "name").agg("row").filter(pl.col("row").list.len() > 1)["row"].to_list()
    a, b, service = t["a"].to_numpy(), t["b"].to_numpy(), t["service"].to_numpy()
    near = lambda p, q: abs(lat[p] - lat[q]) < 0.004 and abs(lon[p] - lon[q]) < 0.006
    tags, raw = stops["tag"].to_numpy(), stops["raw"].to_numpy()
    cuts = np.cumsum(t["calls"].to_numpy(), dtype=np.int64)
    calls, arrival, departure, nopick, nodrop = (times[c].to_numpy() for c in ("stop", "arr", "dep", "nopick", "nodrop"))

    def same(i, j):
        if tags[a[i]] == tags[a[j]] or not near(a[i], a[j]) or not near(b[i], b[j]):
            return False
        lo, hi = (cuts[i - 1] if i else 0), cuts[i]
        start, end = (cuts[j - 1] if j else 0), cuts[j]
        if hi - lo != end - start:
            return False
        # A nearby platform is not an alias. Dropping the calls would disconnect
        # exact stop-ID queries in the regional feed, even on days when that stop
        # is still used by a different line. v1 has no table for alternate IDs.
        if any(raw[p] != raw[q] for p, q in zip(calls[lo:hi], calls[start:end])):
            return False
        # The first arrival and last departure have no passengers.
        return (np.array_equal(arrival[lo+1:hi], arrival[start+1:end]) and
                np.array_equal(departure[lo:hi-1], departure[start:end-1]) and
                np.array_equal(nopick[lo:hi-1], nopick[start:end-1]) and
                np.array_equal(nodrop[lo+1:hi], nodrop[start+1:end]) and
                all(near(p, q) for p, q in zip(calls[lo+1:hi-1], calls[start+1:end-1])))

    # Each trip contributes at most one vote per possible covering feed. Intersect implicitly
    # by counting against the full feed size, so distinct feeds cannot jointly erase a network.
    sources = tags[a]
    sizes, covered = Counter(sources), Counter()
    # Prefer the wider railway network when two train labels differ. Break ties in feed order.
    train_count = Counter(sources[rail.to_numpy()])
    priority = sorted(sizes, key=lambda source: -train_count[source])
    rank = {key: i for i, key in enumerate(priority)}
    for rows in groups:
        rows.sort(key=lambda i: (rank[sources[i]], i))
        for k, row in enumerate(rows[1:], 1):
            carriers = set()
            for other in rows[:k]:
                tag = sources[other]
                if tag not in carriers and same(row, other):
                    if not (service_list[service[row]] & ~service_list[service[other]]).any():
                        carriers.add(tag)
            covered.update((sources[row], tag) for tag in carriers)
    # Never use an already removed provider as the only evidence for a later removal.
    # Use the same priority order as the candidate comparison.
    replacements = {}
    for (source, carrier), n in covered.items():
        if n == sizes[source]:
            replacements.setdefault(source, set()).add(carrier)
    redundant = set()
    for source in priority:
        if replacements.get(source, set()) - redundant:
            redundant.add(source)
    if not redundant:
        return trips, times, service_list, 0
    keep = np.fromiter((source not in redundant for source in sources), bool, count=len(sources))
    trips = trips.filter(pl.Series(keep))
    return trips, times.join(trips.select("trip"), on="trip", how="semi", maintain_order="left"), service_list, int((~keep).sum())


def pack(area, strings, stops, routes, trips, times, service_list, first, days, built):
    trip_ids = trips["trip"].to_numpy()
    tt = times["trip"].to_numpy()
    begin = np.searchsorted(tt, trip_ids, "left")
    end = np.searchsorted(tt, trip_ids, "right")
    stop, arr, dep = times["stop"].to_numpy(), times["arr"].to_numpy(), times["dep"].to_numpy()
    flags = times["nopick"].to_numpy().astype(np.uint8) | times["nodrop"].to_numpy().astype(np.uint8) << 1
    # Times never run backwards within a trip.
    route, service = trips["route"].to_numpy(), trips["service"].to_numpy()
    head = strings.column(trips["trip_headsign"])
    number = strings.column(trips["trip_short_name"])
    patterns, order = {}, []
    profiles, profile_data, profile_len = {}, [], 0
    start = np.zeros(len(trips), np.int32)
    profile = np.zeros(len(trips), np.uint32)
    for i in range(len(trips)):
        x, y = begin[i], end[i]
        d0 = int(dep[x])
        both = np.empty(2 * (y - x), np.int64)
        both[0::2], both[1::2] = arr[x:y], dep[x:y]
        both[0] = d0
        both = (both - d0) // UNIT
        if both[-1] > 0xFFFF:
            continue
        blob = both.astype(np.uint16).tobytes()
        p = profiles.get(blob)
        if p is None:
            p = profiles[blob] = profile_len
            profile_data.append(blob)
            profile_len += len(both)
        start[i], profile[i] = d0, p
        key = (int(route[i]), int(head[i]), stop[x:y].tobytes(), flags[x:y].tobytes())
        patterns.setdefault(key, []).append(i)
    data = np.frombuffer(b"".join(profile_data), np.uint16)
    # Within a pattern no trip overtakes another, so the first trip after a time is found by halving.
    out = []
    for key, members in patterns.items():
        n = len(key[2]) // 4
        members.sort(key=lambda i: (int(start[i]), int(profile[i])))
        lanes = []
        for i in members:
            row = int(start[i]) + data[profile[i]:profile[i] + 2 * n].astype(np.int64) * UNIT
            for lane in lanes:
                if (row >= lane[0]).all():
                    lane[0] = row
                    lane[1].append(i)
                    break
            else:
                lanes.append([row, [i]])
        out += [(key, lane[1]) for lane in lanes]
    # Neighbouring patterns of a line next to each other: packs tighter.
    out.sort(key=lambda p: (p[0][0], p[0][1]))
    pattern_route = np.array([k[0] for k, _ in out], np.uint32)
    pattern_head = np.array([k[1] for k, _ in out], np.uint32)
    pattern_stop = np.cumsum([0] + [len(k[2]) // 4 for k, _ in out]).astype(np.uint32)
    pattern_trip = np.cumsum([0] + [len(m) for _, m in out]).astype(np.uint32)
    order = np.array([i for _, m in out for i in m], np.int64)
    pstop = np.frombuffer(b"".join(k[2] for k, _ in out), np.uint32)
    pflag = np.frombuffer(b"".join(k[3] for k, _ in out), np.uint8)
    # Only stops something leaves from or arrives at.
    used = np.unique(pstop)
    renumber = np.full(len(stops), NONE, np.uint32)
    renumber[used] = np.arange(len(used), dtype=np.uint32)
    pstop = renumber[pstop]
    stops = stops[used]
    # Which patterns call at a stop, and where in the pattern.
    by_stop = np.argsort(pstop, kind="stable")
    stop_start = np.searchsorted(pstop[by_stop], np.arange(len(stops) + 1)).astype(np.uint32)
    call_pattern = (np.searchsorted(pattern_stop, by_stop, "right") - 1).astype(np.uint32)
    call_position = (by_stop - pattern_stop[call_pattern]).astype(np.uint16)
    lat, lon = stops["stop_lat"].to_numpy(), stops["stop_lon"].to_numpy()
    parent = [f"{t}_{p}" if p else "" for t, p in zip(stops["tag"], stops["parent_station"])]
    tr_start, tr_stop, tr_metres = transfers(lat, lon, parent)
    # How busy a stop is: departures of all packed trips.
    per_call = np.repeat(np.diff(pattern_trip), np.diff(pattern_stop))
    calls = np.bincount(pstop, weights=per_call, minlength=len(stops)).astype(np.int64)
    places = stations(stops["stop_name"].to_list(), lat, lon, calls)
    colors = lambda c: np.array([color(v) for v in routes[c]], np.uint32)
    bits = np.packbits(np.array(service_list), axis=1, bitorder="little")
    sections = [
        (10, np.round(lat * 1e6).astype(np.int32)), (11, np.round(lon * 1e6).astype(np.int32)),
        (12, strings.column(stops["stop_name"])), (13, strings.column(stops["platform_code"])),
        (14, strings.column(f"{t}_{r}" for t, r in zip(stops["tag"], stops["raw"]))), (15, strings.column(parent)),
        (20, strings.column(routes["route_short_name"])), (21, strings.column(routes["route_long_name"])),
        (22, np.array([MODES.index(m) for m in routes["mode"]], np.uint8)), (23, colors("route_color")), (24, colors("route_text_color")),
        (25, strings.column(routes["agency"])),
        (30, pattern_route), (31, pattern_head), (32, pattern_stop), (33, pattern_trip), (34, pstop), (35, pflag),
        (40, start[order]), (41, profile[order]), (42, service[order].astype(np.uint32)), (43, number[order]), (44, data),
        (50, bits.reshape(-1)),
        (60, stop_start), (61, call_pattern), (62, call_position),
        (70, tr_start), (71, tr_stop), (72, tr_metres),
        (80, strings.column(p[0] for p in places)), (81, np.array([p[1] for p in places], np.uint32)), (82, np.array([p[2] for p in places], np.uint32)),
    ]
    text = [s.encode() for s in strings.list]
    sections += [(2, np.frombuffer(b"".join(text), np.uint8)), (3, np.cumsum([0] + [len(s) for s in text]).astype(np.uint32))]
    running = np.array(service_list)[np.unique(service[order])].any(axis=0)
    until = first + dt.timedelta(int(np.flatnonzero(running)[-1]))
    q = lambda v, p: float(np.quantile(v, p))
    meta = dict(id=area["id"], name=area["name"], country=area["country"], timezone=area["timezone"], firstDay=first.isoformat(), days=days,
                validUntil=until.isoformat(), built=built.strftime("%Y-%m-%dT%H:%M:%SZ"),
                stops=len(stops), lines=len(np.unique(pattern_route)), trips=int(len(order)), sources=area["sources"], partial=area.get("partial", False),
                box=[round(q(lat, .002), 4), round(q(lon, .002), 4), round(q(lat, .998), 4), round(q(lon, .998), 4)])
    sections.insert(0, (1, np.frombuffer(json.dumps(meta, ensure_ascii=False).encode(), np.uint8)))
    return meta, sections


def transfers(lat, lon, parent):
    """Keep walks to the nearest 24 stops within 500 m in either direction, plus sibling platforms
    less than 2 km away. Both directions must use the same edges and costs for arrive-by."""
    cell = TRANSFER_METRES / 111_000
    # Fixed longitude buckets: a different projection on either side of 47.5° used to lose even
    # adjacent stops. Look far enough east/west for a half-kilometre walk at this latitude.
    rows, cols = np.floor(lat / cell).astype(np.int64), np.floor(lon / cell).astype(np.int64)
    width = np.ceil(1 / np.maximum(0.05, np.cos(np.radians(np.abs(lat) + cell)))).astype(int)
    grid, station = {}, {}
    for i, key in enumerate(zip(rows.tolist(), cols.tolist())):
        grid.setdefault(key, []).append(i)
        if parent[i]:
            station.setdefault(parent[i], []).append(i)
    edges = []
    for i in range(len(lat)):
        near = [j for dr in (-1, 0, 1) for dc in range(-width[i], width[i] + 1) for j in grid.get((int(rows[i]) + dr, int(cols[i]) + dc), ())]
        own = station.get(parent[i], []) if parent[i] else []
        j = np.array(near + own, np.int64)
        scale = np.cos(np.radians((lat[i] + lat[j]) / 2))
        d = np.hypot((lat[j] - lat[i]) * 111_195, (lon[j] - lon[i]) * 111_195 * scale)
        same = np.zeros(len(j), bool)
        same[len(near):] = True
        best = {}
        for k in np.argsort(d, kind="stable"):
            s = int(j[k])
            if s != i and s not in best and (d[k] <= TRANSFER_METRES and len(best) < TRANSFER_NEIGHBOURS or same[k] and d[k] < 2000):
                best[s] = int(d[k])
        edges.append(best)

    # Symmetrize only after selection: a crowded platform must not displace a nearer neighbour.
    for i, outgoing in enumerate(edges):
        for j, distance in outgoing.items():
            edges[j][i] = distance
    offsets, to, metres = [0], [], []
    for outgoing in edges:
        for j in sorted(outgoing, key=outgoing.get):
            to.append(j)
            metres.append(outgoing[j])
        offsets.append(len(to))
    return np.array(offsets, np.uint32), np.array(to, np.uint32), np.array(metres, np.uint16)


def serialise(sections):
    """MAGIC, version, number of sections, then (id, offset, bytes) per section; every section starts at a multiple of 8."""
    table_size = 16 + 12 * len(sections)
    offset = (table_size + 7) // 8 * 8
    header = [MAGIC, struct.pack("<II", VERSION, len(sections))]
    body = []
    for sid, a in sections:
        raw = a.astype(a.dtype.newbyteorder("<")).tobytes()
        header.append(struct.pack("<III", sid, offset, len(raw)))
        padding = -len(raw) % 8
        body.append(raw + b"\0" * padding)
        offset += len(raw) + padding
    head = b"".join(header)
    return head + b"\0" * (-len(head) % 8) + b"".join(body)


def write(area, out, cache, first, days):
    index = feed_index()
    feeds, sources, inputs = [], [], {}
    for src in area["feeds"]:
        url = src.get("url")
        names = [src["file"] + ".gtfs.zip"] if url else sorted(n for n in index if fnmatch.fnmatchcase(n, nfc(src["file"]) + ".gtfs.zip"))
        if not names:
            log(area["id"], "WARNING no feed matches", src["file"])
        got = False
        for name in names:
            # As in the routing API's stop IDs: "at_Name.gtfs.zip" → "at-Name_<stop ID>".
            tag = name[:-len(".gtfs.zip")].replace("_", "-", 1)
            try:
                path = timetable(src, name, cache, first, days)
                feed = read_feed(path, tag, first, days, area["timezone"], src.get("zone"))
                with open(path, "rb") as source:
                    inputs[os.path.basename(path)] = hashlib.file_digest(source, "sha256").hexdigest()
            except (zipfile.BadZipFile, pl.exceptions.PolarsError, AttributeError, ValueError) as e:
                # One broken feed among hundreds must not cost the whole country its timetable.
                if src.get("needed"):
                    raise SystemExit(f"{tag}: required source unreadable") from e
                log(area["id"], tag, "WARNING unreadable:", type(e).__name__, str(e)[:200])
                continue
            if feed is None:
                log(area["id"], tag, "has no service in these days")
                continue
            feeds.append(feed)
            got = True
        if got and src["credit"] not in sources:
            sources.append(src["credit"])
    # Ephemeral provenance for the offline audit, outside both catalogue and v1 binary.
    with open(os.path.join(cache, area["id"] + ".inputs.json"), "w") as manifest:
        json.dump(inputs, manifest)
    meta, sections = build({**area, "sources": sources}, feeds, first, days)
    raw = serialise(sections)
    squeeze = zlib.compressobj(9, zlib.DEFLATED, -15)
    packed = squeeze.compress(raw) + squeeze.flush()
    os.makedirs(out, exist_ok=True)
    # Dated: an app that still holds last week's catalogue finds last week's file, never one its checksum does not fit.
    file = f"{area['id']}-{re.sub('[^0-9]', '', meta['built'])[:12]}.pot"
    with open(os.path.join(out, file), "wb") as fh:
        fh.write(packed)
    entry = {**meta, "file": file, "format": VERSION, "bytes": len(packed), "unpacked": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}
    with open(os.path.join(out, f"{area['id']}.json"), "w") as fh:
        json.dump(entry, fh, ensure_ascii=False)
    for sid, a in sections:
        log(f"  section {sid}: {a.nbytes / 1e6:.2f} MB, packed {len(zlib.compress(a.tobytes(), 6)) / 1e6:.2f} MB")
    log(area["id"], f"{len(packed) / 1e6:.1f} MB download, {len(raw) / 1e6:.1f} MB on the phone")
    return entry


# --- Catalogue --------------------------------------------------------------------------------------------------------

def catalogue(new, previous, today):
    """This week's areas, and last week's where this week has none or lost much of it (a feed that was missing for a
    day must not take half a country off the phones). Returns the entries and what to look at."""
    by_id, warnings = {e["id"]: e for e in new}, []
    for old in previous:
        if old["format"] != VERSION or old["validUntil"] <= today.isoformat():
            continue
        now = by_id.get(old["id"])
        if now is None:
            warnings.append(f"{old['id']}: not built, the edition of {old['built'][:10]} stays")
        elif now["trips"] < KEEP_SHARE * old["trips"]:
            warnings.append(f"{old['id']}: only {now['trips']} trips, {old['trips']} before; the edition of {old['built'][:10]} stays")
        else:
            continue
        by_id[old["id"]] = old
    return [by_id[k] for k in sorted(by_id)], warnings


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--area", action="append", default=[])
    p.add_argument("--catalog", metavar="DIR", help="write DIR/catalog.json from the areas built there")
    p.add_argument("--previous", metavar="FILE", help="last week's catalogue: areas missing or much smaller now keep their old edition")
    p.add_argument("--out", default="dist")
    p.add_argument("--cache", default="gtfs")
    p.add_argument("--days", type=int, default=92)
    p.add_argument("--first", help="first service day (default: yesterday)")
    a = p.parse_args()
    areas = {x["id"]: x for x in json.load(open(os.path.join(HERE, "areas.json")))["areas"]}
    first = dt.date.fromisoformat(a.first) if a.first else dt.date.today() - dt.timedelta(1)
    for name in a.area:
        write(areas[name], a.out, a.cache, first, a.days)
    if a.catalog:
        new = [json.load(open(os.path.join(a.catalog, f))) for f in sorted(os.listdir(a.catalog)) if f.endswith(".json") and f != "catalog.json"]
        previous = json.load(open(a.previous))["areas"] if a.previous and os.path.exists(a.previous) else []
        entries, warnings = catalogue(new, previous, dt.date.today())
        with open(os.path.join(a.catalog, "catalog.json"), "w") as fh:
            json.dump({"format": VERSION, "areas": entries}, fh, ensure_ascii=False)
        log(len(entries), "areas in the catalogue")
        for w in warnings:
            print("::warning title=Offline timetables::" + w)


if __name__ == "__main__":
    main()

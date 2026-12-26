#!/usr/bin/env python3
"""Trenord real time from ViaggiaTreno -> GTFS-Realtime TripUpdates (prototype, not deployed).

Trenord publishes a static GTFS but no GTFS-RT. ViaggiaTreno (RFI/Trenitalia's passenger
information site) shows per-stop actual times for Trenord trains. This service:

1. loads Trenord's GTFS and finds the train runs that are on the road now,
2. asks ViaggiaTreno `andamentoTreno/{origin}/{number}/{midnight ms}` for each, slowly
   (one request every 1/MAX_RPS seconds, each run at most every POLL_SECONDS),
3. serves the result with Trenord's own trip_ids, so it can sit next to `Lombardia-Trenord`
   in Transitous or any other GTFS consumer.

  /trip-updates.pb   GTFS-RT TripUpdates (protobuf)
  /trip-updates.txt  same, human-readable
  /health            JSON status

ViaggiaTreno is an undocumented endpoint without a licence. Do not deploy this publicly
before Trenord/RFI have agreed (see README).
"""
from __future__ import annotations

import datetime as dt
import json
import logging
import os
import threading
import time
import urllib.error
import urllib.request
import zoneinfo
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from google.protobuf import text_format
from google.transit import gtfs_realtime_pb2 as rt

from convert import trip_update
from timetable import Run, Timetable

GTFS_URL = os.environ.get("TRENORD_GTFS_URL", "https://www.dati.lombardia.it/download/3z4k-mxz9/application%2Fzip")
VT_BASE = os.environ.get("VT_BASE", "http://www.viaggiatreno.it/infomobilita/resteasy/viaggiatreno")
USER_AGENT = os.environ.get("USER_AGENT", "Publit-Trenord-GTFSRT/0.1 (+https://github.com/elija-7580/Publit-)")
MAX_RPS = float(os.environ.get("MAX_RPS", "1"))
POLL_SECONDS = int(os.environ.get("POLL_SECONDS", "180"))
GTFS_REFRESH_HOURS = int(os.environ.get("GTFS_REFRESH_HOURS", "24"))
ACTIVE_BEFORE_S = 15 * 60  # start asking shortly before departure
ACTIVE_AFTER_S = 90 * 60   # keep asking after planned arrival (late trains)
STALE_AFTER_S = 15 * 60    # drop an update nobody refreshed for this long
TZ = zoneinfo.ZoneInfo("Europe/Rome")

log = logging.getLogger("trenord-gtfsrt")


def http_get(url: str, timeout: int = 20) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def midnight(day: dt.date) -> dt.datetime:
    return dt.datetime.combine(day, dt.time(), TZ)


def active_runs(timetable: Timetable, now: dt.datetime) -> list[Run]:
    """Runs of yesterday's and today's service day whose window contains `now`."""
    out = []
    for day in (now.date() - dt.timedelta(days=1), now.date()):
        since_midnight = (now - midnight(day)).total_seconds()
        for run in timetable.runs_on(day):
            if run.first_departure_s - ACTIVE_BEFORE_S <= since_midnight <= run.last_arrival_s + ACTIVE_AFTER_S:
                out.append(run)
    return out


def fetch_train(run: Run, get=http_get) -> dict | None:
    """andamentoTreno for one run; empty body (204) means ViaggiaTreno does not know it."""
    ms = int(midnight(run.service_date).timestamp() * 1000)
    body = get(f"{VT_BASE}/andamentoTreno/{run.origin}/{run.train_number}/{ms}")
    return json.loads(body) if body.strip() else None


class Poller:
    """Keeps the latest TripUpdate per run. One thread, one request at a time."""

    def __init__(self, get=http_get, clock=time.time) -> None:
        self._get, self._clock = get, clock
        self._lock = threading.Lock()
        self._timetable: Timetable | None = None
        self._timetable_at = 0.0
        self._last_poll: dict[str, float] = {}
        self._entities: dict[str, tuple[float, rt.FeedEntity]] = {}
        self.stats = {"polled": 0, "matched": 0, "unknown": 0, "errors": 0, "active": 0}
        self.error: str | None = None

    def _ensure_timetable(self) -> Timetable:
        if self._timetable is None or self._clock() - self._timetable_at > GTFS_REFRESH_HOURS * 3600:
            log.info("loading GTFS %s", GTFS_URL)
            self._timetable = Timetable.from_zip(http_get(GTFS_URL, timeout=120))
            self._timetable_at = self._clock()
        return self._timetable

    def _due(self, runs: list[Run]) -> list[Run]:
        now = self._clock()
        due = [r for r in runs if now - self._last_poll.get(r.trip_id + str(r.service_date), 0) >= POLL_SECONDS]
        return sorted(due, key=lambda r: self._last_poll.get(r.trip_id + str(r.service_date), 0))

    def poll_once(self, limit: int) -> int:
        """Polls up to `limit` due runs; returns how many requests were made."""
        runs = active_runs(self._ensure_timetable(), dt.datetime.fromtimestamp(self._clock(), TZ))
        self.stats["active"] = len(runs)
        done = 0
        for run in self._due(runs)[:limit]:
            key = run.trip_id + str(run.service_date)
            self._last_poll[key] = self._clock()
            done += 1
            self.stats["polled"] += 1
            try:
                train = fetch_train(run, self._get)
            except (urllib.error.URLError, TimeoutError, ValueError) as exc:
                self.stats["errors"] += 1
                self.error = f"{type(exc).__name__}: {exc}"
                continue
            if train is None:
                self.stats["unknown"] += 1
                continue
            entity = trip_update(run, train, int(self._clock()))
            if entity is not None:
                self.stats["matched"] += 1
                with self._lock:
                    self._entities[key] = (self._clock(), entity)
        return done

    def feed(self) -> rt.FeedMessage:
        now = self._clock()
        msg = rt.FeedMessage()
        msg.header.gtfs_realtime_version = "2.0"
        msg.header.incrementality = rt.FeedHeader.FULL_DATASET
        msg.header.timestamp = int(now)
        with self._lock:
            self._entities = {k: v for k, v in self._entities.items() if now - v[0] < STALE_AFTER_S}
            msg.entity.extend(e for _, e in self._entities.values())
        return msg

    def run_forever(self) -> None:
        interval = 1 / MAX_RPS
        while True:
            try:
                made = self.poll_once(limit=1)
            except Exception as exc:  # GTFS download failed or similar: retry later, keep serving
                self.error = f"{type(exc).__name__}: {exc}"
                log.warning("poll failed: %s", self.error)
                made = 0
                time.sleep(30)
            time.sleep(interval if made else 5)


POLLER = Poller()


class Handler(BaseHTTPRequestHandler):
    server_version = "trenord-gtfsrt/0.1"

    def _send(self, code: int, body: bytes, ctype: str) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "public, max-age=30")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        path = self.path.split("?")[0].rstrip("/")
        if path == "/health":
            body = {"ok": POLLER.error is None or POLLER.stats["matched"] > 0, "error": POLLER.error, **POLLER.stats}
            return self._send(200 if body["ok"] else 503, json.dumps(body).encode(), "application/json")
        if path == "/trip-updates.pb":
            return self._send(200, POLLER.feed().SerializeToString(), "application/x-protobuf")
        if path == "/trip-updates.txt":
            return self._send(200, text_format.MessageToString(POLLER.feed()).encode(), "text/plain; charset=utf-8")
        self._send(404, b"not found", "text/plain")

    def log_message(self, fmt: str, *args) -> None:
        log.debug("%s %s", self.address_string(), fmt % args)


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    threading.Thread(target=POLLER.run_forever, daemon=True).start()
    port = int(os.environ.get("PORT", "8080"))
    log.info("listening on :%d, max %.2f req/s to ViaggiaTreno", port, MAX_RPS)
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()


if __name__ == "__main__":
    main()

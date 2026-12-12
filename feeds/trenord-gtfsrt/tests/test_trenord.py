import datetime as dt
import json
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import convert  # noqa: E402
import trenord_gtfsrt as server  # noqa: E402
from timetable import Timetable, train_number  # noqa: E402

FIX = pathlib.Path(__file__).parent / "fixtures"
TRIP = "102625-2026-06-29-2026-12-12"
DAY = dt.date(2026, 11, 28)
# Trenord GTFS for RE_6 2625 Milano Centrale -> Verona Porta Nuova (Brescia is S09999 in GTFS).
STOPS = ["S01700", "S01701", "S01703", "S01708", "S01711", "S01713", "S01714", "S09999", "S02084", "S02088", "S02430"]
TIMES = ["10:25", "10:31", "10:39", "10:54", "11:04", "11:11", "11:17", "11:34", "11:52", "12:00", "12:16"]


def gtfs_files() -> dict[str, str]:
    stop_times = "trip_id,arrival_time,departure_time,stop_id,stop_sequence\n" + "".join(
        f"{TRIP},{t}:00,{t}:00,{s},{i + 1}\n" for i, (s, t) in enumerate(zip(STOPS, TIMES)))
    return {
        "routes.txt": "route_id,agency_id,route_short_name,route_type\nRE_6,1,RE6,2\nTN_Bus,1,TN Bus,3\n",
        "trips.txt": "trip_id,route_id,trip_short_name,service_id\n"
                     f"{TRIP},RE_6,RE_6 - 2625,{TRIP}\n2625A-x,TN_Bus,2625A,{TRIP}\n",
        "calendar_dates.txt": f"service_id,date,exception_type\n{TRIP},20261128,1\n{TRIP},20261129,2\n",
        "stop_times.txt": stop_times + "2625A-x,10:00:00,10:00:00,S01700,1\n",
    }


class TimetableTests(unittest.TestCase):
    def test_train_number(self):
        self.assertEqual(train_number("RE_6 - 2625"), "2625")
        self.assertEqual(train_number("S5 - 25012"), "25012")
        self.assertIsNone(train_number("2625A"))

    def test_runs_on_skips_buses_and_removed_days(self):
        tt = Timetable(gtfs_files())
        runs = tt.runs_on(DAY)
        self.assertEqual([r.trip_id for r in runs], [TRIP])
        self.assertEqual(runs[0].origin, "S01700")
        self.assertEqual(tt.runs_on(DAY + dt.timedelta(days=1)), [])

    def test_active_window(self):
        tt = Timetable(gtfs_files())
        at = lambda h, m: dt.datetime(2026, 11, 28, h, m, tzinfo=server.TZ)  # noqa: E731
        self.assertEqual(len(server.active_runs(tt, at(11, 0))), 1)
        self.assertEqual(len(server.active_runs(tt, at(9, 0))), 0)
        self.assertEqual(len(server.active_runs(tt, at(13, 30))), 1)  # late-arrival grace


class ConvertTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.trip_run = Timetable(gtfs_files()).runs_on(DAY)[0]
        cls.train = json.loads((FIX / "andamento_2625.json").read_text())

    def test_all_stops_matched_including_brescia_alias(self):
        entity = convert.trip_update(self.trip_run, self.train, 0)
        tu = entity.trip_update
        self.assertEqual(tu.trip.trip_id, TRIP)
        self.assertEqual(tu.trip.start_date, "20261128")
        self.assertEqual([u.stop_sequence for u in tu.stop_time_update], list(range(1, 12)))
        self.assertIn("S09999", [u.stop_id for u in tu.stop_time_update])

    def test_actual_times_and_delay(self):
        first = convert.trip_update(self.trip_run, self.train, 0).trip_update.stop_time_update[0]
        src = self.train["fermate"][0]
        self.assertEqual(first.departure.time, src["partenzaReale"] // 1000)
        self.assertEqual(first.departure.delay, (src["partenzaReale"] - src["partenza_teorica"]) // 1000)
        self.assertFalse(first.HasField("arrival"))

    def test_forecast_for_next_stop_when_running(self):
        train = json.loads(json.dumps(self.train))
        for stop in train["fermate"][5:]:
            stop["arrivoReale"] = stop["partenzaReale"] = None
        train["ritardo"], train["nonPartito"] = 7, False
        updates = convert.trip_update(self.trip_run, train, 0).trip_update.stop_time_update
        self.assertEqual(len(updates), 6)
        self.assertEqual(updates[-1].stop_sequence, 6)
        self.assertEqual(updates[-1].arrival.delay, 420)

    def test_not_departed_gives_nothing(self):
        train = {"nonPartito": True, "ritardo": 0, "fermate": [
            {**s, "arrivoReale": None, "partenzaReale": None} for s in self.train["fermate"]]}
        self.assertIsNone(convert.trip_update(self.trip_run, train, 0))

    def test_cancelled_and_skipped(self):
        cancelled = convert.trip_update(self.trip_run, {**self.train, "provvedimento": 1}, 0)
        self.assertEqual(cancelled.trip_update.trip.schedule_relationship, convert.rt.TripDescriptor.CANCELED)
        skipped = convert.trip_update(self.trip_run, {**self.train, "fermateSoppresse": ["S01717"]}, 0)
        brescia = [u for u in skipped.trip_update.stop_time_update if u.stop_id == "S09999"][0]
        self.assertEqual(brescia.schedule_relationship, convert.SRT.SKIPPED)


class PollerTests(unittest.TestCase):
    def test_poll_builds_feed_and_respects_interval(self):
        train = (FIX / "andamento_2625.json").read_bytes()
        calls = []
        clock = [dt.datetime(2026, 11, 28, 11, 0, tzinfo=server.TZ).timestamp()]
        poller = server.Poller(get=lambda url: calls.append(url) or train, clock=lambda: clock[0])
        poller._timetable, poller._timetable_at = Timetable(gtfs_files()), clock[0]
        self.assertEqual(poller.poll_once(limit=5), 1)
        self.assertIn("/andamentoTreno/S01700/2625/", calls[0])
        self.assertEqual(poller.poll_once(limit=5), 0)  # not due again yet
        feed = server.rt.FeedMessage.FromString(poller.feed().SerializeToString())
        self.assertEqual(feed.entity[0].trip_update.trip.trip_id, TRIP)
        clock[0] += server.STALE_AFTER_S + 1
        poller._timetable_at = clock[0]
        self.assertEqual(len(poller.feed().entity), 0)

    def test_unknown_train_counts(self):
        clock = dt.datetime(2026, 11, 28, 11, 0, tzinfo=server.TZ).timestamp()
        poller = server.Poller(get=lambda url: b"", clock=lambda: clock)
        poller._timetable, poller._timetable_at = Timetable(gtfs_files()), clock
        poller.poll_once(limit=5)
        self.assertEqual(poller.stats["unknown"], 1)


if __name__ == "__main__":
    unittest.main()

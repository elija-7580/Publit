# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

"""Small GTFS regressions for the v1 builder. Run with python3 tools/offline/tests/test_builder.py."""
import datetime as dt
import io
import sys
import unittest
import zipfile
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_fixture as mini
import build_packs as b

AREA = dict(id="xx", country="AT", name="Test", timezone="Europe/Vienna", sources=[])


def read(times, trips="a,1,all,,\n", *, tag="feed", agencies=None, frequencies=None, first=mini.FIRST):
    raw = mini.feed("Bus", "1,1,B,,3,,\n2,2,C,,3,,\n", trips, times)
    out = io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(raw)) as src, zipfile.ZipFile(out, "w") as dst:
        for name in src.namelist():
            if name == "agency.txt" and agencies:
                dst.writestr(name, "agency_id,agency_name,agency_timezone\n" + agencies)
            else:
                dst.writestr(name, src.read(name))
        if frequencies:
            dst.writestr("frequencies.txt", "trip_id,start_time,end_time,headway_secs,exact_times\n" + frequencies)
    return b.read_feed(out, tag, first, mini.DAYS, AREA["timezone"])


def ride(trip, middle="mue", time="08:10:00", pickup="0", drop="0"):
    return (f"{trip},alm,1,08:00:00,08:00:00,,\n"
            f"{trip},{middle},2,{time},{time},{pickup},{drop}\n"
            f"{trip},bh,3,08:20:00,08:20:00,,\n")


def departures(feed, day):
    result = []
    for key, name, service in feed["trips"].select("t", "trip_id", "service_id").iter_rows():
        if feed["services"][service][day]:
            t = feed["times"]
            result.append((name, t.filter(t["t"] == key)["dep"][0]))
    return sorted(result)


def walks(lat, lon):
    cuts, targets, metres = b.transfers(np.array(lat), np.array(lon), [""] * len(lat))
    return {(i, int(targets[k])): int(metres[k]) for i in range(len(lat)) for k in range(cuts[i], cuts[i + 1])}


class BuilderTests(unittest.TestCase):
    def test_agency_day_is_not_the_offset_on_build_day(self):
        for first, old, new in [(mini.FIRST, 9, 10), (dt.date(2027, 10, 25), 10, 9)]:
            data = read(ride("a") + ride("b"), "a,1,all,,\nb,2,all,,\n", first=first,
                        agencies="1,Alps,Europe/Vienna\n2,World,UTC\n")
            for day in range(mini.DAYS):
                self.assertEqual(departures(data, day), [("a", 8 * 3600), ("b", (old if day < 6 else new) * 3600)])

    def test_exact_frequencies_run_in_agency_time_and_honor_exceptions(self):
        data = read(ride("a") + ride("b"), "a,1,wk,,\nb,1,all,,\n", agencies="1,World,UTC\n",
                    frequencies="a,24:00:00,24:20:00,600,1\nb,06:00:00,08:00:00,60,0\n")
        self.assertEqual(departures(data, 0), [("a", 25 * 3600), ("a", 25 * 3600 + 600)])
        self.assertEqual(departures(data, 7), [])  # Easter Monday
        self.assertEqual(departures(data, 8), [("a", 26 * 3600), ("a", 26 * 3600 + 600)])

    def test_frequency_template_is_never_a_departure(self):
        for window in ["a,06:00:00,07:00:00,600,\n", "a,06:00:00,07:00:00,0,1\n"]:
            self.assertIsNone(read(ride("a"), frequencies=window))

    def test_backwards_or_ambiguous_time_is_not_clamped(self):
        for invalid in [ride("a", time="07:59:59"), ride("a").replace("mue,2", "mue,1"),
                        ride("a").replace("08:10:00,08:10:00", "08:10:00,08:09:59")]:
            data = read(invalid + ride("b"), "a,1,all,,\nb,1,all,,\n")
            self.assertEqual(departures(data, 0), [("b", 8 * 3600)])

    def test_untimed_calls_are_pass_through_only_and_exclude_dwell(self):
        data = read("a,alm,1,07:55:00,08:15:00,,\na,mue,2,,,,\na,tb,3,,,,\na,bh,4,08:20:00,08:40:00,,\n")
        times = data["times"]
        for col in ["arr", "dep"]:
            self.assertEqual(times[col].to_list()[1:3], [29800, 29900])
        _, sections = b.build(AREA, [data], mini.FIRST, mini.DAYS)
        self.assertEqual(list(dict(sections)[35]), [0, 3, 3, 0])

    def test_copies_have_to_agree_at_intermediate_calls(self):
        original = read(ride("a"))
        for different in [ride("a", "tb"), ride("a", time="08:11:00"), ride("a", pickup="1"), ride("a", drop="1")]:
            other = read(different, tag="other")
            meta, _ = b.build(AREA, [original, other], mini.FIRST, mini.DAYS)
            self.assertEqual(meta["trips"], 2)

    def test_nearby_calls_with_distinct_stop_ids_retain_both_paths(self):
        national = read(ride("a"))
        regional = read(ride("b"), "b,1,all,,\n", tag="region")
        regional["stops"] = regional["stops"].with_columns(
            b.pl.col("stop_id").replace({"mue": "local-platform"}))
        meta, sections = b.build(AREA, [national, regional], mini.FIRST, mini.DAYS)
        self.assertEqual(meta["trips"], 2)
        self.assertIn(b"region_local-platform", bytes(dict(sections)[2]))

    def test_partial_copy_keeps_the_local_feed_connected(self):
        first = read(ride("a"))
        second = read(ride("a") + ride("b", middle="tb"), "a,1,all,,\nb,2,all,,\n", tag="region")
        meta, sections = b.build(AREA, [first, second], mini.FIRST, mini.DAYS)
        self.assertEqual(meta["trips"], 3)
        self.assertIn(b"region_mue", bytes(dict(sections)[2]))

    def test_two_partial_feeds_cannot_jointly_erase_a_through_network(self):
        first = read(ride("a"))
        second = read(ride("b", middle="tb"), "b,2,all,,\n", tag="other")
        both = read(ride("a") + ride("b", middle="tb"), "a,1,all,,\nb,2,all,,\n", tag="region")
        meta, _ = b.build(AREA, [first, second, both], mini.FIRST, mini.DAYS)
        self.assertEqual(meta["trips"], 4)

    def test_phone_only_stops_are_not_unconditional(self):
        for rule, expected in [("1", 3), ("2", 3), ("3", 0)]:
            data = read(ride("a", pickup=rule, drop=rule))
            _, sections = b.build(AREA, [data], mini.FIRST, mini.DAYS)
            self.assertEqual(list(dict(sections)[35]), [0, expected, 0])

    def test_walk_across_half_degree_grid_boundary(self):
        self.assertEqual(walks([47.499, 47.501], [16.4, 16.4]), {(0, 1): 222, (1, 0): 222})

    def test_sparse_stop_reaches_crowded_hub_in_both_directions(self):
        edges = walks([47.0] * 26, [16.0] + [16.005 + i / 1e6 for i in range(25)])
        self.assertIn((0, 1), edges)
        for (i, j), distance in edges.items():
            self.assertEqual(edges[j, i], distance)


if __name__ == "__main__":
    unittest.main()

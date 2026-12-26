# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

"""Negative controls. Two identical wrong answers must not make a release pass."""
import copy
from datetime import date
import io
from pathlib import Path
import sys
import unittest
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from oracle import Network, Query, Stop, start
from validate import invalid
from compare import classify, limited_walks, rounded_source, unsafe


class ValidationTests(unittest.TestCase):
    def setUp(self):
        day = date(2027, 3, 22)
        source = io.BytesIO()
        with ZipFile(source, 'w') as archive:
            archive.writestr('agency.txt', 'agency_id,agency_timezone\na,Europe/Vienna\n')
            archive.writestr('stops.txt', 'stop_id,stop_lat,stop_lon\nA,48,16\nB,48.1,16\nC,48.2,16\nD,48.3,16\n')
            archive.writestr('routes.txt', 'route_id,route_short_name,route_long_name,agency_id\nr,R,Rail,a\n')
            archive.writestr('trips.txt', 'trip_id,route_id,service_id\nx,r,w\ny,r,w\n')
            archive.writestr('calendar_dates.txt', 'service_id,date,exception_type\nw,20270322,1\nw,20270323,2\n')
            archive.writestr('stop_times.txt', 'trip_id,stop_sequence,stop_id,arrival_time,departure_time,pickup_type,drop_off_type\n'
                             'x,1,A,08:00:00,08:00:00,0,1\nx,2,B,08:04:00,08:05:00,1,1\n'
                             'x,3,C,08:10:00,08:10:00,1,0\ny,1,C,08:12:00,08:12:00,0,0\ny,2,D,08:15:00,08:15:00,0,0\n')
            archive.writestr('transfers.txt', 'from_stop_id,to_stop_id,transfer_type,min_transfer_time\nC,C,2,120\n')
        self.net = Network(day, 2, 'Europe/Vienna')
        self.net.read(source, 's')
        self.net.index()
        t = start('Europe/Vienna', day) + 8*3600
        self.q = Query(0, 3, t)
        self.good = dict(departure=t, arrival=t+900, rides=[
            dict(day=0, short='R', long='Rail', name='', calls=[
                ['s_A', t, t, 2], ['s_B', t+240, t+300, 3], ['s_C', t+600, t+600, 1]]),
            dict(day=0, short='R', long='Rail', name='', calls=[
                ['s_C', t+720, t+720, 0], ['s_D', t+900, t+900, 0]])])

    def test_calendar_line_order_and_time(self):
        self.assertIsNone(invalid(self.net, self.q, self.good))
        for mutate in (lambda r: r.update(day=1), lambda r: r.update(short='Other'),
                       lambda r: r['calls'].pop(1), lambda r: r['calls'][1].__setitem__(1, self.q.epoch),
                       lambda r: r['calls'][0].__setitem__(3, 0)):
            j = copy.deepcopy(self.good)
            mutate(j['rides'][0])
            self.assertIsNotNone(invalid(self.net, self.q, j))

    def test_reference_checks_stop_rules_in_both_directions(self):
        self.net.rules['s_C', 's_C'] = [('', '', '', '', 125)]
        self.assertIsNone(self.net.solve(self.q))
        self.assertIsNone(self.net.solve(Query(0, 3, self.good['arrival'], back=True)))

    def test_same_stop_rules_and_personal_minimum(self):
        self.assertIsNotNone(invalid(self.net, Query(0, 3, self.q.epoch, change=121), self.good))
        for required in (-1, 125):
            self.net.rules['s_C', 's_C'] = [('', '', 'x', 'y', required)]
            self.assertIsNotNone(invalid(self.net, self.q, self.good))

    def test_rounded_transfer_cannot_validate_itself(self):
        # 119 seconds in the input, 120 seconds on the v1 clock.
        self.net.arr[2] += 1
        self.net.dep[2] += 1
        self.assertIsNone(self.net.solve(self.q))
        self.assertEqual(rounded_source(self.net).solve(self.q), self.good['arrival'])
        self.assertEqual(invalid(self.net, self.q, self.good), 'v1 limit: rounding violates raw transfer time')
        self.assertIsNone(self.net.solve(self.q))

    def test_rounded_arrival_can_miss_a_deadline(self):
        self.net.arr[4] += 7
        self.net.dep[4] += 7
        deadline = Query(0, 3, self.good['arrival'], back=True)
        self.assertIsNone(self.net.solve(deadline))
        self.assertEqual(invalid(self.net, deadline, self.good), 'v1 limit: rounding misses arrival deadline')

    def test_reference_detects_a_service_older_than_two_days(self):
        for pos in range(3):
            self.net.arr[pos] += 3*86400
            self.net.dep[pos] += 3*86400
        self.net.index()
        departure = self.q.epoch + 3*86400
        self.assertEqual(self.net.solve(Query(0, 2, departure)), departure + 600)

    def test_one_invalid_response_stops_publication_even_if_platforms_agree(self):
        counts = dict(checked=120, reachable=60, agree=59)
        self.assertFalse(unsafe(counts))
        for key in ('false', 'divergent', 'unexpected', 'swift_empty_page', 'kotlin_empty_page'):
            self.assertTrue(unsafe({**counts, key: 1}))
        self.assertTrue(unsafe(dict(reachable=60)))
        self.assertTrue(unsafe(dict(checked=120)))

    def test_diagnostic_neighbour_limit_does_not_change_raw_graph(self):
        class Crowd:
            stops = [Stop(str(i), 48.0 + (i // 25)*.003, 16, '', '') for i in range(50)]

            def walks(self, i):
                return [(j, 400) for j in range(len(self.stops)) if j != i]

            def changes(self, i, back):
                return [(i, 0), *self.walks(i)]

        crowd = Crowd()
        limited = limited_walks(crowd)
        self.assertIn(25, dict(crowd.changes(0, False)))
        self.assertNotIn(25, dict(limited.changes(0, False)))
        self.assertNotIn(0, dict(limited.changes(25, True)))
        self.assertIn(1, dict(limited.changes(0, False)))

    def test_unequal_routes_with_same_optimum_do_not_pass_parity(self):
        row = dict(journeys=[self.good], missing_stops=False)
        other = copy.deepcopy(row)
        other['journeys'][0]['rides'][0]['short'] = 'Z'
        self.assertEqual(classify(self.net, self.q, [row, other], self.good['arrival'])[0], 'divergent')


if __name__ == '__main__':
    unittest.main()

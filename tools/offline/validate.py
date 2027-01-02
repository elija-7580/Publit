# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Validate a whole itinerary against raw calendar, stop_times, trips, routes and transfers.

Trip IDs are absent from v1, so preserve all consistent source witnesses through each change.
"""
from typing import NamedTuple


class Witness(NamedTuple):
    trip: int
    leave: int
    arrive: int


def witnesses(net, ride):
    calls = ride['calls']
    if len(calls) < 2:
        return
    origin = net.lookup.get(calls[0][0])
    if origin is None:
        return
    for i in net.by_stop[net.begin[origin]:net.begin[origin+1]]:
        i = int(i)
        trip = int(net.owner[i])
        if i+len(calls) > net.offset[trip+1]:
            continue
        t = net.trips[trip]
        if (t.short, t.long, t.name) != (ride['short'], ride['long'], ride['name']):
            continue
        base = net.services[t.service].get(ride['day'])
        if base is None or net.flags[i] & 1 or net.flags[i+len(calls)-1] & 2:
            continue
        for j, (key, arr, dep, flags) in enumerate(calls, i):
            if net.stops[net.stop[j]].key != key or flags != net.flags[j]:
                break
            # v1 stores running times in complete 10-second units from the first departure.
            # The first stop's preceding dwell is not encoded.
            first = net.dep[net.offset[trip]]
            raw = net.arr[j] if j != net.offset[trip] else first
            if (arr != base + raw - (raw-first) % 10 or
                    dep != base + net.dep[j] - (net.dep[j]-first) % 10):
                break
        else:
            yield Witness(trip, base + net.dep[i], base + net.arr[i+len(calls)-1])


def permitted(net, left, right, a, b, change, diagnostics=None):
    if right.leave < left.arrive + change:
        return False
    first, second = net.trips[left.trip], net.trips[right.trip]
    if first.tag != second.tag:
        return True
    # Prefer the most specific GTFS transfer rule (trip > route > stop).
    applicable = []
    for x in {a.key, a.parent} - {''}:
        for y in {b.key, b.parent} - {''}:
            for r, s, t, u, seconds in net.rules.get((x, y), ()):
                if ((not r or r == first.route) and (not s or s == second.route)
                        and (not t or t == first.key) and (not u or u == second.key)):
                    applicable.append(((bool(t)+bool(u), bool(r)+bool(s), (x == a.key)+(y == b.key)), seconds))
    if not applicable:
        return True
    rank = max(k for k, _ in applicable)
    for k, seconds in applicable:
        if k == rank and not 0 <= seconds <= right.leave-left.arrive:
            if diagnostics is not None:
                diagnostics.add((seconds, right.leave-left.arrive, 'trip' if k[0] else 'route' if k[1] else 'stop'))
            return False
    return True


def invalid(net, q, j):
    rides = j['rides']
    if not 1 <= len(rides) <= q.transfers+1 or any(len(r['calls']) < 2 for r in rides):
        return 'router: ride count'
    first, last = rides[0]['calls'][0], rides[-1]['calls'][-1]
    if (first[0] != net.stops[q.origin].key or last[0] != net.stops[q.destination].key
            or first[2] != j['departure'] or last[1] != j['arrival']):
        return 'router: endpoints'
    if (last[1] > q.epoch if q.back else first[2] < q.epoch):
        return 'router: query time'
    previous, old = [], None
    for r in rides:
        valid = list(witnesses(net, r))
        if not valid:
            return 'builder/source: no GTFS witness for line, dates, calls, times and flags'
        origin = net.lookup[r['calls'][0][0]]
        if old is not None:
            duration = 0 if origin == old else dict(net.walks(old)).get(origin)
            if duration is None:
                return 'builder: walk exceeds range'
            minimum = max(q.change, duration)
            if r['calls'][0][2] < arrival + minimum:
                return 'router: insufficient transfer'
            if not any(a.arrive+minimum <= b.leave for a in previous for b in valid):
                return 'v1 limit: rounding violates raw transfer time'
            diagnostics = set()
            valid = [b for b in valid if any(permitted(net, a, b, net.stops[old], net.stops[origin], minimum, diagnostics)
                                              for a in previous)]
            if not valid:
                where = 'same stop' if old == origin else 'walk'
                return f'v1 limit: GTFS {where} (required, available, scope) {sorted(diagnostics)}'
        elif not q.back:
            valid = [b for b in valid if b.leave >= q.epoch]
            if not valid:
                return 'builder: leaves before query'
        previous = valid
        old = net.lookup[r['calls'][-1][0]]
        arrival = r['calls'][-1][1]
    if q.back and not any(w.arrive <= q.epoch for w in previous):
        return 'v1 limit: rounding misses arrival deadline'
    return None

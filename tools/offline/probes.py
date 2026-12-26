# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Generate reproducible OD/time probes from the *source* population, including unserved pairs."""
from collections import defaultdict
from datetime import timedelta
import random

from oracle import Query, distance, start


def sample(net, count, seed):
    rng = random.Random(seed)
    busy = net.begin[1:] - net.begin[:-1]
    pool = defaultdict(list)
    # A bounded, random set of whole trips. Look at all calls, not just the first stop of a loop.
    for t in rng.sample(range(len(net.trips)), min(len(net.trips), 30000)):
        lo, hi = net.offset[t:t+2]
        a, b = net.stop[lo], net.stop[hi-1]
        span = distance(net.stops[a], net.stops[b])
        if net.trips[t].rail:
            pool['last-train'].append(t)
        if span >= 80000:
            pool['long'].append(t)
        if net.dep[hi-1] >= 86400:
            pool['overnight'].append(t)
        if net.dep[lo] >= 21*3600 or net.dep[lo] < 5*3600:
            pool['night'].append(t)
        if net.trips[t].tag.startswith('eu-'):
            zones = {net.stops[s].zone for s in net.stop[lo:hi]} - {''}
            if len(zones) > 1:
                pool['border'].append(t)
        if len(set(net.stop[lo:hi])) < hi-lo:
            pool['repeated'].append(t)
        if max(busy[a], busy[b]) >= 100 and span < 15000:
            pool['urban'].append(t)
        if min(busy[a], busy[b]) <= 12:
            pool['rural'].append(t)
        if net.flags[lo] & 1 or net.flags[hi-1] & 2 or any(net.flags[lo+1:hi-1]):
            pool['restricted'].append(t)
        pool['random'].append(t)
    transition = {i for i, d in enumerate(net.dates)
                  if start(net.zone, d)-start(net.zone, d-timedelta(days=1)) != 86400}
    kinds = [s for s in ('urban', 'rural', 'long', 'border', 'overnight', 'night', 'restricted',
                          'repeated', 'random') if pool[s]] + ['transfer', 'disconnected', 'exception', 'last']
    if transition:
        kinds.append('DST')
    # Keep the initial 300 pilot probes reproducible. Supplement them with targeted
    # cases including last trains and blocked calls, also used in the short weekly run.
    focused = kinds + (['last-train'] if pool['last-train'] else [])
    seen = set()
    for attempt in range(count * 50):
        target = count < 300 or len(seen) >= 299
        categories = focused if target else kinds
        kind = categories[attempt % len(categories)]
        t = rng.choice(pool.get(kind) or pool['random'])
        lo, hi = net.offset[t:t+2]
        service = net.services[net.trips[t].service]
        day = rng.choice(list(service))
        if kind in ('DST', 'exception'):
            choices = transition if kind == 'DST' else (net.exceptions.get(net.trips[t].service)
                                                       if target else net.exception_dates)
            if not choices:
                continue
            day = rng.choice(sorted(choices))
        a, b = lo, hi - 1
        if not target and kind in ('random', 'repeated', 'restricted', 'transfer', 'disconnected'):
            a = rng.randrange(lo, hi-1)
            b = rng.randrange(a+1, hi)
        elif target and kind == 'restricted':
            blocked = [(j, hi-1) for j in range(lo, hi-1) if net.flags[j] & 1]
            blocked.extend((lo, j) for j in range(lo+1, hi) if net.flags[j] & 2)
            a, b = rng.choice(blocked)
        elif target and kind == 'border':
            local = [c for c in range(lo, hi) if net.stops[net.stop[c]].zone == net.zone]
            foreign = [c for c in range(lo, hi) if net.stops[net.stop[c]].zone not in ('', net.zone)]
            if not local or not foreign:
                continue
            a, b = sorted((rng.choice(local), rng.choice(foreign)))
        elif kind == 'repeated':
            ids = net.stop[lo:hi]
            c = rng.choice([j for j in range(lo, hi) if ids.count(net.stop[j]) > 1])
            a, b = (c, hi-1) if net.stop[c] != net.stop[hi-1] else (lo, c)
            if net.stop[a] == net.stop[b]:
                ends = [j for j in range(lo, hi) if net.stop[j] != net.stop[c]]
                if not ends:
                    continue
                a, b = sorted((rng.choice(ends), c))
        elif kind in ('random', 'transfer', 'disconnected'):
            a = rng.randrange(lo, hi-1)
            b = rng.randrange(a+1, hi)
        origin, dest = net.stop[a], net.stop[b]
        back = bool(rng.getrandbits(1))
        changes = rng.choice([1, 2, 3, 6])
        target_time = net.arr[b] if back else net.dep[a]
        base = service.get(day, start(net.zone, net.dates[day]))
        if kind == 'transfer':
            back = False
            target_time = net.dep[a]
            candidates = [dest] + [s for s, _ in net.walks(dest)]
            via = rng.choice(candidates)
            c = int(net.by_stop[rng.randrange(int(net.begin[via]), int(net.begin[via+1]))])
            end = net.offset[net.owner[c]+1]
            if c+1 >= end:
                continue
            dest = net.stop[rng.randrange(c+1, end)]
            kind = 'walk' if via != net.stop[b] else 'same-stop'
        elif kind == 'disconnected':
            dest = rng.choice(net.stop)
            changes = 1
        elif kind in ('last', 'last-train'):
            last = max(((net.dep[c] + net.services[net.trips[net.owner[c]].service][day], int(c))
                        for c in net.by_stop[net.begin[origin]:net.begin[origin+1]]
                        if (kind == 'last' or net.trips[net.owner[c]].rail)
                        and day in net.services[net.trips[net.owner[c]].service]
                        and c+1 < net.offset[net.owner[c]+1] and not net.flags[c] & 1), default=None)
            if last is None:
                continue
            back, base, target_time = False, last[0], 0
            if target:
                dest = net.stop[net.offset[net.owner[last[1]]+1]-1]
        if origin == dest:
            continue
        lead = 0 if kind == 'last-train' else rng.choice([0, 60, 300, 900, 1800, 3600])
        epoch = base + target_time + (lead if back else -lead)
        if not seen:
            # Beyond even a multi-day service. A negative probe must never be treated as evidence of coverage.
            yield 'expired', Query(origin, dest, start(net.zone, net.dates[-1]) + 10*86400)
            if count == 1:
                return
        q = Query(origin, dest, int(epoch), back, rng.choice([60, 120, 300]), changes)
        if q not in seen:
            seen.add(q)
            yield kind, q
        if len(seen) == count-1:
            return
    raise ValueError(f'only {len(seen)} distinct probes for {count} requested')

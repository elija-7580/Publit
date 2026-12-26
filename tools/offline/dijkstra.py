# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Time-dependent Dijkstra on individual GTFS calls. Also runs uncompiled."""
from heapq import heappush, heappop

import numpy as np


def earliest(q, walks, stop, arr, dep, flags, offset, owner, by_stop, begin, service, bases):
    # Settled vertices are (stop, rides used, ready to board / just alighted).
    # In particular, never chain walks. No line grouping or FIFO assumption between trips.
    reverse = q.back
    origin, target = (q.destination, q.origin) if reverse else (q.origin, q.destination)
    budget = q.transfers + 1
    infinity = 1 << 60
    sign = -1 if reverse else 1
    best = infinity
    queue = [(sign * q.epoch, 0, origin, 1)]
    seen = np.full((2, len(begin)-1, budget+1), infinity, dtype=np.int64)
    pending = np.full((len(begin)-1, budget+1), infinity, dtype=np.int64)
    while queue:
        when, used, here, ready = heappop(queue)
        if when >= best:
            break
        if not ready and here == target:
            return sign * when
        if used == budget or seen[ready, here, used] <= when:
            continue
        for n in range(used, budget+1):
            if seen[ready, here, n] > when:
                seen[ready, here, n] = when
        if not ready:
            heappush(queue, (when + q.change, used, here, 1))
            for other, seconds in walks(here):
                at = when + max(seconds, q.change)
                if at < best and at < seen[1, other, used]:
                    heappush(queue, (at, used, other, 1))
            continue
        for p in range(begin[here], begin[here+1]):
            call = by_stop[p]
            if flags[call] & (2 if reverse else 1):
                continue
            trip = owner[call]
            # Among repetitions of this *one* trip all relative call times are identical.
            base = infinity
            board = -arr[call] if reverse else dep[call]
            for d in range(bases.shape[1]):
                instant = bases[service[trip], d] * sign
                if instant and instant + board >= when and instant < base:
                    base = instant
            if base == infinity or base + board >= best:
                continue
            j = call + sign
            end = offset[trip]-1 if reverse else offset[trip+1]
            while j != end:
                at = base + (-dep[j] if reverse else arr[j])
                if at >= best:
                    break
                if not flags[j] & (1 if reverse else 2):
                    other = stop[j]
                    if other == target:
                        best = at
                    elif used+1 < budget and at < pending[other, used+1]:
                        pending[other, used+1] = at
                        heappush(queue, (at, used+1, other, 0))
                j += sign
    return None if best == infinity else sign * best

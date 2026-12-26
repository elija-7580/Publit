# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Run the two production routers over identical exact-stop queries, once per pack and mode."""
from __future__ import annotations

from base64 import b64encode
import json
import math
import os
from pathlib import Path
import sys
import subprocess
from tempfile import NamedTemporaryFile, TemporaryFile
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from oracle import Network, Query


def _run(command, batch, count):
    # File descriptors instead of pipes: a country can produce more than a pipe buffer of calls.
    # On Linux a direct wait4 can include the Python parent's high-water mark before exec.
    # GNU time launches the runner from a small fresh process. Include reader startup, mapped
    # timetable and runtime in RSS, but only lookup and routing in latency.
    with TemporaryFile() as src, TemporaryFile() as dst:
        src.write(batch)
        src.seek(0)
        if sys.platform == 'linux':
            with NamedTemporaryFile() as memory:
                subprocess.run(['/usr/bin/time', '-f', '%M', '-o', memory.name, *command],
                               stdin=src, stdout=dst, check=True)
                rss = int(memory.read()) / 1024
        else:
            pid = os.posix_spawn(command[0], command, os.environ, file_actions=[
                (os.POSIX_SPAWN_DUP2, src.fileno(), 0), (os.POSIX_SPAWN_DUP2, dst.fileno(), 1)])
            _, status, usage = os.wait4(pid, 0)
            if status:
                raise RuntimeError(f'{command[0]} exited with {os.waitstatus_to_exitcode(status)}')
            rss = usage.ru_maxrss / 1024**2
        dst.seek(0)
        rows = [json.loads(line) for line in dst]
    if len(rows) != count:
        raise ValueError(f'{command[0]} returned {len(rows)} rows for {count} queries')
    for i, row in enumerate(rows):
        if not isinstance(row.get('journeys'), list) or not math.isfinite(row['ms']) or row['ms'] < 0:
            raise ValueError(f'{command[0]} invalid result at row {i+1}')
    times = sorted(row['ms'] for row in rows)  # Timed inside each runner, excluding startup and JSON.
    return rows, {
        'p50_ms': times[math.ceil(count * .50) - 1],
        'p95_ms': times[math.ceil(count * .95) - 1],
        'max_ms': times[-1],
        'over_3s': sum(t > 3000 for t in times),
        'rss_mib': round(rss, 2),
    }


def measure(runners: Path, unpacked: Path, net: Network, queries: list[Query], pages: bool = False, full: bool = False):
    """Return full JSON rows and nearest-rank latency statistics by platform. pages=True times list()."""
    if sys.platform not in ('linux', 'darwin'):
        raise RuntimeError('RSS units supported only on Linux and macOS')
    if not queries:
        raise ValueError('empty benchmark')

    def encoded(i):
        return b64encode(net.stops[i].key.encode()).decode('ascii')

    batch = ''.join(f'{encoded(q.origin)}\t{encoded(q.destination)}\t{q.epoch}\t{int(q.back)}\t'
                    f'{q.change}\t{q.transfers}\n' for q in queries).encode('ascii')
    results, metrics = {}, {}
    for platform in ('swift', 'kotlin'):
        command = [str(runners / (platform + '-router')), str(unpacked)]
        if pages:
            command.append('--full-list' if full else '--list')
        results[platform], metrics[platform] = _run(command, batch, len(queries))
    return results, metrics

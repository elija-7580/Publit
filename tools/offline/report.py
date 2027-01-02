# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Build a country table from audit JSON. Never replace unavailable measurements with zeroes."""
from argparse import ArgumentParser
import json
from pathlib import Path


def pair(metrics, key):
    return ' / '.join(f'{metrics[p][key]:.1f}' for p in ('swift', 'kotlin'))


def table(reports):
    yield '| Country | Queries | Exact | Both empty¹ | Invalid² | Missing | Slower | Rounded | Other | Search p95 ms | Page p95 ms | Peak RSS MiB |'
    yield '|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|'
    for area in json.loads(Path(__file__).with_name('areas.json').read_text())['areas']:
        name = area['name']
        path = reports / (area['id'] + '.json')
        if not path.is_file():
            yield '| ' + name + ' | unavailable |' + ' — |'*10
            continue
        row = json.loads(path.read_text())
        if row['area'] != area['id'] or row['os'] != 'Linux':
            raise ValueError(f'not a Linux result for {name}')
        stats = row['stats']
        counts = [stats.get(key, 0) for key in ('agree', 'false', 'missing', 'slower', 'rounded')]
        rest = row['count'] - sum(counts)
        counts.insert(1, row['reasons'].get('no service', 0))
        mem = {p: {'peak': max(row[k][p]['rss_mib'] for k in ('timings', 'page_timings'))}
               for p in ('swift', 'kotlin')}
        cells = [name, row['count'], *counts, rest, pair(row['timings'], 'p95_ms'),
                 pair(row['page_timings'], 'p95_ms'), pair(mem, 'peak')]
        yield '| ' + ' | '.join(map(str, cells)) + ' |'
    yield ''
    yield '¹ Subset of Exact. An empty result counts as exact only if the independent search also found no route.'
    yield ''
    yield '² Queries with at least one invalid journey on either platform, including page samples. This outcome takes priority.'
    yield ''
    yield 'Times and memory are Swift / Kotlin. Other includes platform differences or a result beating the reference.'


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('reports', type=Path)
    args = parser.parse_args()
    print('\n'.join(table(args.reports)))

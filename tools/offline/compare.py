# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Audit a newly built country against exactly the GTFS zips in its build cache. No network."""
import argparse
from collections import Counter
from copy import copy
from datetime import date
import fnmatch
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import platform
import tempfile
import unicodedata
import zlib

import numpy as np

from measure import measure
from oracle import Network, distance
from probes import sample
from validate import invalid, witnesses


def source_network(area, first, days, cache):
    net = Network(first, days, area['timezone'])
    unmatched = []
    inputs = json.loads((cache / (area['id'] + '.inputs.json')).read_text())
    loaded = set()
    for feed in area['feeds']:
        if feed.get('reader'):
            raise ValueError('raw GTFS oracle needs an independent reader for ' + feed['file'])
        pattern = unicodedata.normalize('NFC', feed['file']) + '.gtfs.zip'
        prefix = 'own-' if 'url' in feed else ''
        files = sorted(p for p in cache.glob('*.gtfs.zip') if fnmatch.fnmatchcase(p.name, prefix + pattern))
        if not files:
            unmatched.append(feed['file'])
        for path in files:
            if path.name not in inputs:
                unmatched.append(path.name)
                continue
            with path.open('rb') as raw:
                if hashlib.file_digest(raw, 'sha256').hexdigest() != inputs[path.name]:
                    raise ValueError(f'GTFS changed after build: {path.name}')
            loaded.add(path.name)
            tag = path.name.removeprefix(prefix).removesuffix('.gtfs.zip').replace('_', '-', 1)
            net.read(path, tag, feed.get('zone'))
    if loaded != set(inputs):
        raise ValueError('missing or unmatched cached GTFS inputs')
    net.index()
    return net, unmatched


def classify(net, q, rows, expected):
    if rows[0]['journeys'] != rows[1]['journeys'] or rows[0]['missing_stops'] != rows[1]['missing_stops']:
        return 'divergent', 'router: platform disagreement'
    journeys = rows[0]['journeys']
    if not journeys:
        if expected is None:
            return 'agree', 'no service'
        return 'missing', ('v1: absent exact stop ID' if rows[0]['missing_stops'] else
                           'investigate: reachability, copies or walk limit')
    actual = max(j['departure'] for j in journeys) if q.back else min(j['arrival'] for j in journeys)
    if actual == expected:
        return 'agree', 'optimum'
    if expected is not None and 0 < expected-actual < 10:
        for j in journeys:
            if j['departure' if q.back else 'arrival'] != actual:
                continue
            edge = j['rides'][0 if q.back else -1]
            if any((w.leave if q.back else w.arrive) == expected for w in witnesses(net, edge)):
                return 'rounded', 'v1: 10 second profile'
    if expected is None or (actual > expected if q.back else actual < expected):
        return 'unexpected', 'reference or pack: better than GTFS optimum'
    return 'slower', 'investigate: optimum, copies or walk limit'


def rounded_source(net):
    """For diagnosis only. Change one variable in a copy of the raw GTFS graph.
    A trip's first departure remains exact. Never use rounded times to validate a connection."""
    diagnostic = copy(net)
    origins = np.frombuffer(net.offset, dtype=np.int32)
    departures = np.frombuffer(net.dep, dtype=np.int32)
    for field in ('arr', 'dep'):
        values = np.frombuffer(getattr(net, field), dtype=np.int32).copy()
        for i in range(0, len(values), 250000):
            block = values[i:i+250000]
            first = departures[origins[net.owner[i:i+250000]]]
            block -= (block-first) % 10
        setattr(diagnostic, field, values)
    return diagnostic


def limited_walks(net):
    """Diagnostic counterfactual on GTFS stops. Leave the actual oracle and validation untouched."""
    limited = copy(net)

    @lru_cache(maxsize=50000)
    def nearest(i):
        s = net.stops[i]
        choices = sorted((distance(s, net.stops[j]), j) for j, _ in net.walks(i))
        return {j for d, j in choices[:24] if d <= 500}

    def retained(i, j):
        if i == j or (net.stops[i].parent and net.stops[i].parent == net.stops[j].parent):
            return True
        return j in nearest(i) or i in nearest(j)

    @lru_cache(maxsize=50000)
    def changes(i, back):
        return [(j, seconds) for j, seconds in net.changes(i, back) if retained(i, j)]

    limited.changes = changes
    return limited


def audit(net, queries, runners, pack, pages, first_pages=False):
    native, timings = measure(runners, pack, net, queries)
    # Cover the full batch, including targeted cases at the end. Include an expired file and
    # at least one successful query if there is one, even when both platforms lose every page.
    selected = list(map(int, np.linspace(0, len(queries)-1, min(pages, len(queries)), dtype=int)))
    if first_pages:
        selected = list(range(min(pages, len(queries))))
    elif not any(native['swift'][i]['journeys'] for i in selected):
        selected[-1] = next((i for i, row in enumerate(native['swift']) if row['journeys']), selected[-1])
    page_batch, page_timings = measure(runners, pack, net, [queries[i] for i in selected], pages=True)
    page_results = {name: dict(zip(selected, rows, strict=True)) for name, rows in page_batch.items()}
    # The wall-clock budget can shorten one page. Only attribute this to latency when
    # the complete deterministic pages agree and the short pages really are subsets.
    differing = [i for i in selected
                 if page_results['swift'][i]['journeys'] != page_results['kotlin'][i]['journeys']]
    full = {}
    if differing:
        complete, _ = measure(runners, pack, net, [queries[i] for i in differing], pages=True, full=True)
        for k, i in enumerate(differing):
            full[i] = {p: complete[p][k]['journeys'] for p in complete}
    rounded = limited = combined = None
    stats, reasons, discrepancies = Counter(), Counter(), []
    for i, q in enumerate(queries):
        expected = net.solve(q)
        rows = [native[p][i] for p in ('swift', 'kotlin')]
        result, reason = classify(net, q, rows, expected)
        if expected is not None:
            stats['reachable'] += 1
        errors = set()
        for platform_name, row in zip(('swift', 'kotlin'), rows):
            for j in row['journeys']:
                issue = invalid(net, q, j)
                stats['checked'] += 1
                if issue:
                    stats[platform_name+'_invalid'] += 1
                    errors.add(issue)
            if i in page_results[platform_name]:
                if row['journeys'] and not page_results[platform_name][i]['journeys']:
                    stats[platform_name+'_empty_page'] += 1
                    result, reason = 'divergent', 'router: empty page despite successful search'
                for j in page_results[platform_name][i]['journeys']:
                    issue = invalid(net, q, j)
                    stats['page_checked'] += 1
                    if issue:
                        stats[platform_name+'_page_invalid'] += 1
                        errors.add(issue)
        if i in full:
            stats['page_differences'] += 1
            for p, journeys in full[i].items():
                for j in journeys:
                    issue = invalid(net, q, j)
                    if issue:
                        stats[p+'_full_page_invalid'] += 1
                        errors.add(issue)
            if (full[i]['swift'] != full[i]['kotlin'] or any(
                    j not in full[i][p] for p in full[i] for j in page_results[p][i]['journeys'])):
                result, reason = 'divergent', 'router: page disagreement beyond time budget'
            else:
                stats['time_limited_pages'] += 1
        if errors:
            result, reason = 'false', ', '.join(sorted(errors))
        if reason.startswith('investigate:'):
            if rounded is None:
                rounded = rounded_source(net)
            actual = (max((j['departure'] for j in rows[0]['journeys']), default=None) if q.back else
                      min((j['arrival'] for j in rows[0]['journeys']), default=None))
            if rounded.solve(q) == actual:
                reason = 'v1: result reproduced by applying only 10 s rounding to GTFS'
            else:
                if limited is None:
                    limited = limited_walks(net)
                    combined = copy(rounded)
                    combined.changes = limited.changes
                if limited.solve(q) == actual:
                    reason = 'v1: result reproduced by limiting footpaths to 24 neighbours'
                elif combined.solve(q) == actual:
                    reason = 'v1: result reproduced by 24 neighbours plus 10 s rounding'
                else:
                    reason = 'unresolved: ' + result
        stats[result] += 1
        reasons[reason] += 1
        if result != 'agree':
            discrepancies.append(dict(index=i, result=result, reason=reason, expected=expected,
                                      native=[[j['departure'], j['arrival']] for j in rows[0]['journeys']]))
    return dict(count=len(queries), stats=stats, reasons=reasons, timings=timings,
                pages=len(selected), page_indices=selected, page_timings=page_timings, discrepancies=discrepancies)


def unsafe(stats):
    return not stats.get('checked') or not stats.get('reachable') or any(
        stats.get(k) for k in ('false', 'divergent', 'unexpected', 'swift_empty_page', 'kotlin_empty_page'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--entry', type=Path, required=True)
    parser.add_argument('--cache', type=Path, required=True)
    parser.add_argument('--runners', type=Path, required=True)
    parser.add_argument('--report', type=Path, required=True)
    parser.add_argument('--count', type=int, default=300)
    parser.add_argument('--pages', type=int, default=20)
    parser.add_argument('--first-pages', action='store_true',
                        help='replay the original benchmark page indices instead of spanning the batch')
    parser.add_argument('--seed', type=int, default=20261226)
    args = parser.parse_args()
    if args.count < 2 or args.pages < 1:
        parser.error('need at least two queries and a page')
    entry = json.loads(args.entry.read_text())
    areas = json.loads(Path(__file__).with_name('areas.json').read_text())['areas']
    area = next(a for a in areas if a['id'] == entry['id'])
    first = date.fromisoformat(entry['firstDay'])
    net, unmatched = source_network(area, first, entry['days'], args.cache)
    cases = list(sample(net, args.count, args.seed))
    with tempfile.TemporaryDirectory() as folder:
        pack = Path(folder) / 'candidate.timetable'
        data = zlib.decompress(args.entry.with_name(entry['file']).read_bytes(), -15)
        if hashlib.sha256(data).hexdigest() != entry['sha256']:
            raise ValueError('candidate checksum mismatch')
        pack.write_bytes(data)
        del data
        report = audit(net, [q for kind, q in cases], args.runners, pack, args.pages, args.first_pages)
    report.update(area=area['id'], first=entry['firstDay'], days=entry['days'], lookback=net.lookback, seed=args.seed, sha256=entry['sha256'],
                  os=platform.system(), skipped=net.skipped, unmatched=unmatched,
                  kinds=Counter(k for k, _ in cases), arrive_by=sum(q.back for _, q in cases))
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2))
    print('ORACLE_RESULT', json.dumps({k: v for k, v in report.items() if k != 'discrepancies'}))
    stats = report['stats']
    if unsafe(stats):
        raise SystemExit('Unsafe or inconclusive result, do not publish')


if __name__ == '__main__':
    main()

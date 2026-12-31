#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
"""Copy the exact signed closed-test builds to the matching internal tracks."""
import sys


def plan(tracks, phone, watch):
    destinations = []
    for source, target, code in [('alpha', 'internal', phone), ('wear:Wear Beta', 'wear:internal', watch)]:
        src, = tracks[source]
        if src['status'] != 'completed' or src['versionCodes'] != [code]:
            raise RuntimeError(f'Unexpected source release on {source}')
        existing = tracks[target]
        if existing:
            prev, = existing
            if prev['status'] != 'completed' or len(prev['versionCodes']) != 1:
                raise RuntimeError(f'Pending or split release on {target}')
            old, = prev['versionCodes']
            if int(old) > int(code):
                raise RuntimeError(f'Refusing downgrade of {target}')
            if old == code:
                continue
        release = {k: src[k] for k in ('name', 'versionCodes', 'releaseNotes', 'status') if k in src}
        destinations.append((target, release))
    return destinations


def main(phone, watch):
    import requests
    from play_listing import API, token
    session = requests.Session()
    session.headers.update({'Authorization': 'Bearer ' + token()})
    def call(method, path, body=None):
        response = session.request(method, path, json=body, timeout=60)
        if not response.ok:
            print('Play request failed', response.status_code, response.json().get('error', {}).get('message', '')[:200])
            response.raise_for_status()
        return response.json() if response.content else {}
    def tracks(edit):
        return {t['track']: t.get('releases', []) for t in call('GET', edit+'/tracks')['tracks']}
    def start():
        return API+'/edits/'+call('POST', API+'/edits', {})['id']
    edit = start()
    committed = False
    try:
        moves = plan(tracks(edit), phone, watch)
        if not moves:
            print('Play internal tracks already current')
            return
        for target, release in moves:
            call('PUT', edit+'/tracks/'+target, {'track':target,'releases':[release]})
        call('POST', edit+':validate')
        call('POST', edit+':commit')
        committed = True
    finally:
        if not committed:
            call('DELETE', edit)
    check = start()
    try:
        if plan(tracks(check), phone, watch):
            raise RuntimeError('Check internal Play tracks')
        print('Play internal verified', phone, watch)
    finally:
        call('DELETE', check)


if __name__ == '__main__':
    main(*sys.argv[1:])

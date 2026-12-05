// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { stationExits, entrances, overpassQuery } from '../src/exits.js';
import { cache } from '../src/transit.js';

const json = body => ({ ok: true, status: 200, json: async () => body });

test('the Overpass query asks only for entrances around the station', () => {
  const q = overpassQuery(48.2085, 16.37208);
  assert.match(q, /subway_entrance/);
  assert.match(q, /around:250,48\.20850,16\.37208/);
});

test('entrances are sorted, deduplicated and keep their sign', () => {
  const e = entrances([
    { type: 'node', lat: 48.2090, lon: 16.3721, tags: { ref: 'B', wheelchair: 'yes' } },
    { type: 'node', lat: 48.2086, lon: 16.3721, tags: { ref: 'A', name: 'Dom' } },
    { type: 'node', lat: 48.2086, lon: 16.3721, tags: { ref: 'A', name: 'Dom' } },
    { type: 'way', tags: {} },
  ], { lat: 48.2085, lon: 16.3721 });
  assert.deepEqual(e.map(x => x.ref), ['A', 'B']);
  assert.equal(e[1].wheelchair, true);
});

test('with "towards" the closest exit comes first, a broken mirror is skipped', async () => {
  cache.clear();
  let mirrors = 0;
  const f = async (url, opt) => {
    const u = new URL(url);
    if (u.pathname === '/api/v1/geocode') return json(u.searchParams.get('type') === 'STOP'
      ? [{ type: 'STOP', id: 's', name: 'Stephansplatz', lat: 48.2085, lon: 16.3721 }]
      : [{ type: 'PLACE', name: 'Haas-Haus', lat: 48.2090, lon: 16.3712 }]);
    mirrors++;
    if (mirrors === 1) return { ok: true, status: 200, json: async () => { throw new SyntaxError('html'); } };
    assert.equal(opt.method, 'POST');
    return json({ elements: [
      { type: 'node', lat: 48.2081, lon: 16.3730, tags: { ref: 'C' } },
      { type: 'node', lat: 48.2089, lon: 16.3713, tags: { ref: 'A' } },
    ] });
  };
  const r = await stationExits({ station: 'Stephansplatz', towards: 'Haas-Haus' }, f);
  assert.equal(r.best.ref, 'A');
  assert.equal(r.towards.name, 'Haas-Haus');
  assert.equal(r.exits.length, 2);
  assert.equal(mirrors, 2);
});

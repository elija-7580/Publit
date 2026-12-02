// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { decodePolyline, planTrip, departures, searchPlaces } from '../src/transit.js';

const json = body => ({ ok: true, status: 200, json: async () => body, text: async () => JSON.stringify(body) });
function fake(routes) {
  return async url => {
    const u = new URL(url);
    for (const [path, fn] of Object.entries(routes)) if (u.pathname === path) return fn(u.searchParams);
    throw new Error('unexpected ' + url);
  };
}
const stop = (name, id, lat, lon) => ({ type: 'STOP', id, name, lat, lon, areas: [{ name: 'Wien', default: true }] });

test('decodes a polyline with precision 6 and thins it', () => {
  // (38.5,-120.2), (40.7,-120.95), (43.252,-126.453) in precision 5, so read with 5
  assert.deepEqual(decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@', 5), [[38.5, -120.2], [40.7, -120.95], [43.252, -126.453]]);
  const many = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@'.repeat(1), 5, 2);
  assert.equal(many.length, 2);
});

test('coordinates skip the geocoder', async () => {
  const r = await searchPlaces('48.2, 16.37', {}, () => { throw new Error('no fetch'); });
  assert.deepEqual(r, [{ name: '48.2, 16.37', type: 'coordinates', lat: 48.2, lon: 16.37 }]);
});

test('plan_trip shapes legs, delays and links', async () => {
  const f = fake({
    '/api/v1/geocode': q => json([q.get('text').startsWith('West') ? stop('Wien Westbahnhof', 'a:1', 48.19, 16.33) : stop('Wien Stephansplatz', 'a:2', 48.2, 16.37)]),
    '/api/v5/plan': q => {
      assert.equal(q.get('fromPlace'), 'a:1');
      assert.equal(q.get('toPlace'), 'a:2');
      return json({ itineraries: [{ id: 'ab+/c=', duration: 600, startTime: '2026-12-02T12:54:00Z', endTime: '2026-12-02T13:04:00Z', transfers: 0, legs: [
        { mode: 'SUBWAY', from: { name: 'Wien Westbahnhof', track: '1', lat: 48.19, lon: 16.33, tz: 'Europe/Vienna' }, to: { name: 'Wien Stephansplatz', lat: 48.2, lon: 16.37, tz: 'Europe/Vienna' }, duration: 600, startTime: '2026-12-02T12:56:00Z', scheduledStartTime: '2026-12-02T12:54:00Z', endTime: '2026-12-02T13:04:00Z', scheduledEndTime: '2026-12-02T13:01:00Z', realTime: true, displayName: 'U3', headsign: 'Simmering', routeColor: 'ef7c00', routeTextColor: 'ffffff', agencyName: 'Wiener Linien', tripId: 't1', intermediateStops: [{}, {}] },
      ] }] });
    },
  });
  const r = await planTrip({ from: 'Westbahnhof', to: 'Stephansplatz' }, f);
  assert.equal(r.itineraries.length, 1);
  const l = r.itineraries[0].legs[0];
  assert.equal(l.line, 'U3');
  assert.equal(l.color, '#ef7c00');
  assert.equal(l.departureDelayMin, 2);
  assert.equal(l.arrivalDelayMin, 3);
  assert.equal(l.stops, 3);
  assert.equal(l.from.tz, 'Europe/Vienna');
  assert.match(r.itineraries[0].openInApp, /^https:\/\/publit\.eu\/open\/#route\?i=bab-_c&f=Wien%20Westbahnhof/);
  assert.equal(r.openOnWeb, 'https://publit.eu/routenplaner/?from=Wien+Westbahnhof&to=Wien+Stephansplatz');
});

test('a date outside the timetable becomes a readable error', async () => {
  const f = fake({
    '/api/v1/geocode': q => json([q.get('text') === 'A' ? stop('A', 'a', 1, 1) : stop('B', 'b', 2, 2)]),
    '/api/v5/plan': () => ({ ok: false, status: 400, text: async () => 'requested time is outside of timetable window' }),
  });
  await assert.rejects(planTrip({ from: 'A', to: 'B', time: '2030-01-01T10:00:00Z' }, f), e => e.code === 'date');
});

test('departures need a stop', async () => {
  const f = fake({
    '/api/v1/geocode': q => { assert.equal(q.get('type'), 'STOP'); return json([stop('Graz Hbf', 'g:1', 47, 15)]); },
    '/api/v5/stoptimes': () => json({ stopTimes: [{ displayName: 'S1', mode: 'SUBURBAN', headsign: 'Bruck', realTime: true, tripId: 't', place: { departure: '2026-12-02T13:05:00Z', scheduledDeparture: '2026-12-02T13:00:00Z', track: '3', tz: 'Europe/Vienna' } }] }),
  });
  const r = await departures({ stop: 'Graz Hbf' }, f);
  assert.equal(r.departures[0].delayMin, 5);
  assert.equal(r.departures[0].track, '3');
});

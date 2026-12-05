// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { decodePolyline, planTrip, departures, searchPlaces, nearbyStops, serviceAlerts, tripStatus, transitModes, collectAlerts, cache, planBudget } from '../src/transit.js';

beforeEach(() => { cache.clear(); planBudget.used = 0; });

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
    '/api/v6/plan': q => {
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
    '/api/v6/plan': () => ({ ok: false, status: 400, text: async () => 'requested time is outside of timetable window' }),
  });
  await assert.rejects(planTrip({ from: 'A', to: 'B', time: '2030-01-01T10:00:00Z' }, f), e => e.code === 'date');
});

test('departures need a stop', async () => {
  const f = fake({
    '/api/v1/geocode': q => { assert.equal(q.get('type'), 'STOP'); return json([stop('Graz Hbf', 'g:1', 47, 15)]); },
    '/api/v6/stoptimes': () => json({ stopTimes: [{ displayName: 'S1', mode: 'SUBURBAN', headsign: 'Bruck', realTime: true, tripId: 't', place: { departure: '2026-12-02T13:05:00Z', scheduledDeparture: '2026-12-02T13:00:00Z', track: '3', tz: 'Europe/Vienna' } }] }),
  });
  const r = await departures({ stop: 'Graz Hbf' }, f);
  assert.equal(r.departures[0].delayMin, 5);
  assert.equal(r.departures[0].track, '3');
});

const ride = (o = {}) => ({ mode: 'SUBWAY', from: { name: 'A', lat: 48.19, lon: 16.33, tz: 'Europe/Vienna' }, to: { name: 'B', lat: 48.2, lon: 16.37, tz: 'Europe/Vienna' }, duration: 600, startTime: '2026-12-02T12:56:00Z', scheduledStartTime: '2026-12-02T12:56:00Z', endTime: '2026-12-02T13:06:00Z', scheduledEndTime: '2026-12-02T13:06:00Z', displayName: 'U3', agencyName: 'Wiener Linien', tripId: 't1', ...o });

test('plan_trip sends filters, via, wheelchair and paging, and caches the answer', async () => {
  let plans = 0;
  const f = fake({
    '/api/v1/geocode': q => json([stop(q.get('text'), 'id:' + q.get('text'), { Salzburg: 47.8, Wien: 48.2, Linz: 48.3 }[q.get('text')], 16)]),
    '/api/v6/plan': q => {
      plans++;
      assert.equal(q.get('via'), 'id:Salzburg');
      assert.equal(q.get('maxTransfers'), '1');
      assert.equal(q.get('pedestrianProfile'), 'WHEELCHAIR');
      assert.equal(q.get('pageCursor'), 'LATER|1');
      assert.ok(!q.get('transitModes').split(',').includes('COACH'));
      assert.ok(q.get('transitModes').split(',').includes('RAIL'));
      return json({ itineraries: [{ duration: 600, startTime: '2026-12-02T12:56:00Z', endTime: '2026-12-02T13:06:00Z', transfers: 0, legs: [ride({ alerts: [{ headerText: 'Lift out of service', descriptionText: 'At B' }] })] }], nextPageCursor: 'LATER|2', previousPageCursor: 'EARLIER|0' });
    },
  });
  const args = { from: 'Wien', to: 'Linz', via: ['Salzburg'], excludeModes: ['coach'], maxTransfers: 1, wheelchair: true, pageCursor: 'LATER|1', time: '2026-12-02T13:50:00+01:00' };
  const r = await planTrip(args, f);
  assert.equal(r.laterCursor, 'LATER|2');
  assert.equal(r.earlierCursor, 'EARLIER|0');
  assert.equal(r.itineraries[0].alerts[0].header, 'Lift out of service');
  assert.deepEqual(r.itineraries[0].tickets.map(t => t.seller), ['Wiener Linien']);
  await planTrip(args, f);
  assert.equal(plans, 1, 'second identical question comes from the cache');
  assert.equal(planBudget.used, 1);
});

test('the daily routing budget stops planning with a helpful message', async () => {
  const f = fake({ '/api/v1/geocode': q => json([stop(q.get('text'), 'x' + q.get('text'), q.get('text') === 'A' ? 1 : 2, 1)]), '/api/v6/plan': () => json({ itineraries: [] }) });
  const old = planBudget.limit; planBudget.limit = 1;
  try {
    await planTrip({ from: 'A', to: 'B', time: '2026-12-02T10:00:00Z' }, f);
    await assert.rejects(planTrip({ from: 'A', to: 'B', time: '2026-12-02T11:00:00Z' }, f), e => e.code === 'budget' && /routenplaner/.test(e.message));
  } finally { planBudget.limit = old; }
});

test('transitModes maps groups and keeps RAIL only with all trains', () => {
  assert.equal(transitModes(), null);
  assert.equal(transitModes(['metro', 'tram']), 'SUBWAY,TRAM');
  assert.ok(!transitModes(null, ['long_distance_train']).split(',').includes('RAIL'));
  assert.ok(transitModes(['long_distance_train', 'regional_train']).split(',').includes('RAIL'));
  assert.throws(() => transitModes(['bus'], ['bus']), e => e.code === 'bad_request');
});

test('alerts are collected once each', () => {
  const a = { headerText: 'Works', descriptionText: 'Replacement buses', url: 'javascript:alert(1)' };
  const r = collectAlerts([{ alerts: [a] }, { alerts: [a, { headerText: '', descriptionText: '' }] }, null]);
  assert.equal(r.length, 1);
  assert.equal(r[0].url, undefined, 'only web links are passed on');
});

test('departures can be arrivals, filtered to one line, with alerts', async () => {
  const f = fake({
    '/api/v1/geocode': () => json([stop('Praterstern', 'p:1', 48.21, 16.39)]),
    '/api/v6/stoptimes': q => {
      assert.equal(q.get('arriveBy'), 'true');
      return json({ stopTimes: [
        { displayName: 'U1', mode: 'SUBWAY', tripId: 'a', tripFrom: { name: 'Leopoldau' }, place: { arrival: '2026-12-02T13:00:00Z', scheduledArrival: '2026-12-02T13:00:00Z', tz: 'Europe/Vienna' } },
        { displayName: 'U2', mode: 'SUBWAY', tripId: 'b', place: { arrival: '2026-12-02T13:02:00Z', scheduledArrival: '2026-12-02T13:00:00Z', track: '2', scheduledTrack: '1', tz: 'Europe/Vienna', alerts: [{ headerText: 'U2 short trips', descriptionText: '' }] } },
      ], nextPageCursor: 'N' });
    },
  });
  const r = await departures({ stop: 'Praterstern', arrivals: true, line: 'u 2' }, f);
  assert.equal(r.kind, 'arrivals');
  assert.deepEqual(r.departures.map(d => d.line), ['U2']);
  assert.equal(r.departures[0].trackChanged, true);
  assert.equal(r.alerts[0].header, 'U2 short trips');
  assert.equal(r.laterCursor, 'N');
});

test('nearby stops merge one station from several feeds and sort by distance', async () => {
  const f = fake({
    '/api/v6/map/stops': () => json([
      { name: 'Far', stopId: 'f', lat: 48.2125, lon: 16.3721, modes: ['BUS'] },
      { name: 'Stephansplatz', stopId: 's1', lat: 48.2086, lon: 16.3721, modes: ['SUBWAY'] },
      { name: 'Stephansplatz', stopId: 's2', lat: 48.2087, lon: 16.3722, modes: ['BUS'] },
      { name: 'Outside', stopId: 'o', lat: 48.25, lon: 16.3721 },
    ]),
  });
  const r = await nearbyStops({ place: '48.2085,16.3721', radius: 500 }, f);
  assert.deepEqual(r.stops.map(s => s.name), ['Stephansplatz', 'Far']);
  assert.deepEqual(r.stops[0].modes.sort(), ['BUS', 'SUBWAY']);
  assert.ok(r.stops[1].distanceM > 400 && r.stops[1].distanceM < 500);
});

test('service alerts list cancellations and big delays', async () => {
  const t = (line, dep, sched, extra = {}) => ({ displayName: line, mode: 'SUBURBAN', realTime: true, tripId: line + dep, headsign: 'X', ...extra, place: { departure: dep, scheduledDeparture: sched, tz: 'Europe/Berlin', ...(extra.place || {}) } });
  const f = fake({
    '/api/v1/geocode': () => json([stop('München Hbf', 'm:1', 48.14, 11.56)]),
    '/api/v6/stoptimes': () => json({ stopTimes: [t('S1', '2026-12-02T13:10:00Z', '2026-12-02T13:00:00Z'), t('S2', '2026-12-02T13:02:00Z', '2026-12-02T13:00:00Z'), t('S3', '2026-12-02T13:05:00Z', '2026-12-02T13:05:00Z', { tripCancelled: true })] }),
  });
  const r = await serviceAlerts({ stop: 'München Hbf' }, f);
  assert.deepEqual(r.delayed.map(d => d.line), ['S1']);
  assert.deepEqual(r.cancelled.map(d => d.line), ['S3']);
  assert.equal(r.checked, 3);
});

test('trip status finds where the ride is', async () => {
  const s = (name, arr, dep, lat) => ({ name, arrival: arr, departure: dep, scheduledArrival: arr, scheduledDeparture: dep, lat, lon: 16, tz: 'Europe/Vienna' });
  const f = fake({ '/api/v6/trip': () => json({ legs: [{ ...ride(), tripId: 'T', realTime: true,
    from: s('A', null, '2026-12-02T12:00:00Z', 48.0), intermediateStops: [s('B', '2026-12-02T12:10:00Z', '2026-12-02T12:11:00Z', 48.1)], to: s('C', '2026-12-02T12:20:00Z', null, 48.2) }] }) });
  const r = await tripStatus({ tripId: 'T' }, f, new Date('2026-12-02T12:15:30Z').getTime());
  assert.equal(r.state, 'running');
  assert.equal(r.nextStop, 'C');
  assert.deepEqual(r.progress.between, ['B', 'C']);
  assert.ok(r.progress.fraction > 0.4 && r.progress.fraction < 0.6);
  assert.deepEqual(r.stops.map(x => x.passed), [true, true, false]);
  const before = await tripStatus({ tripId: 'T' }, f, new Date('2026-12-02T11:00:00Z').getTime());
  assert.equal(before.state, 'not_started');
});

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { shopFor, ticketLinks, dbSearchUrl, operatorTickets, nationalRail } from '../src/tickets.js';
import { OPERATORS } from '../src/shops.js';

const leg = (operator, mode = 'REGIONAL_RAIL', o = {}) => ({ line: 'X', mode, operator, from: { name: 'München Hbf', tz: 'Europe/Berlin' }, to: { name: 'Augsburg Hbf', tz: 'Europe/Berlin' }, departure: '2026-12-24T07:30:00Z', ...o });

test('the most specific operator wins and "not in the network" means no shop', () => {
  assert.equal(shopFor('DB Regio AG S-Bahn München').name, 'MVV');
  assert.equal(shopFor('ÖBB-Personenverkehr AG').name, 'ÖBB');
  assert.equal(shopFor('Wiener Linien GmbH & Co KG').name, 'Wiener Linien');
  assert.equal(shopFor('Regionalbus, nicht in MVV integriert'), null);
  assert.equal(shopFor('Unknown Bus Company'), null);
});

test('all shop links are https on the operators own domains', () => {
  assert.ok(OPERATORS.length > 80);
  for (const [, url] of OPERATORS) assert.match(url, /^https:\/\//);
});

test('DB trains get a prefilled bahn.de search in local time', () => {
  const u = dbSearchUrl('München Hbf', 'Berlin Hbf', '2026-12-24T07:30:00Z', 'Europe/Berlin');
  assert.match(u, /^https:\/\/www\.bahn\.de\/buchung\/fahrplan\/suche#/);
  assert.match(u, /so=M%C3%BCnchen%20Hbf/);
  assert.match(u, /hd=2026-12-24T08:30:00/);
});

test('one link per operator, in order, search covers all rides of the operator', () => {
  const links = ticketLinks([
    leg('DB Regio AG Bayern'),
    { mode: 'WALK' },
    leg('DB Regio AG Bayern', 'REGIONAL_RAIL', { from: { name: 'Augsburg Hbf', tz: 'Europe/Berlin' }, to: { name: 'Ulm Hbf', tz: 'Europe/Berlin' } }),
    leg('Wiener Linien', 'SUBWAY'),
    leg('Tiny Local Bus', 'BUS'),
    leg('Some Rail Co', 'REGIONAL_RAIL', { from: { name: 'Graz', tz: 'Europe/Vienna' } }),
    leg('Feed Bus', 'BUS', { fareUrl: 'https://feedbus.example/fares' }),
  ]);
  assert.deepEqual(links.map(l => l.kind), ['search', 'shop', 'national_rail', 'fares', 'unknown']);
  assert.match(links[0].url, /zo=Ulm%20Hbf/);
  assert.equal(links[2].seller, 'ÖBB');
  assert.equal(links[4].operator, 'Tiny Local Bus');
});

test('national railway only for trains', () => {
  assert.equal(nationalRail('BUS', 'Europe/Paris'), null);
  assert.equal(nationalRail('REGIONAL_RAIL', 'Europe/Paris').name, 'SNCF Connect');
  assert.equal(nationalRail('SUBURBAN', 'Europe/London').name, 'National Rail');
});

test('ticket_links answers for an operator', () => {
  const r = operatorTickets({ operator: 'DB Fernverkehr AG', from: 'München Hbf', to: 'Berlin Hbf', date: '2026-12-24T07:30:00Z' });
  assert.equal(r.shop.name, 'DB');
  assert.match(r.search.url, /zo=Berlin%20Hbf/);
  assert.match(operatorTickets({ operator: 'Nobody' }).hint, /does not know/);
});

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { createServer, WIDGET_URI, MCP_APP_MIME, OPENAI_WIDGET_URI, OPENAI_MIME, tripText, runText } from '../src/server.js';

const CARD_TOOLS = ['departures', 'nearby_stops', 'plan_trip', 'service_alerts', 'station_exits', 'trip_status'];

async function connect() {
  const [a, b] = InMemoryTransport.createLinkedPair();
  const server = createServer(); await server.connect(a);
  const client = new Client({ name: 't', version: '1' }); await client.connect(b);
  return client;
}

test('lists the tools with the widget link and serves the widget', async () => {
  const client = await connect();
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map(t => t.name).sort(), [...CARD_TOOLS, 'search_places', 'ticket_links'].sort());
  for (const t of tools) {
    assert.equal(t.annotations.readOnlyHint, true, t.name);
    assert.equal(t.annotations.destructiveHint, false, t.name);
    assert.ok(t.description.length > 120, `${t.name} has a real description`);
    for (const [k, v] of Object.entries(t.inputSchema.properties || {})) if (k !== 'query') assert.ok(v.description, `${t.name}.${k} is described`);
    if (CARD_TOOLS.includes(t.name)) {
      assert.equal(t._meta.ui.resourceUri, WIDGET_URI, t.name);
      assert.equal(t._meta['openai/outputTemplate'], WIDGET_URI, t.name);
      assert.ok(t.outputSchema, t.name);
    } else assert.equal(t._meta, undefined, t.name);
  }
  const res = await client.readResource({ uri: WIDGET_URI });
  const html = res.contents[0].text;
  assert.equal(res.contents[0].mimeType, MCP_APP_MIME);
  assert.match(html, /ui\/initialize/);
  assert.doesNotMatch(html, /__PUBLIT_/, 'placeholders are filled');
  assert.match(html, /https:\/\/mcp\.publit\.eu\/assets/);
  assert.doesNotMatch(html, /<script[^>]+src=|<link[^>]+href="http/, 'nothing loads before the card runs');
  const csp = res.contents[0]._meta.ui.csp;
  assert.deepEqual(csp.connectDomains, ['https://tiles.openfreemap.org']);
  assert.ok(csp.resourceDomains.includes('https://mcp.publit.eu'));
  const oa = await client.readResource({ uri: OPENAI_WIDGET_URI });
  assert.equal(oa.contents[0].mimeType, OPENAI_MIME);
  assert.equal(oa.contents[0]._meta['openai/widgetDomain'], 'https://mcp.publit.eu');
  assert.deepEqual(oa.contents[0]._meta['openai/widgetCSP'].connect_domains, ['https://tiles.openfreemap.org']);
  const { resources } = await client.listResources();
  assert.deepEqual(resources.map(r => r.uri).sort(), [OPENAI_WIDGET_URI, WIDGET_URI].sort());
  await client.close();
});

test('ticket_links works without any network', async () => {
  const client = await connect();
  const r = await client.callTool({ name: 'ticket_links', arguments: { operator: 'Wiener Linien' } });
  assert.match(r.content[0].text, /shop\.wienerlinien\.at/);
  assert.equal(r.structuredContent.shop.name, 'Wiener Linien');
  await client.close();
});

test('bad input is refused before anything is asked upstream', async () => {
  const client = await connect();
  const r = await client.callTool({ name: 'plan_trip', arguments: { from: 'A', to: 'Wien', only_modes: ['rocket'] } });
  assert.equal(r.isError, true);
  await client.close();
});

test('text answers carry delays, alerts, tickets and attribution', () => {
  const l = { line: 'RJX', headsign: 'Salzburg', from: { name: 'Wien', track: '8', tz: 'Europe/Vienna' }, to: { name: 'Linz', tz: 'Europe/Vienna' }, departure: '2026-12-24T07:00:00Z', arrival: '2026-12-24T08:15:00Z', departureDelayMin: 4, arrivalDelayMin: 0 };
  const t = tripText({ from: { name: 'Wien' }, to: { name: 'Linz' }, openOnWeb: 'https://publit.eu/routenplaner/', itineraries: [{ departure: l.departure, arrival: l.arrival, durationMin: 75, transfers: 0, legs: [l], alerts: [{ header: 'Works near Melk' }], tickets: [{ seller: 'ÖBB', url: 'https://tickets.oebb.at/' }] }] });
  assert.match(t, /08:00 \+4/);
  assert.match(t, /platform 8/);
  assert.match(t, /Works near Melk/);
  assert.match(t, /ÖBB: https:\/\/tickets\.oebb\.at/);
  assert.match(t, /transitous\.org\/sources/);
  const r = runText({ line: 'S3', state: 'running', realTime: true, delayMin: 3, progress: { between: ['A', 'B'] }, stops: [{ name: 'A', departure: '2026-12-24T07:00:00Z', tz: 'Europe/Vienna', delayMin: 3 }], alerts: [] });
  assert.match(r, /between A and B; 3 min late/);
});

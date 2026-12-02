// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { createServer, WIDGET_URI, MCP_APP_MIME } from '../src/server.js';

test('lists the tools with the widget link and serves the widget', async () => {
  const [a, b] = InMemoryTransport.createLinkedPair();
  const server = createServer(); await server.connect(a);
  const client = new Client({ name: 't', version: '1' }); await client.connect(b);
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map(t => t.name).sort(), ['departures', 'plan_trip', 'search_places', 'trip_status']);
  const plan = tools.find(t => t.name === 'plan_trip');
  assert.equal(plan._meta.ui.resourceUri, WIDGET_URI);
  assert.equal(plan._meta['openai/outputTemplate'], WIDGET_URI);
  assert.equal(plan.annotations.readOnlyHint, true);
  assert.equal(tools.find(t => t.name === 'trip_status')._meta, undefined);
  const res = await client.readResource({ uri: WIDGET_URI });
  assert.equal(res.contents[0].mimeType, MCP_APP_MIME);
  assert.match(res.contents[0].text, /ui\/initialize/);
  assert.doesNotMatch(res.contents[0].text, /<script[^>]+src=|<link[^>]+href="http/);
  await client.close();
});

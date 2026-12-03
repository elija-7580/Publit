// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { createServer, WIDGET_URI, MCP_APP_MIME, OPENAI_WIDGET_URI, OPENAI_MIME } from '../src/server.js';

test('lists the tools with the widget link and serves the widget', async () => {
  const [a, b] = InMemoryTransport.createLinkedPair();
  const server = createServer(); await server.connect(a);
  const client = new Client({ name: 't', version: '1' }); await client.connect(b);
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map(t => t.name).sort(), ['departures', 'plan_trip', 'search_places', 'trip_status']);
  const plan = tools.find(t => t.name === 'plan_trip');
  assert.equal(plan._meta.ui.resourceUri, WIDGET_URI);
  assert.equal(plan._meta['openai/outputTemplate'], WIDGET_URI);
  assert.ok(plan.outputSchema);
  assert.equal(plan.annotations.readOnlyHint, true);
  assert.equal(tools.find(t => t.name === 'trip_status')._meta, undefined);
  const res = await client.readResource({ uri: WIDGET_URI });
  assert.equal(res.contents[0].mimeType, MCP_APP_MIME);
  assert.match(res.contents[0].text, /ui\/initialize/);
  assert.doesNotMatch(res.contents[0].text, /<script[^>]+src=|<link[^>]+href="http/);
  const oa = await client.readResource({ uri: OPENAI_WIDGET_URI });
  assert.equal(oa.contents[0].mimeType, OPENAI_MIME);
  assert.equal(oa.contents[0]._meta['openai/widgetDomain'], 'https://mcp.publit.eu');
  const { resources } = await client.listResources();
  assert.deepEqual(resources.map(r => r.uri).sort(), [OPENAI_WIDGET_URI, WIDGET_URI].sort());
  assert.ok(resources.every(r => r._meta && r._meta.ui && r._meta.ui.domain));
  await client.close();
});

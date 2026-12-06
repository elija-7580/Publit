// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';

process.env.PUBLIT_RATE_PER_MIN = '3';
const { httpServer } = await import('../src/http.js');

test('health, map assets, MCP over HTTP and the rate limit', async () => {
  await new Promise(r => httpServer.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${httpServer.address().port}`;
  try {
    const h = await (await fetch(`${base}/health`)).json();
    assert.equal(h.ok, true);
    assert.ok(h.plans.limit > 0);
    const js = await fetch(`${base}/assets/maplibre-gl.js`);
    assert.equal(js.status, 200);
    assert.match(js.headers.get('content-type'), /javascript/);
    assert.ok((await js.arrayBuffer()).byteLength > 100000);
    assert.equal((await fetch(`${base}/assets/../package.json`)).status, 404);
    const call = () => fetch(`${base}/mcp`, { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream', 'X-Forwarded-For': '203.0.113.9' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }) });
    const r = await call();
    assert.equal(r.status, 200);
    assert.ok((await r.json()).result.tools.length >= 8);
    await call(); await call();
    assert.equal((await call()).status, 429);
  } finally { httpServer.close(); }
});

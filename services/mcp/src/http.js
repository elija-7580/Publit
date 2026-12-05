// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Streamable HTTP endpoint for ChatGPT, Claude and other remote MCP clients: POST /mcp, stateless (a fresh server per
// request, no sessions, no logs of what people ask). GET /health for monitoring. The domain-verification token for
// the ChatGPT plugin directory is served from OPENAI_APPS_CHALLENGE when set. /assets serves the map library
// (MapLibre GL JS, BSD-3-Clause) for the card, so no third-party CDN is involved.

import { createServer as createHttpServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import { createServer, VERSION } from './server.js';
import { cache, planBudget } from './transit.js';
import { RateLimiter } from './cache.js';

const PORT = +(process.env.PORT || 8791);
const HOST = process.env.HOST || '127.0.0.1';
const MAX_BODY = 64 * 1024;
// Per client address and minute. Behind Caddy the address comes from X-Forwarded-For (the server only listens on the
// Docker gateway, so nobody else can set that header). Addresses are only kept in memory for a minute.
const limiter = new RateLimiter(+(process.env.PUBLIT_RATE_PER_MIN || 60));

const req_ = createRequire(import.meta.url);
const GL = req_.resolve('maplibre-gl/dist/maplibre-gl.js').replace(/maplibre-gl\.js$/, '');
const ASSETS = {
  '/assets/maplibre-gl.js': ['maplibre-gl.js', 'text/javascript; charset=utf-8'],
  '/assets/maplibre-gl.css': ['maplibre-gl.css', 'text/css; charset=utf-8'],
  '/assets/maplibre-LICENSE.txt': ['LICENSE.txt', 'text/plain; charset=utf-8'],
};
const assetCache = new Map();
function asset(path) {
  if (!assetCache.has(path)) assetCache.set(path, readFileSync(GL + ASSETS[path][0]));
  return assetCache.get(path);
}

const clientOf = req => String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || req.socket.remoteAddress || '?';

function readJson(req) {
  return new Promise((resolve, reject) => {
    let size = 0; const chunks = [];
    req.on('data', c => { size += c.length; if (size > MAX_BODY) { reject(new Error('too large')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => { try { resolve(chunks.length ? JSON.parse(Buffer.concat(chunks)) : undefined); } catch (e) { reject(e); } });
    req.on('error', reject);
  });
}

function cors(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Accept, Mcp-Session-Id, Mcp-Protocol-Version, Last-Event-ID');
  res.setHeader('Access-Control-Expose-Headers', 'Mcp-Session-Id');
}

export const httpServer = createHttpServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  cors(res);
  if (req.method === 'OPTIONS') { res.writeHead(204).end(); return; }
  if (url.pathname === '/health') {
    res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }).end(JSON.stringify({ ok: true, version: VERSION, cache: { entries: cache.map.size, hits: cache.hits, misses: cache.misses }, plans: { day: planBudget.day, used: planBudget.used, limit: planBudget.limit } }));
    return;
  }
  if (ASSETS[url.pathname] && (req.method === 'GET' || req.method === 'HEAD')) {
    const body = asset(url.pathname);
    res.writeHead(200, { 'Content-Type': ASSETS[url.pathname][1], 'Content-Length': body.length, 'Cache-Control': 'public, max-age=86400', 'Cross-Origin-Resource-Policy': 'cross-origin' });
    res.end(req.method === 'HEAD' ? undefined : body);
    return;
  }
  if (url.pathname === '/.well-known/openai-apps-challenge' && process.env.OPENAI_APPS_CHALLENGE) {
    res.writeHead(200, { 'Content-Type': 'text/plain' }).end(process.env.OPENAI_APPS_CHALLENGE); return;
  }
  if (url.pathname !== '/mcp') { res.writeHead(404).end(); return; }
  if (req.method !== 'POST') {
    res.writeHead(405, { 'Content-Type': 'application/json', Allow: 'POST' }).end(JSON.stringify({ jsonrpc: '2.0', error: { code: -32000, message: 'Method not allowed.' }, id: null }));
    return;
  }
  if (!limiter.allow(clientOf(req))) {
    res.writeHead(429, { 'Content-Type': 'application/json', 'Retry-After': '30' }).end(JSON.stringify({ jsonrpc: '2.0', error: { code: -32000, message: 'Too many requests, try again in a minute.' }, id: null }));
    return;
  }
  let body;
  try { body = await readJson(req); } catch {
    res.writeHead(400, { 'Content-Type': 'application/json' }).end(JSON.stringify({ jsonrpc: '2.0', error: { code: -32700, message: 'Parse error' }, id: null }));
    return;
  }
  const server = createServer();
  const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
  res.on('close', () => { transport.close(); server.close(); });
  try {
    await server.connect(transport);
    await transport.handleRequest(req, res, body);
  } catch (e) {
    if (!res.headersSent) res.writeHead(500, { 'Content-Type': 'application/json' }).end(JSON.stringify({ jsonrpc: '2.0', error: { code: -32603, message: 'Internal error' }, id: null }));
  }
});

if (import.meta.url === `file://${process.argv[1]}`) {
  httpServer.listen(PORT, HOST, () => console.log(`Publit MCP on http://${HOST}:${PORT}/mcp`));
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { TtlCache, DailyBudget, RateLimiter } from '../src/cache.js';

test('cache expires, evicts the oldest and shares one load between callers', async () => {
  const c = new TtlCache(2);
  c.set('a', 1, 1000, 0);
  assert.equal(c.get('a', 500), 1);
  assert.equal(c.get('a', 1500), undefined);
  c.set('a', 1, 1e9); c.set('b', 2, 1e9); c.set('c', 3, 1e9);
  assert.equal(c.get('a'), undefined);
  let loads = 0;
  const load = () => new Promise(r => setTimeout(() => r(++loads), 10));
  const [x, y] = await Promise.all([c.wrap('k', 1e9, load), c.wrap('k', 1e9, load)]);
  assert.equal(x, 1); assert.equal(y, 1); assert.equal(loads, 1);
  await assert.rejects(c.wrap('e', 1e9, async () => { throw new Error('x'); }));
  assert.equal(c.get('e'), undefined, 'errors are not cached');
});

test('daily budget resets each UTC day', () => {
  const b = new DailyBudget(2);
  const d1 = new Date('2026-12-05T10:00:00Z'), d2 = new Date('2026-12-06T00:01:00Z');
  assert.ok(b.take(d1)); assert.ok(b.take(d1)); assert.ok(!b.take(d1));
  assert.ok(b.take(d2));
  assert.ok(new DailyBudget(0).take(), '0 means no limit');
});

test('rate limiter allows a number of requests per minute and key', () => {
  const r = new RateLimiter(2);
  assert.ok(r.allow('a', 0)); assert.ok(r.allow('a', 1)); assert.ok(!r.allow('a', 2));
  assert.ok(r.allow('b', 2));
  assert.ok(r.allow('a', 60001));
});

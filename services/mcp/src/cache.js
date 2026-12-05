// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Keeps the load on Transitous (and Overpass) small, as their usage rules ask: answers are cached for a time that
// fits the data (place names for a day, live departures for half a minute), identical requests that arrive at the
// same moment share one upstream call, and a daily budget caps the expensive routing requests.
// Only upstream answers are kept, in memory, never who asked.

export class TtlCache {
  constructor(maxEntries = 2000) { this.max = maxEntries; this.map = new Map(); this.inflight = new Map(); this.hits = 0; this.misses = 0; }

  get(key, now = Date.now()) {
    const e = this.map.get(key);
    if (!e) return undefined;
    if (e.until <= now) { this.map.delete(key); return undefined; }
    this.map.delete(key); this.map.set(key, e); // most recently used goes last
    return e.value;
  }

  set(key, value, ttlMs, now = Date.now()) {
    if (ttlMs <= 0) return;
    this.map.delete(key);
    this.map.set(key, { value, until: now + ttlMs });
    while (this.map.size > this.max) this.map.delete(this.map.keys().next().value);
  }

  // Returns the cached value, or runs `load` once for all callers waiting on the same key.
  async wrap(key, ttlMs, load) {
    const hit = this.get(key);
    if (hit !== undefined) { this.hits++; return hit; }
    if (this.inflight.has(key)) return this.inflight.get(key);
    this.misses++;
    const p = (async () => {
      try { const v = await load(); this.set(key, v, ttlMs); return v; } finally { this.inflight.delete(key); }
    })();
    this.inflight.set(key, p);
    return p;
  }

  clear() { this.map.clear(); this.inflight.clear(); this.hits = 0; this.misses = 0; }
}

// A per-day counter (UTC day). take() is false once the day's limit is used up.
export class DailyBudget {
  constructor(limit) { this.limit = limit; this.day = ''; this.used = 0; }
  take(now = new Date()) {
    const d = now.toISOString().slice(0, 10);
    if (d !== this.day) { this.day = d; this.used = 0; }
    if (this.limit > 0 && this.used >= this.limit) return false;
    this.used++;
    return true;
  }
}

// A sliding one-minute window per key (e.g. per client address), for the HTTP endpoint.
export class RateLimiter {
  constructor(perMinute, maxKeys = 10000) { this.limit = perMinute; this.maxKeys = maxKeys; this.hits = new Map(); }
  allow(key, now = Date.now()) {
    if (!(this.limit > 0)) return true;
    const list = (this.hits.get(key) || []).filter(t => now - t < 60000);
    if (list.length >= this.limit) { this.hits.set(key, list); return false; }
    list.push(now);
    this.hits.delete(key); this.hits.set(key, list);
    while (this.hits.size > this.maxKeys) this.hits.delete(this.hits.keys().next().value);
    return true;
  }
}

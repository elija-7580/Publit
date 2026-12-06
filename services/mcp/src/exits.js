// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Station exits from OpenStreetMap, like the Publit app (Sources/Models/StationExits.swift): entrances tagged
// railway=subway_entrance, railway=train_station_entrance or public_transport=entrance near a station, with the
// number or letter on the sign (ref) or their name. Asked from Overpass once per station and kept for a week.

import { cache, UA, TransitError, distanceM, searchPlaces } from './transit.js';

export const OVERPASS = (process.env.PUBLIT_OVERPASS || 'https://overpass-api.de/api/interpreter,https://overpass.private.coffee/api/interpreter,https://overpass.kumi.systems/api/interpreter').split(',').map(s => s.trim()).filter(Boolean);
export const RADIUS = 250;
const WEEK = 7 * 24 * 3600e3;

export function overpassQuery(lat, lon, radius = RADIUS) {
  const a = `(around:${radius},${lat.toFixed(5)},${lon.toFixed(5)})`;
  return `[out:json][timeout:20];(node["railway"="subway_entrance"]${a};node["railway"="train_station_entrance"]${a};node["public_transport"="entrance"]${a};);out body;`;
}

export function entrances(elements, center) {
  const seen = new Set();
  return (elements || []).filter(e => e.type === 'node').map(e => {
    const t = e.tags || {};
    return {
      ref: t.ref || t['ref:entrance'] || undefined,
      name: t.name || undefined,
      wheelchair: t.wheelchair === 'yes' ? true : t.wheelchair === 'no' ? false : undefined,
      elevator: t.elevator === 'yes' || t.entrance === 'elevator' || undefined,
      escalator: t.conveying ? true : undefined,
      level: t.level || undefined,
      lat: e.lat, lon: e.lon,
      distanceM: distanceM(center, { lat: e.lat, lon: e.lon }),
    };
  }).filter(x => {
    const k = `${x.ref || ''}|${x.name || ''}|${Math.round(x.lat * 5000)}|${Math.round(x.lon * 5000)}`;
    if (seen.has(k)) return false;
    seen.add(k); return true;
  }).sort((a, b) => a.distanceM - b.distanceM).slice(0, 40);
}

async function overpass(lat, lon, fetchImpl = fetch) {
  const key = `overpass:${lat.toFixed(4)},${lon.toFixed(4)}`;
  return cache.wrap(key, WEEK, async () => {
    const body = new URLSearchParams({ data: overpassQuery(lat, lon) });
    for (const url of OVERPASS) {
      try {
        const r = await fetchImpl(url, { method: 'POST', body, headers: { 'User-Agent': UA, Accept: 'application/json', 'Content-Type': 'application/x-www-form-urlencoded' }, signal: AbortSignal.timeout(20000) });
        if (!r.ok) continue;
        const j = await r.json(); // a broken mirror answers 200 with an HTML error page: next one
        if (Array.isArray(j.elements)) return j.elements;
      } catch { /* next mirror */ }
    }
    throw new TransitError('OpenStreetMap (Overpass) did not answer. Try again in a minute.', 'busy');
  });
}

// Exits of a station; with `towards`, the exit closest to where the person wants to go comes first.
export async function stationExits({ station, towards, language = 'en' }, fetchImpl) {
  const [s] = await searchPlaces(station, { language, limit: 1, stopsOnly: true }, fetchImpl);
  if (!s) throw new TransitError(`No station found for "${station}".`, 'not_found');
  const list = entrances(await overpass(s.lat, s.lon, fetchImpl), s);
  let target, best;
  if (towards) {
    [target] = await searchPlaces(towards, { language, limit: 1, near: s }, fetchImpl);
    if (target && list.length) {
      for (const e of list) e.toTargetM = distanceM(e, target);
      best = list.slice().sort((a, b) => a.toTargetM - b.toTargetM)[0];
    }
  }
  return {
    view: 'exits',
    station: s,
    towards: target ? { name: target.name, lat: target.lat, lon: target.lon, distanceM: distanceM(s, target) } : undefined,
    best,
    exits: list,
    signed: list.filter(e => e.ref || e.name).length,
  };
}

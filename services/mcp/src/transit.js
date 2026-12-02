// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Talks to a MOTIS 2 router (Transitous by default, Publit's own server later) and turns its answers into small,
// stable objects for AI assistants: only what a person needs to take the trip, no raw feed identifiers beyond the trip id.

export const ROUTER = (process.env.PUBLIT_ROUTER || 'https://api.transitous.org').replace(/\/$/, '');
const UA = process.env.PUBLIT_USER_AGENT || 'Publit-MCP/0.1 (+https://publit.eu)';
const WEB = 'https://publit.eu';

export class TransitError extends Error {
  constructor(message, code = 'router') { super(message); this.code = code; }
}

async function get(path, params, fetchImpl = fetch) {
  const url = `${ROUTER}${path}?${new URLSearchParams(params)}`;
  const r = await fetchImpl(url, { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: AbortSignal.timeout(15000) });
  if (r.status === 400) {
    const text = await r.text();
    if (/timetable window/i.test(text)) throw new TransitError('The date is outside the timetables the router has loaded (usually about the next few weeks).', 'date');
    throw new TransitError(`Router rejected the request: ${text.slice(0, 200)}`, 'bad_request');
  }
  if (!r.ok) throw new TransitError(`Router error ${r.status}`);
  return r.json();
}

/* ---------- places ---------- */

const COORD = /^\s*(-?\d{1,2}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)\s*$/;

function place(p) {
  const area = (p.areas || []).find(a => a.default) || (p.areas || [])[0];
  return { id: p.type === 'STOP' ? p.id : undefined, name: p.name, type: p.type === 'STOP' ? 'stop' : p.type === 'ADDRESS' ? 'address' : 'place', area: area ? area.name : undefined, lat: p.lat, lon: p.lon };
}

export async function searchPlaces(query, { language = 'en', limit = 5, stopsOnly = false } = {}, fetchImpl) {
  const m = COORD.exec(query);
  if (m) return [{ name: query.trim(), type: 'coordinates', lat: +m[1], lon: +m[2] }];
  const params = { text: query.trim(), language };
  if (stopsOnly) params.type = 'STOP';
  const list = await get('/api/v1/geocode', params, fetchImpl);
  return list.slice(0, limit).map(place);
}

async function resolve(query, language, fetchImpl, stopsOnly = false) {
  const list = await searchPlaces(query, { language, limit: 1, stopsOnly }, fetchImpl);
  if (!list.length) throw new TransitError(`No place found for "${query}". Ask the user for a more precise name (city + stop or street).`, 'not_found');
  return list[0];
}

const ref = p => p.id || `${p.lat},${p.lon}`;

/* ---------- geometry ---------- */

// Google encoded polyline with MOTIS' precision (6), cut to at most `max` points so the widget stays light.
export function decodePolyline(str, precision = 6, max = 60) {
  const f = 10 ** precision, pts = [];
  let i = 0, lat = 0, lon = 0;
  while (i < str.length) {
    for (const k of [0, 1]) {
      let b, shift = 0, res = 0;
      do { b = str.charCodeAt(i++) - 63; res |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20 && i < str.length);
      const d = res & 1 ? ~(res >> 1) : res >> 1;
      if (k === 0) lat += d; else lon += d;
    }
    pts.push([+(lat / f).toFixed(5), +(lon / f).toFixed(5)]);
  }
  if (pts.length <= max) return pts;
  const step = (pts.length - 1) / (max - 1);
  return Array.from({ length: max }, (_, j) => pts[Math.round(j * step)]);
}

/* ---------- shaping ---------- */

const delayMin = (actual, planned) => actual && planned ? Math.round((new Date(actual) - new Date(planned)) / 60000) : 0;
const isWalk = l => ['WALK', 'BIKE', 'CAR', 'FOOT'].includes(l.mode);

function stopOf(p, fallback) {
  return { name: p.name === 'START' || p.name === 'END' ? fallback.name : p.name, track: p.track || undefined, lat: p.lat, lon: p.lon, tz: p.tz };
}

function leg(l, from, to) {
  const out = {
    mode: l.mode,
    from: stopOf(l.from, from),
    to: stopOf(l.to, to),
    departure: l.startTime,
    arrival: l.endTime,
    durationMin: Math.round(l.duration / 60),
    path: l.legGeometry ? decodePolyline(l.legGeometry.points, l.legGeometry.precision || 6, isWalk(l) ? 12 : 60) : [],
  };
  if (isWalk(l)) { out.distanceM = l.distance ? Math.round(l.distance) : undefined; return out; }
  Object.assign(out, {
    line: l.displayName || l.routeShortName || l.tripShortName || l.mode,
    headsign: l.headsign || undefined,
    operator: l.agencyName || undefined,
    color: l.routeColor ? `#${l.routeColor}` : undefined,
    textColor: l.routeTextColor ? `#${l.routeTextColor}` : undefined,
    realTime: !!l.realTime,
    departureDelayMin: delayMin(l.startTime, l.scheduledStartTime),
    arrivalDelayMin: delayMin(l.endTime, l.scheduledEndTime),
    cancelled: !!(l.cancelled || l.tripCancelled),
    stops: (l.intermediateStops || []).length + 1,
    tripId: l.tripId,
  });
  return out;
}

// Same link format as publit.eu's planner: the Publit app opens exactly this connection with live times.
function appLink(it, from, to) {
  const v = [];
  if (it.id) v.push(['i', 'b' + it.id.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')]);
  const first = it.legs[0], dep = (first && (first.scheduledStartTime || first.startTime)) || it.startTime;
  v.push(['f', from.name], ['fl', `${from.lat},${from.lon}`], ['t', to.name], ['tl', `${to.lat},${to.lon}`], ['d', String(Math.round(new Date(dep) / 1000))]);
  return `${WEB}/open/#route?${v.map(([k, x]) => `${k}=${encodeURIComponent(x)}`).join('&')}`;
}

export function webLink(from, to) {
  return `${WEB}/routenplaner/?${new URLSearchParams({ from: from.name, to: to.name })}`;
}

export async function planTrip({ from, to, time, arriveBy = false, language = 'en', results = 4 }, fetchImpl) {
  const [a, b] = await Promise.all([resolve(from, language, fetchImpl), resolve(to, language, fetchImpl)]);
  if (Math.abs(a.lat - b.lat) < 2e-4 && Math.abs(a.lon - b.lon) < 2e-4) throw new TransitError('Start and destination are the same place.', 'same_place');
  const when = time ? new Date(time) : new Date();
  if (isNaN(when)) throw new TransitError(`Could not read the time "${time}". Use ISO 8601, e.g. 2026-12-24T08:30:00+01:00.`, 'bad_request');
  const d = await get('/api/v5/plan', { fromPlace: ref(a), toPlace: ref(b), time: when.toISOString(), arriveBy: String(!!arriveBy), numItineraries: String(Math.min(6, Math.max(1, results))) }, fetchImpl);
  const its = (d.itineraries || []).sort((x, y) => new Date(x.startTime) - new Date(y.startTime)).slice(0, Math.max(1, results));
  return {
    from: a, to: b,
    requested: { time: when.toISOString(), arriveBy: !!arriveBy },
    itineraries: its.map(it => ({
      departure: it.startTime,
      arrival: it.endTime,
      durationMin: Math.round(it.duration / 60),
      transfers: it.transfers,
      legs: it.legs.map(l => leg(l, a, b)),
      openInApp: appLink(it, a, b),
    })),
    openOnWeb: webLink(a, b),
  };
}

export async function departures({ stop, time, limit = 10, language = 'en' }, fetchImpl) {
  const s = await resolve(stop, language, fetchImpl, true);
  if (!s.id) throw new TransitError(`"${stop}" is not a stop. Ask for a stop or station name.`, 'not_found');
  const params = { stopId: s.id, n: String(Math.min(30, Math.max(1, limit))) };
  if (time) params.time = new Date(time).toISOString();
  const d = await get('/api/v5/stoptimes', params, fetchImpl);
  return {
    stop: s,
    departures: (d.stopTimes || []).slice(0, Math.min(30, Math.max(1, limit))).map(t => ({
      line: t.displayName || t.routeShortName || t.tripShortName || t.mode,
      mode: t.mode,
      headsign: t.headsign || (t.tripTo && t.tripTo.name) || undefined,
      operator: t.agencyName || undefined,
      color: t.routeColor ? `#${t.routeColor}` : undefined,
      textColor: t.routeTextColor ? `#${t.routeTextColor}` : undefined,
      departure: t.place.departure,
      tz: t.place.tz,
      delayMin: delayMin(t.place.departure, t.place.scheduledDeparture),
      realTime: !!t.realTime,
      track: t.place.track || undefined,
      cancelled: !!(t.place.cancelled || t.tripCancelled),
      tripId: t.tripId,
    })),
  };
}

export async function tripStatus({ tripId }, fetchImpl) {
  const it = await get('/api/v5/trip', { tripId }, fetchImpl);
  const l = (it.legs || []).find(x => !isWalk(x));
  if (!l) throw new TransitError('Trip not found.', 'not_found');
  const stops = [l.from, ...(l.intermediateStops || []), l.to];
  const now = Date.now();
  const next = stops.find(s => new Date(s.arrival || s.departure) > now);
  return {
    line: l.displayName || l.routeShortName || l.mode,
    headsign: l.headsign || undefined,
    operator: l.agencyName || undefined,
    realTime: !!l.realTime,
    cancelled: !!(l.cancelled || l.tripCancelled),
    nextStop: next ? next.name : undefined,
    stops: stops.map(s => ({
      name: s.name,
      track: s.track || undefined,
      arrival: s.arrival || undefined,
      departure: s.departure || undefined,
      delayMin: delayMin(s.departure || s.arrival, s.scheduledDeparture || s.scheduledArrival),
      cancelled: !!s.cancelled,
    })),
  };
}

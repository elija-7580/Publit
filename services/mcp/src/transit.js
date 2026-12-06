// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Talks to a MOTIS 2 router (Transitous by default, Publit's own server later) and turns its answers into small,
// stable objects for AI assistants: only what a person needs to take the trip, no raw feed identifiers beyond the
// trip id. Every upstream answer goes through the cache in cache.js, so repeated questions cost Transitous nothing.

import { TtlCache, DailyBudget } from './cache.js';
import { ticketLinks } from './tickets.js';

export const ROUTER = (process.env.PUBLIT_ROUTER || 'https://api.transitous.org').replace(/\/$/, '');
export const UA = process.env.PUBLIT_USER_AGENT || 'Publit-MCP/0.2 (+https://publit.eu; support@publit.eu)';
const WEB = 'https://publit.eu';

export const cache = new TtlCache(+(process.env.PUBLIT_CACHE_ENTRIES || 3000));
// Transitous asks to talk to them above about 720 routing requests a day; stay below unless told otherwise.
export const planBudget = new DailyBudget(+(process.env.PUBLIT_PLAN_BUDGET ?? 700));

// How long each kind of answer stays fresh (ms).
export const TTL = { geocode: 24 * 3600e3, stops: 3600e3, plan: 60e3, stoptimes: 30e3, trip: 15e3 };

export class TransitError extends Error {
  constructor(message, code = 'router') { super(message); this.code = code; }
}

export async function get(path, params, { ttl = 0, fetchImpl = fetch, budget } = {}) {
  const clean = Object.fromEntries(Object.entries(params).filter(([, v]) => v !== undefined && v !== null && v !== ''));
  const url = `${ROUTER}${path}?${new URLSearchParams(clean)}`;
  return cache.wrap(url, ttl, async () => {
    if (budget && !budget.take()) throw new TransitError(`Publit's daily share of the free timetable service is used up. The person can plan this trip on ${WEB}/routenplaner/ or in the Publit app.`, 'budget');
    let r;
    try {
      r = await fetchImpl(url, { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: AbortSignal.timeout(15000) });
    } catch (e) {
      throw new TransitError('The timetable service did not answer in time. Try again in a moment.', 'timeout');
    }
    if (r.status === 400) {
      const text = await r.text();
      if (/timetable window|outside/i.test(text)) throw new TransitError('The date is outside the timetables the router has loaded (usually about the next few weeks). Ask for a date closer to today.', 'date');
      throw new TransitError(`Router rejected the request: ${text.slice(0, 200)}`, 'bad_request');
    }
    if (r.status === 404) throw new TransitError('Not found. The trip or stop may have ended or changed; search again.', 'not_found');
    if (r.status === 429) throw new TransitError('The timetable service is busy. Try again in a minute.', 'busy');
    if (!r.ok) throw new TransitError(`Router error ${r.status}`);
    return r.json();
  });
}

/* ---------- places ---------- */

const COORD = /^\s*(-?\d{1,2}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)\s*$/;

export function distanceM(a, b) {
  const r = 6371000, rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLon / 2) ** 2;
  return Math.round(2 * r * Math.asin(Math.min(1, Math.sqrt(h))));
}

function place(p) {
  const area = (p.areas || []).find(a => a.default) || (p.areas || [])[0];
  return {
    id: p.type === 'STOP' ? p.id : undefined,
    name: p.name,
    type: p.type === 'STOP' ? 'stop' : p.type === 'ADDRESS' ? 'address' : 'place',
    area: area ? area.name : undefined,
    country: p.country || undefined,
    modes: p.modes || undefined,
    lat: p.lat, lon: p.lon, tz: p.tz || undefined,
  };
}

export async function searchPlaces(query, { language = 'en', limit = 5, stopsOnly = false, near } = {}, fetchImpl) {
  const m = COORD.exec(query);
  if (m) return [{ name: query.trim(), type: 'coordinates', lat: +m[1], lon: +m[2] }];
  const params = { text: query.trim(), language };
  if (stopsOnly) params.type = 'STOP';
  if (near) params.place = `${near.lat},${near.lon}`;
  const list = await get('/api/v1/geocode', params, { ttl: TTL.geocode, fetchImpl });
  return list.slice(0, Math.min(10, Math.max(1, limit))).map(place);
}

async function resolve(query, language, fetchImpl, stopsOnly = false) {
  const list = await searchPlaces(query, { language, limit: 1, stopsOnly }, fetchImpl);
  if (!list.length) throw new TransitError(`No ${stopsOnly ? 'stop' : 'place'} found for "${query}". Ask the user for a more precise name (city + stop or street).`, 'not_found');
  return list[0];
}

const ref = p => p.id || `${p.lat},${p.lon}`;

// Stops around a place, nearest first; platforms of one station count once.
export async function nearbyStops({ place: where, radius = 500, limit = 10, language = 'en' }, fetchImpl) {
  const c = await resolve(where, language, fetchImpl);
  const r = Math.min(1500, Math.max(100, radius));
  const dLat = r / 111320, dLon = r / (111320 * Math.cos(c.lat * Math.PI / 180));
  const box = (v, d) => (Math.round(v * 2000) / 2000 + d).toFixed(5); // snapped, so nearby questions share the cache
  const list = await get('/api/v6/map/stops', { min: `${box(c.lat, -dLat)},${box(c.lon, -dLon)}`, max: `${box(c.lat, dLat)},${box(c.lon, dLon)}` }, { ttl: TTL.stops, fetchImpl });
  const seen = new Map();
  for (const s of list || []) {
    const d = distanceM(c, s);
    if (d > r) continue;
    const key = s.name.toLowerCase(); // one station, often in several feeds
    const prev = seen.get(key);
    const modes = [...new Set([...(prev ? prev.modes : []), ...(s.modes || [])])];
    if (!prev || d < prev.distanceM) seen.set(key, { id: s.stopId, name: s.name, lat: s.lat, lon: s.lon, distanceM: d, walkMin: Math.max(1, Math.round(d * 1.3 / 80)), modes });
    else prev.modes = modes;
  }
  const stops = [...seen.values()].sort((a, b) => a.distanceM - b.distanceM).slice(0, Math.min(25, Math.max(1, limit)));
  return { center: c, radiusM: r, stops };
}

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

/* ---------- modes ---------- */

// Groups the assistant can name, and the MOTIS modes behind them.
export const MODE_GROUPS = {
  long_distance_train: ['HIGHSPEED_RAIL', 'LONG_DISTANCE', 'NIGHT_RAIL'],
  regional_train: ['REGIONAL_FAST_RAIL', 'REGIONAL_RAIL', 'SUBURBAN'],
  metro: ['SUBWAY'],
  tram: ['TRAM'],
  bus: ['BUS'],
  coach: ['COACH'],
  ferry: ['FERRY'],
  cable_car: ['FUNICULAR', 'AERIAL_LIFT'],
};
const ALL_MODES = Object.values(MODE_GROUPS).flat().concat(['OTHER']);

// null: no filter. Otherwise the comma list MOTIS expects. "RAIL" (any train the feed did not classify) is only
// sent while no train group is left out.
export function transitModes(only, exclude) {
  if (!(only && only.length) && !(exclude && exclude.length)) return null;
  let set = only && only.length ? only.flatMap(g => MODE_GROUPS[g] || []) : ALL_MODES.slice();
  const out = new Set((exclude || []).flatMap(g => MODE_GROUPS[g] || []));
  set = set.filter(m => !out.has(m));
  const trainsComplete = ['long_distance_train', 'regional_train'].every(g => MODE_GROUPS[g].every(m => set.includes(m)));
  if (trainsComplete) set.push('RAIL');
  if (!set.length) throw new TransitError('With those modes left out nothing can be planned.', 'bad_request');
  return [...new Set(set)].join(',');
}

const GROUP_OF = Object.fromEntries(Object.entries(MODE_GROUPS).flatMap(([g, ms]) => ms.map(m => [m, g])).concat([['RAIL', 'regional_train']]));
export const modeGroup = mode => GROUP_OF[mode] || (mode === 'WALK' ? 'walk' : 'other');

/* ---------- shaping ---------- */

const delayMin = (actual, planned) => actual && planned ? Math.round((new Date(actual) - new Date(planned)) / 60000) : 0;
const isWalk = l => ['WALK', 'BIKE', 'CAR', 'FOOT', 'RENTAL', 'FLEX', 'ODM'].includes(l.mode) && !l.tripId;
const lineName = l => l.displayName || l.routeShortName || l.tripShortName || l.mode;

// Service alerts (GTFS-RT) from legs and stops, each once.
export function collectAlerts(sources) {
  const seen = new Set(), out = [];
  for (const src of sources) for (const a of (src && src.alerts) || []) {
    const header = (a.headerText || '').trim(), text = (a.descriptionText || '').trim();
    const key = header + '|' + text.slice(0, 80);
    if (!header && !text) continue;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ header: header || text.slice(0, 120), description: text && text !== header ? text.slice(0, 600) : undefined, effect: a.effect || undefined, severity: a.severityLevel || undefined, url: /^https?:\/\//.test(a.url || '') ? a.url : undefined });
  }
  return out.slice(0, 8);
}

function stopOf(p, fallback) {
  return { name: p.name === 'START' || p.name === 'END' ? fallback.name : p.name, track: p.track || undefined, scheduledTrack: p.scheduledTrack && p.scheduledTrack !== p.track ? p.scheduledTrack : undefined, lat: p.lat, lon: p.lon, tz: p.tz, stopId: p.stopId || undefined };
}

function leg(l, from, to) {
  const out = {
    mode: l.mode,
    group: modeGroup(l.mode),
    from: stopOf(l.from, from),
    to: stopOf(l.to, to),
    departure: l.startTime,
    arrival: l.endTime,
    durationMin: Math.round(l.duration / 60),
    path: l.legGeometry ? decodePolyline(l.legGeometry.points, l.legGeometry.precision || 6, isWalk(l) ? 12 : 60) : [],
  };
  if (isWalk(l)) { out.distanceM = l.distance ? Math.round(l.distance) : undefined; return out; }
  Object.assign(out, {
    line: lineName(l),
    trainNumber: l.tripShortName && l.tripShortName !== lineName(l) ? l.tripShortName : undefined,
    headsign: l.headsign || undefined,
    operator: l.agencyName || undefined,
    fareUrl: l.agencyFareUrl || undefined,
    agencyUrl: l.agencyUrl || undefined,
    ticketUrl: (l.ticketUrls && (l.ticketUrls.web || l.ticketUrls.ios)) || undefined,
    color: l.routeColor ? `#${l.routeColor}` : undefined,
    textColor: l.routeTextColor ? `#${l.routeTextColor}` : undefined,
    realTime: !!l.realTime,
    departureDelayMin: delayMin(l.startTime, l.scheduledStartTime),
    arrivalDelayMin: delayMin(l.endTime, l.scheduledEndTime),
    cancelled: !!(l.cancelled || l.tripCancelled),
    stayOnBoard: l.interlineWithPreviousLeg || undefined,
    wheelchairAccessible: l.wheelchairAccessible === undefined ? undefined : !!l.wheelchairAccessible,
    bikesAllowed: l.bikesAllowed === undefined ? undefined : !!l.bikesAllowed,
    stops: (l.intermediateStops || []).length + 1,
    via: (l.intermediateStops || []).slice(0, 40).map(s => ({ name: s.name, time: s.arrival || s.departure, cancelled: s.cancelled || undefined })),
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

export function webLink(from, to, time) {
  const q = { from: from.name, to: to.name };
  if (time) q.time = time;
  return `${WEB}/routenplaner/?${new URLSearchParams(q)}`;
}

// "now" is rounded down to the minute, so questions asked at the same time share one routing request.
function when(time) {
  if (!time) { const d = new Date(); d.setSeconds(0, 0); return d; }
  const d = new Date(time);
  if (isNaN(d)) throw new TransitError(`Could not read the time "${time}". Use ISO 8601 with offset, e.g. 2026-12-24T08:30:00+01:00.`, 'bad_request');
  return d;
}

export async function planTrip({ from, to, time, arriveBy = false, via = [], modes, excludeModes, maxTransfers, wheelchair = false, results = 4, pageCursor, language = 'en' }, fetchImpl) {
  const [a, b, ...vs] = await Promise.all([resolve(from, language, fetchImpl), resolve(to, language, fetchImpl), ...(via || []).slice(0, 2).map(v => resolve(v, language, fetchImpl, true))]);
  if (Math.abs(a.lat - b.lat) < 2e-4 && Math.abs(a.lon - b.lon) < 2e-4) throw new TransitError('Start and destination are the same place.', 'same_place');
  const t = when(time);
  const n = Math.min(6, Math.max(1, results));
  const params = {
    fromPlace: ref(a), toPlace: ref(b), time: t.toISOString(), arriveBy: String(!!arriveBy), numItineraries: String(n),
    transitModes: transitModes(modes, excludeModes) || undefined,
    maxTransfers: Number.isInteger(maxTransfers) ? String(Math.max(0, maxTransfers)) : undefined,
    pedestrianProfile: wheelchair ? 'WHEELCHAIR' : undefined,
    via: vs.length ? vs.map(v => v.id).join(',') : undefined,
    pageCursor: pageCursor || undefined,
  };
  const d = await get('/api/v6/plan', params, { ttl: TTL.plan, fetchImpl, budget: planBudget });
  const its = (d.itineraries || []).slice().sort((x, y) => new Date(x.startTime) - new Date(y.startTime)).slice(0, n);
  return {
    from: a, to: b, via: vs.length ? vs : undefined,
    requested: { time: t.toISOString(), arriveBy: !!arriveBy, modes: params.transitModes, wheelchair: wheelchair || undefined },
    itineraries: its.map(it => {
      const legs = it.legs.map(l => leg(l, a, b));
      return {
        departure: it.startTime,
        arrival: it.endTime,
        durationMin: Math.round(it.duration / 60),
        transfers: it.transfers,
        legs,
        alerts: collectAlerts(it.legs.flatMap(l => [l, l.from, l.to])),
        tickets: ticketLinks(legs),
        openInApp: appLink(it, a, b),
      };
    }),
    earlierCursor: d.previousPageCursor || undefined,
    laterCursor: d.nextPageCursor || undefined,
    openOnWeb: webLink(a, b),
  };
}

function stopTime(t) {
  return {
    line: lineName(t),
    trainNumber: t.tripShortName && t.tripShortName !== lineName(t) ? t.tripShortName : undefined,
    mode: t.mode,
    group: modeGroup(t.mode),
    headsign: t.headsign || (t.tripTo && t.tripTo.name) || undefined,
    origin: t.tripFrom && t.tripFrom.name || undefined,
    operator: t.agencyName || undefined,
    color: t.routeColor ? `#${t.routeColor}` : undefined,
    textColor: t.routeTextColor ? `#${t.routeTextColor}` : undefined,
    departure: t.place.departure || t.place.arrival,
    arrival: t.place.arrival || undefined,
    tz: t.place.tz,
    delayMin: delayMin(t.place.departure || t.place.arrival, t.place.scheduledDeparture || t.place.scheduledArrival),
    realTime: !!t.realTime,
    track: t.place.track || undefined,
    trackChanged: t.place.scheduledTrack && t.place.track && t.place.scheduledTrack !== t.place.track ? true : undefined,
    cancelled: !!(t.place.cancelled || t.tripCancelled || t.cancelled),
    wheelchairAccessible: t.wheelchairAccessible === undefined ? undefined : !!t.wheelchairAccessible,
    tripId: t.tripId,
  };
}

const matchesLine = (d, line) => !line || [d.line, d.trainNumber].some(x => x && x.toLowerCase().replace(/\s+/g, '') === line.toLowerCase().replace(/\s+/g, ''));

export async function departures({ stop, time, limit = 10, arrivals = false, modes, line, pageCursor, language = 'en' }, fetchImpl) {
  const s = await resolve(stop, language, fetchImpl, true);
  if (!s.id) throw new TransitError(`"${stop}" is not a stop. Ask for a stop or station name.`, 'not_found');
  const want = Math.min(30, Math.max(1, limit));
  const params = {
    stopId: s.id, n: String(line || modes ? Math.min(60, want * 4) : want),
    time: time ? when(time).toISOString() : undefined,
    arriveBy: arrivals ? 'true' : undefined,
    mode: transitModes(modes) || undefined,
    pageCursor: pageCursor || undefined,
  };
  const d = await get('/api/v6/stoptimes', params, { ttl: TTL.stoptimes, fetchImpl });
  const list = (d.stopTimes || []).map(stopTime).filter(x => matchesLine(x, line)).slice(0, want);
  return {
    stop: s,
    kind: arrivals ? 'arrivals' : 'departures',
    line: line || undefined,
    departures: list,
    alerts: collectAlerts([d.place, ...(d.stopTimes || []).map(t => t.place)]),
    laterCursor: d.nextPageCursor || undefined,
    openOnWeb: `${WEB}/routenplaner/`,
  };
}

// Disruptions at a station (or on one line there): operator alerts, cancellations and bigger delays in the next hours.
export async function serviceAlerts({ stop, line, language = 'en' }, fetchImpl) {
  const s = await resolve(stop, language, fetchImpl, true);
  if (!s.id) throw new TransitError(`"${stop}" is not a stop. Ask for a stop or station name.`, 'not_found');
  const d = await get('/api/v6/stoptimes', { stopId: s.id, n: '60' }, { ttl: TTL.stoptimes, fetchImpl });
  const times = (d.stopTimes || []).filter(t => matchesLine(stopTime(t), line));
  const deps = times.map(stopTime);
  const live = deps.filter(x => x.realTime).length;
  return {
    stop: s,
    line: line || undefined,
    checked: deps.length,
    withLiveData: live,
    alerts: collectAlerts([d.place, ...times.map(t => t.place)]),
    cancelled: deps.filter(x => x.cancelled).slice(0, 10),
    delayed: deps.filter(x => !x.cancelled && x.delayMin >= 5).sort((a, b) => b.delayMin - a.delayMin).slice(0, 10),
    from: deps[0] && deps[0].departure, until: deps.length ? deps[deps.length - 1].departure : undefined,
  };
}

export async function tripStatus({ tripId }, fetchImpl, now = Date.now()) {
  const it = await get('/api/v6/trip', { tripId }, { ttl: TTL.trip, fetchImpl });
  const l = (it.legs || []).find(x => x.tripId) || (it.legs || []).find(x => !isWalk(x));
  if (!l) throw new TransitError('Trip not found.', 'not_found');
  const raw = [l.from, ...(l.intermediateStops || []), l.to];
  const t = s => new Date(s.departure || s.arrival);
  const nextIdx = raw.findIndex(s => new Date(s.arrival || s.departure) > now);
  const stops = raw.map((s, i) => ({
    name: s.name,
    track: s.track || undefined,
    arrival: i > 0 ? s.arrival || undefined : undefined,
    departure: i < raw.length - 1 ? s.departure || undefined : undefined,
    tz: s.tz,
    delayMin: delayMin(s.departure || s.arrival, s.scheduledDeparture || s.scheduledArrival),
    cancelled: !!s.cancelled || undefined,
    passed: nextIdx === -1 ? true : i < nextIdx,
    lat: s.lat, lon: s.lon,
  }));
  let state = 'running';
  if (l.cancelled || l.tripCancelled) state = 'cancelled';
  else if (now < t(raw[0])) state = 'not_started';
  else if (nextIdx === -1) state = 'arrived';
  const cur = nextIdx > 0 ? raw[nextIdx - 1] : null, nxt = nextIdx >= 0 ? raw[nextIdx] : null;
  let progress;
  if (state === 'running' && cur && nxt) {
    const a = t(cur), b = new Date(nxt.arrival || nxt.departure);
    progress = { between: [cur.name, nxt.name], fraction: Math.max(0, Math.min(1, (now - a) / Math.max(1, b - a))) };
  }
  return {
    view: 'run',
    line: lineName(l),
    trainNumber: l.tripShortName && l.tripShortName !== lineName(l) ? l.tripShortName : undefined,
    mode: l.mode,
    group: modeGroup(l.mode),
    headsign: l.headsign || undefined,
    operator: l.agencyName || undefined,
    color: l.routeColor ? `#${l.routeColor}` : undefined,
    textColor: l.routeTextColor ? `#${l.routeTextColor}` : undefined,
    realTime: !!l.realTime,
    cancelled: state === 'cancelled',
    state,
    nextStop: nxt && state !== 'not_started' ? nxt.name : undefined,
    delayMin: nxt ? delayMin(nxt.arrival || nxt.departure, nxt.scheduledArrival || nxt.scheduledDeparture) : stops[stops.length - 1].delayMin,
    progress,
    stops,
    alerts: collectAlerts([l, ...raw]),
    path: l.legGeometry ? decodePolyline(l.legGeometry.points, l.legGeometry.precision || 6, 120) : [],
    tripId,
  };
}

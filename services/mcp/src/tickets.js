// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Where to buy the ticket for each operator of a connection, in the same order as the Publit app
// (Sources/Util/TicketLinks.swift): a city network's own shop, a prefilled bahn.de search for DB trains, the
// operator's fare page from the feed, the operator's shop from shops.js, its website, and for trains the national
// railway. Only official pages; no affiliate links are added here.

import { OPERATORS, NATIONAL_RAIL, BRITISH_RAIL, COUNTRY_OF_TZ } from './shops.js';

// "ÖBB-Personenverkehr AG" -> ["obb", "personenverkehr", "ag"]
export const words = s => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);

export const isOutsideNetwork = agency => { const w = new Set(words(agency)); return w.has('nicht') || w.has('not'); };

// The most specific alias wins, so "DB Regio AG S-Bahn München" is MVV and not DB.
export function shopFor(agency) {
  if (!agency || isOutsideNetwork(agency)) return null;
  const aw = new Set(words(agency));
  if (!aw.size) return null;
  let best = null, score = -1;
  for (const [name, url, aliases] of OPERATORS) for (const alias of aliases) {
    const a = words(alias);
    if (!a.length || !a.every(x => aw.has(x))) continue;
    const s = a.length * 1000 + alias.length;
    if (s > score) { score = s; best = { name, url }; }
  }
  return best;
}

const named = n => { const o = OPERATORS.find(x => x[0] === n); return o ? { name: o[0], url: o[1] } : null; };
const TRAIN = new Set(['HIGHSPEED_RAIL', 'LONG_DISTANCE', 'NIGHT_RAIL', 'REGIONAL_FAST_RAIL', 'REGIONAL_RAIL', 'SUBURBAN', 'RAIL']);

export function nationalRail(mode, tz) {
  if (!TRAIN.has(mode)) return null;
  const c = COUNTRY_OF_TZ[tz];
  if (!c) return null;
  if (c === 'gb') return { name: BRITISH_RAIL[0], url: BRITISH_RAIL[1] };
  return NATIONAL_RAIL[c] ? named(NATIONAL_RAIL[c]) : null;
}

const isDb = agency => { const w = words(agency); return w.includes('db') || w.join(' ').includes('deutsche bahn'); };

function localParts(iso, tz) {
  const f = new Intl.DateTimeFormat('en-CA', { timeZone: tz || 'Europe/Berlin', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
  const p = Object.fromEntries(f.formatToParts(new Date(iso)).map(x => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, time: `${p.hour}:${p.minute}` };
}

// bahn.de connection search, one adult, 2nd class, from the departure time on (checked by hand, November 2026).
export function dbSearchUrl(fromName, toName, departureIso, tz) {
  const enc = s => encodeURIComponent(s).replace(/[!'()*]/g, c => '%' + c.charCodeAt(0).toString(16).toUpperCase());
  const id = n => enc(`A=1@O=${n}@`);
  const { date, time } = localParts(departureIso, tz);
  return 'https://www.bahn.de/buchung/fahrplan/suche#' + [
    'sts=true', `so=${enc(fromName)}`, `zo=${enc(toName)}`, 'kl=2', 'r=13:16:KLASSENLOS:1',
    `soid=${id(fromName)}`, `zoid=${id(toName)}`, 'sot=ST', 'zot=ST',
    `hd=${date}T${time}:00`, 'hza=D', 'ar=false', 's=false', 'd=false', 'fm=false', 'bp=false',
  ].join('&');
}

const web = u => /^https?:\/\/[^/\s]+/i.test(u || '') ? u : null;

// One ticket link for a ride. `last` is the last ride with the same operator, for a search over several rides.
export function linkFor(l, last = l) {
  if (!l.line) return null;
  const operator = l.operator || l.line;
  const known = shopFor(operator);
  const local = known && known.name !== 'DB' && known.name !== 'FlixBus';
  if (!local && isDb(operator)) return { operator, seller: 'DB', kind: 'search', title: `Search this connection on bahn.de`, url: dbSearchUrl(l.from.name, last.to.name, l.departure, l.from.tz) };
  if (l.ticketUrl && web(l.ticketUrl)) return { operator, kind: 'booking', title: `Buy ticket: ${operator}`, url: l.ticketUrl };
  if (l.fareUrl && web(l.fareUrl)) return { operator, kind: 'fares', title: `Fares and tickets: ${operator}`, url: l.fareUrl };
  if (known) return { operator, seller: known.name, kind: 'shop', title: `Fares and tickets: ${known.name}`, url: known.url };
  if (l.agencyUrl && web(l.agencyUrl)) return { operator, kind: 'website', title: `${operator} website`, url: l.agencyUrl };
  const rail = nationalRail(l.mode, l.from.tz);
  if (rail) return { operator, seller: rail.name, kind: 'national_rail', title: `Fares and tickets: ${rail.name}`, url: rail.url };
  return null;
}

const key = s => words(s).join(' ');

// One link per operator, in the order the operators are used; operators that share a shop get it once.
// Operators without any known shop are listed so the assistant can say so instead of guessing.
export function ticketLinks(legs) {
  const rides = legs.filter(l => l.line);
  const seen = new Set(), urls = new Set(), out = [], unknown = [];
  for (const l of rides) {
    const k = key(l.operator || l.line);
    if (seen.has(k)) continue;
    seen.add(k);
    const last = [...rides].reverse().find(x => key(x.operator || x.line) === k);
    const link = linkFor(l, last);
    if (!link) { unknown.push(l.operator || l.line); continue; }
    if (urls.has(link.url)) continue;
    urls.add(link.url);
    out.push(link);
  }
  return unknown.length ? [...out, ...unknown.map(operator => ({ operator, kind: 'unknown', title: `No known ticket shop for ${operator}` }))] : out;
}

// For the ticket_links tool: an operator's shop, plus a prefilled bahn.de search when the trip is given.
export function operatorTickets({ operator, from, to, date }) {
  const known = shopFor(operator);
  const out = { operator, shop: known || undefined };
  if (!known) out.hint = `Publit does not know an official shop for "${operator}". Plan the trip with plan_trip: its ticket links also use the operator's own fare page from the timetable data.`;
  if (isDb(operator) && from && to) out.search = { kind: 'search', title: 'Search this connection on bahn.de', url: dbSearchUrl(from, to, date || new Date().toISOString(), 'Europe/Berlin') };
  if (known && known.name === 'FlixBus') out.note = 'FlixBus tickets: search the connection on the FlixBus shop.';
  return out;
}

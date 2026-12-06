// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Publit as an MCP server. Card tools (MCP Apps, works in ChatGPT and Claude): plan_trip, departures, trip_status,
// nearby_stops, service_alerts, station_exits. Plain data tools: search_places, ticket_links.
// No accounts, no tracking: requests go to the router (through a cache) and nothing about the person is stored.

import { readFileSync } from 'node:fs';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { z } from 'zod';
import { planTrip, departures, tripStatus, searchPlaces, nearbyStops, serviceAlerts, TransitError, ROUTER, MODE_GROUPS } from './transit.js';
import { stationExits } from './exits.js';
import { operatorTickets } from './tickets.js';

export const VERSION = '0.2.0';
// Bump the version in both URIs whenever card.html changes: ChatGPT and Claude cache the card by its URI.
export const WIDGET_URI = 'ui://publit/card-v4.html';
export const MCP_APP_MIME = 'text/html;profile=mcp-app';
// ChatGPT's own Apps SDK format. Same card, the widget talks to both bridges.
export const OPENAI_WIDGET_URI = 'ui://publit/card-v4-openai.html';
export const OPENAI_MIME = 'text/html+skybridge';
export const WIDGET_DOMAIN = (process.env.PUBLIT_WIDGET_DOMAIN || 'https://mcp.publit.eu').replace(/\/$/, '');
// Map style base (OpenFreeMap: free, no key, no cookies). Empty: the card draws the route as SVG only.
export const MAP_STYLE = process.env.PUBLIT_MAP_STYLE ?? 'https://tiles.openfreemap.org/styles/';
const MAP_ORIGIN = MAP_STYLE ? new URL(MAP_STYLE).origin : '';
export const WIDGET = readFileSync(new URL('../widget/card.html', import.meta.url), 'utf8')
  .replace('__PUBLIT_ASSETS__', `${WIDGET_DOMAIN}/assets`)
  .replace('__PUBLIT_MAP_STYLE__', MAP_STYLE);
export const ATTRIBUTION = 'Timetables and live data: Transitous and its open data sources (https://transitous.org/sources/), map data © OpenStreetMap contributors (https://www.openstreetmap.org/copyright).';

const lang = z.string().regex(/^[a-z]{2}$/).optional().describe('Two-letter language of the user (de, en, fr, it, ...). Used for place names.');
const time = z.string().optional().describe('ISO 8601 date-time with the local UTC offset, e.g. 2026-12-24T08:30:00+01:00. Leave out for now.');
const groups = Object.keys(MODE_GROUPS);
const modeList = z.array(z.enum(groups)).optional();
const cursor = z.string().optional().describe('laterCursor or earlierCursor from a previous result, to page to later or earlier results. Send the other arguments unchanged.');
const readOnly = { readOnlyHint: true, openWorldHint: true, destructiveHint: false, idempotentHint: true };
const card = { ui: { resourceUri: WIDGET_URI }, 'openai/outputTemplate': WIDGET_URI, 'openai/widgetAccessible': true, 'openai/resultCanProduceWidget': true };
const status = (a, b) => ({ 'openai/toolInvocation/invoking': a, 'openai/toolInvocation/invoked': b });

const hm = (iso, tz) => iso ? new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: tz || 'UTC' }) : '?';
const plus = m => m > 0 ? ` +${m}` : '';
const alertText = list => list && list.length ? `\nService alerts: ${list.map(a => a.header).join(' | ')}` : '';

function fail(e) {
  const msg = e instanceof TransitError ? e.message : 'Publit could not reach the timetable service right now. Try again in a moment.';
  return { isError: true, content: [{ type: 'text', text: msg }] };
}

export function tripText(r) {
  if (!r.itineraries.length) return `No connection found from ${r.from.name} to ${r.to.name} around that time. Suggest another time or fewer filters. Planner: ${r.openOnWeb}`;
  const lines = r.itineraries.map((it, i) => {
    const legs = it.legs.filter(l => l.line).map(l => `${l.line}${l.headsign ? ` → ${l.headsign}` : ''} (${l.from.name}${l.from.track ? `, platform ${l.from.track}` : ''} ${hm(l.departure, l.from.tz)}${plus(l.departureDelayMin)} → ${l.to.name} ${hm(l.arrival, l.to.tz)}${plus(l.arrivalDelayMin)})${l.cancelled ? ' CANCELLED' : ''}`);
    const tz0 = it.legs[0] && it.legs[0].from.tz, tz1 = it.legs.length && it.legs[it.legs.length - 1].to.tz;
    const tickets = (it.tickets || []).filter(t => t.url).map(t => `${t.seller || t.operator}: ${t.url}`);
    return `${i + 1}. ${hm(it.departure, tz0)}–${hm(it.arrival, tz1)}, ${it.durationMin} min, ${it.transfers} transfer(s): ${legs.join('; ') || 'walk'}${alertText(it.alerts)}${tickets.length ? `\n   Tickets: ${tickets.join(' · ')}` : ''}`;
  });
  return `Connections ${r.from.name} → ${r.to.name}${r.via ? ` via ${r.via.map(v => v.name).join(', ')}` : ''} (local times, +n = minutes late):\n${lines.join('\n')}\nThe Publit card shows them with a map. Open in Publit: ${r.openOnWeb}\n${ATTRIBUTION}`;
}

export function depText(r) {
  const what = r.kind === 'arrivals' ? 'Arrivals' : 'Departures';
  if (!r.departures.length) return `No ${what.toLowerCase()} found at ${r.stop.name}${r.line ? ` for line ${r.line}` : ''} for that time.${alertText(r.alerts)}`;
  return `${what} at ${r.stop.name}${r.line ? ` (line ${r.line})` : ''}:\n${r.departures.map(d => `${hm(d.departure, d.tz)}${plus(d.delayMin)} ${d.line} ${r.kind === 'arrivals' ? `from ${d.origin || '?'}` : `→ ${d.headsign || '?'}`}${d.track ? `, platform ${d.track}${d.trackChanged ? ' (changed)' : ''}` : ''}${d.cancelled ? ' CANCELLED' : ''} [tripId ${d.tripId}]`).join('\n')}${alertText(r.alerts)}\n${ATTRIBUTION}`;
}

export function runText(r) {
  const state = { not_started: 'has not departed yet', arrived: 'has arrived', cancelled: 'is CANCELLED', running: 'is on the way' }[r.state];
  const where = r.progress ? `, between ${r.progress.between[0]} and ${r.progress.between[1]}` : r.nextStop ? `, next stop ${r.nextStop}` : '';
  const late = r.realTime ? (r.delayMin > 0 ? `${r.delayMin} min late` : 'on time') : 'no live data, times are scheduled';
  return `${r.line}${r.headsign ? ` → ${r.headsign}` : ''}${r.operator ? ` (${r.operator})` : ''} ${state}${where}; ${late}.\nStops: ${r.stops.map(s => `${s.name} ${hm(s.departure || s.arrival, s.tz)}${plus(s.delayMin)}${s.track ? ` pl. ${s.track}` : ''}${s.cancelled ? ' CANCELLED' : ''}`).join(' · ')}${alertText(r.alerts)}\n${ATTRIBUTION}`;
}

export function createServer() {
  const server = new McpServer({ name: 'publit', title: 'Publit', version: VERSION, websiteUrl: 'https://publit.eu' }, {
    instructions: [
      'Publit plans public transport across Europe: local transit and long-distance trains and buses, across borders, with live delays where operators publish them. Free, no account, no tracking.',
      'Use plan_trip whenever someone asks how to get somewhere by public transport, train, bus, tram, metro or ferry. Use departures for "when does the next ... leave" (arrivals=true for "when does ... arrive"), trip_status for "where is my train / is it late" (needs a tripId from plan_trip or departures), service_alerts for "are there disruptions", nearby_stops for "where is the nearest stop", station_exits for "which exit do I take", ticket_links for "where do I buy a ticket".',
      'Places can be stations, addresses, landmarks or "lat,lon"; add the city when a name could exist in several places. Times are local; pass ISO 8601 with the UTC offset of the place.',
      'Answer in the user\'s language and keep the reply short: the Publit card shows the details. Mention delays, cancellations and service alerts when there are any. Say that times can change, and never invent connections, platforms or prices that the tools did not return. Publit does not sell tickets itself; ticket links lead to the operators\' official shops.',
    ].join(' '),
  });

  const csp = { connectDomains: MAP_ORIGIN ? [MAP_ORIGIN] : [], resourceDomains: [WIDGET_DOMAIN, ...(MAP_ORIGIN ? [MAP_ORIGIN] : [])] };
  const widgetMeta = {
    ui: { prefersBorder: true, domain: WIDGET_DOMAIN, csp },
    'openai/widgetDescription': 'Publit card: public transport connections, departures, live status of a ride, nearby stops, disruptions or station exits, with a map. The card already shows the details, so the reply can stay short.',
    'openai/widgetPrefersBorder': true,
    'openai/widgetDomain': WIDGET_DOMAIN,
    'openai/widgetCSP': { connect_domains: csp.connectDomains, resource_domains: csp.resourceDomains },
  };
  const res = (uri, mimeType) => async () => ({ contents: [{ uri, mimeType, text: WIDGET, _meta: widgetMeta }] });
  server.registerResource('publit-card', WIDGET_URI, { title: 'Publit card', description: 'Shows routes, departures, live rides, nearby stops, disruptions and station exits', mimeType: MCP_APP_MIME, _meta: widgetMeta }, res(WIDGET_URI, MCP_APP_MIME));
  server.registerResource('publit-card-openai', OPENAI_WIDGET_URI, { title: 'Publit card (ChatGPT)', description: 'Shows routes, departures, live rides, nearby stops, disruptions and station exits', mimeType: OPENAI_MIME, _meta: widgetMeta }, res(OPENAI_WIDGET_URI, OPENAI_MIME));

  const anyObj = z.object({}).passthrough();

  server.registerTool('plan_trip', {
    title: 'Plan a public transport trip',
    description: 'Find public transport connections between two places anywhere in Europe: metro, tram, bus, regional and long-distance trains, coaches and ferries, across borders, with live delays, platforms, service alerts and links to the official ticket shops. Use this whenever the user asks how to get from A to B without a car. Optional: departure or arrival time, up to two stops to pass through, only or without certain kinds of transport, a maximum number of changes, step-free routes for wheelchairs. Returns up to 6 connections and cursors for earlier/later ones.',
    inputSchema: {
      from: z.string().min(2).describe('Start: station, address, landmark or "lat,lon". Add the city if ambiguous, e.g. "Westbahnhof, Wien".'),
      to: z.string().min(2).describe('Destination, same format as from.'),
      time,
      arrive_by: z.boolean().optional().describe('true if time is the latest arrival ("be there by 9"), false/omitted for departure.'),
      via: z.array(z.string().min(2)).max(2).optional().describe('Up to two stations the trip must pass through, e.g. ["Salzburg Hbf"].'),
      only_modes: modeList.describe(`Use only these kinds of transport: ${groups.join(', ')}.`),
      exclude_modes: modeList.describe('Leave these kinds of transport out, e.g. ["long_distance_train"] for "without ICE/Railjet", ["coach"] for "no long-distance buses".'),
      max_transfers: z.number().int().min(0).max(8).optional().describe('Maximum number of changes; 0 for direct connections only.'),
      wheelchair: z.boolean().optional().describe('true for step-free routes (wheelchair, pram, heavy luggage).'),
      results: z.number().int().min(1).max(6).optional().describe('How many connections (default 4).'),
      page_cursor: cursor,
      language: lang,
    },
    outputSchema: { view: z.literal('trip'), itineraries: z.array(anyObj), from: anyObj, to: anyObj, openOnWeb: z.string(), attribution: z.string() },
    annotations: { title: 'Plan a public transport trip', ...readOnly },
    _meta: { ...card, ...status('Searching connections…', 'Connections found') },
  }, async (a) => {
    try {
      const r = await planTrip({ from: a.from, to: a.to, time: a.time, arriveBy: a.arrive_by, via: a.via, modes: a.only_modes, excludeModes: a.exclude_modes, maxTransfers: a.max_transfers, wheelchair: a.wheelchair, results: a.results || 4, pageCursor: a.page_cursor, language: a.language || 'en' });
      const query = { ...a }; delete query.page_cursor;
      return { structuredContent: { view: 'trip', ...r, query, attribution: ATTRIBUTION }, content: [{ type: 'text', text: tripText(r) }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('departures', {
    title: 'Departures or arrivals at a stop',
    description: 'Live departure board of a stop or station in Europe: next departures (or arrivals) with delays, platforms, platform changes, cancellations and service alerts. Use for "when does the next train/bus/tram leave from X", "when does the train from Y arrive at X", or to show a station\'s board. Can be filtered to one line or kinds of transport. Each entry has a tripId for trip_status.',
    inputSchema: {
      stop: z.string().min(2).describe('Stop or station name, with the city if ambiguous, e.g. "Hauptbahnhof, Graz".'),
      time,
      arrivals: z.boolean().optional().describe('true for arrivals instead of departures.'),
      line: z.string().optional().describe('Only this line or train, e.g. "U6", "S1", "RJX 165".'),
      only_modes: modeList.describe(`Only these kinds of transport: ${groups.join(', ')}.`),
      limit: z.number().int().min(1).max(30).optional().describe('How many entries (default 10).'),
      page_cursor: cursor,
      language: lang,
    },
    outputSchema: { view: z.literal('departures'), stop: anyObj, departures: z.array(anyObj), attribution: z.string() },
    annotations: { title: 'Departures or arrivals at a stop', ...readOnly },
    _meta: { ...card, ...status('Loading departures…', 'Departures loaded') },
  }, async (a) => {
    try {
      const r = await departures({ stop: a.stop, time: a.time, limit: a.limit || 10, arrivals: a.arrivals, line: a.line, modes: a.only_modes, pageCursor: a.page_cursor, language: a.language || 'en' });
      const query = { ...a }; delete query.page_cursor;
      return { structuredContent: { view: 'departures', ...r, query, attribution: ATTRIBUTION }, content: [{ type: 'text', text: depText(r) }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('trip_status', {
    title: 'Live status of a ride',
    description: 'Live status of one train, bus or tram run: where it is now (between which stops), delay, next stop, every stop with live times and platforms, cancellations and service alerts, with the route on a map. Use for "is my train late", "where is the RJX now". Needs a tripId from plan_trip or departures.',
    inputSchema: { trip_id: z.string().min(3).describe('tripId from a previous plan_trip or departures result.') },
    outputSchema: { view: z.literal('run'), line: z.string(), state: z.string(), stops: z.array(anyObj) },
    annotations: { title: 'Live status of a ride', ...readOnly },
    _meta: { ...card, ...status('Checking the ride…', 'Live status loaded') },
  }, async ({ trip_id }) => {
    try {
      const r = await tripStatus({ tripId: trip_id });
      return { structuredContent: { ...r, attribution: ATTRIBUTION }, content: [{ type: 'text', text: runText(r) }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('nearby_stops', {
    title: 'Stops nearby',
    description: 'Public transport stops and stations near a place or coordinates, nearest first, with walking distance and which kinds of transport stop there. Use for "where is the nearest metro/bus stop", "how do I get away from here" (then plan_trip or departures).',
    inputSchema: {
      place: z.string().min(2).describe('Address, landmark or "lat,lon" (e.g. the user\'s location).'),
      radius_m: z.number().int().min(100).max(1500).optional().describe('Search radius in metres (default 500).'),
      limit: z.number().int().min(1).max(25).optional().describe('How many stops (default 8).'),
      language: lang,
    },
    outputSchema: { view: z.literal('nearby'), center: anyObj, stops: z.array(anyObj) },
    annotations: { title: 'Stops nearby', ...readOnly },
    _meta: { ...card, ...status('Looking for stops…', 'Stops found') },
  }, async (a) => {
    try {
      const r = await nearbyStops({ place: a.place, radius: a.radius_m || 500, limit: a.limit || 8, language: a.language || 'en' });
      const text = r.stops.length ? `Stops within ${r.radiusM} m of ${r.center.name}:\n${r.stops.map(s => `${s.name}: ${s.distanceM} m (~${s.walkMin} min walk)${s.modes.length ? `, ${s.modes.join('/').toLowerCase()}` : ''}`).join('\n')}` : `No stops within ${r.radiusM} m of ${r.center.name}. Try a larger radius.`;
      return { structuredContent: { view: 'nearby', ...r, attribution: ATTRIBUTION }, content: [{ type: 'text', text }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('service_alerts', {
    title: 'Disruptions at a station',
    description: 'Disruptions at a station or on one line there, for the next hours: operator service alerts (works, replacement buses, strikes), cancelled rides and rides 5+ minutes late. Use for "are there any problems on the U4", "is Wien Hbf disrupted", or before a time-critical trip. Only as complete as the operators\' live data; say so when few rides have live data.',
    inputSchema: {
      stop: z.string().min(2).describe('Station or stop name, with the city if ambiguous.'),
      line: z.string().optional().describe('Only this line, e.g. "U4" or "S7".'),
      language: lang,
    },
    outputSchema: { view: z.literal('alerts'), stop: anyObj, alerts: z.array(anyObj), cancelled: z.array(anyObj), delayed: z.array(anyObj) },
    annotations: { title: 'Disruptions at a station', ...readOnly },
    _meta: { ...card, ...status('Checking for disruptions…', 'Disruptions checked') },
  }, async (a) => {
    try {
      const r = await serviceAlerts({ stop: a.stop, line: a.line, language: a.language || 'en' });
      const parts = [];
      if (r.alerts.length) parts.push(`Service alerts:\n${r.alerts.map(x => `- ${x.header}${x.description ? `: ${x.description.slice(0, 300)}` : ''}`).join('\n')}`);
      if (r.cancelled.length) parts.push(`Cancelled: ${r.cancelled.map(d => `${hm(d.departure, d.tz)} ${d.line} → ${d.headsign || '?'}`).join(', ')}`);
      if (r.delayed.length) parts.push(`Delayed: ${r.delayed.map(d => `${hm(d.departure, d.tz)} ${d.line} → ${d.headsign || '?'} +${d.delayMin}`).join(', ')}`);
      const text = `${r.stop.name}${r.line ? `, line ${r.line}` : ''}: ${parts.length ? '\n' + parts.join('\n') : 'no disruptions reported'}.\nChecked ${r.checked} upcoming rides, ${r.withLiveData} with live data.\n${ATTRIBUTION}`;
      return { structuredContent: { view: 'alerts', ...r, attribution: ATTRIBUTION }, content: [{ type: 'text', text }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('station_exits', {
    title: 'Station exits',
    description: 'Exits and entrances of a metro or railway station from OpenStreetMap, with the number or letter on the sign, name, step-free access and lifts, on a map. With "towards", the exit closest to where the person is going comes first. Use for "which exit do I take at Stephansplatz for the Cathedral".',
    inputSchema: {
      station: z.string().min(2).describe('Station name, with the city if ambiguous.'),
      towards: z.string().optional().describe('Where the person wants to go after leaving the station (address or landmark).'),
      language: lang,
    },
    outputSchema: { view: z.literal('exits'), station: anyObj, exits: z.array(anyObj) },
    annotations: { title: 'Station exits', ...readOnly },
    _meta: { ...card, ...status('Looking up exits…', 'Exits found') },
  }, async (a) => {
    try {
      const r = await stationExits({ station: a.station, towards: a.towards, language: a.language || 'en' });
      const lab = e => `${e.ref ? `exit ${e.ref}` : 'unnumbered exit'}${e.name ? ` (${e.name})` : ''}${e.wheelchair ? ', step-free' : ''}${e.elevator ? ', lift' : ''}`;
      const text = r.exits.length
        ? `${r.station.name}: ${r.exits.length} exits mapped${r.best ? `. Best exit towards ${r.towards.name}: ${lab(r.best)}, ${r.best.toTargetM} m from there` : ''}.\n${r.exits.slice(0, 15).map(e => `${lab(e)}, ${e.distanceM} m from the station centre`).join('\n')}\nExit data © OpenStreetMap contributors.`
        : `No exits of ${r.station.name} are mapped in OpenStreetMap. Tell the user to follow the station signs.`;
      return { structuredContent: { ...r, attribution: 'Exit data © OpenStreetMap contributors (https://www.openstreetmap.org/copyright).' }, content: [{ type: 'text', text }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('search_places', {
    title: 'Find stops and places',
    description: 'Look up stops, stations, addresses and landmarks in Europe by name, to check which place the user means before planning (several "Hauptbahnhof"s, same street names in different cities). Returns name, kind, area, country and coordinates.',
    inputSchema: {
      query: z.string().min(2).describe('Name to look up, e.g. "Hauptbahnhof Graz", "Prater".'),
      stops_only: z.boolean().optional().describe('true to return only public transport stops.'),
      limit: z.number().int().min(1).max(10).optional().describe('How many results (default 5).'),
      language: lang,
    },
    annotations: { title: 'Find stops and places', ...readOnly },
  }, async ({ query, stops_only, limit, language }) => {
    try {
      const places = await searchPlaces(query, { language: language || 'en', stopsOnly: !!stops_only, limit: limit || 5 });
      const text = places.length ? places.map((p, i) => `${i + 1}. ${p.name} (${p.type}${p.area ? `, ${p.area}` : ''}${p.country ? `, ${p.country}` : ''}) ${p.lat.toFixed(5)},${p.lon.toFixed(5)}`).join('\n') : `Nothing found for "${query}".`;
      return { structuredContent: { places }, content: [{ type: 'text', text }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('ticket_links', {
    title: 'Where to buy tickets',
    description: 'The official ticket shop of a European railway, bus company or city network (e.g. ÖBB, DB, SNCF, Wiener Linien, BVG, ATM Milano), and a prefilled bahn.de search for DB trains when start and destination are given. Use for "where do I buy a ticket for ...". For the tickets of one specific connection, plan_trip already returns links per operator. Publit does not sell tickets or show prices.',
    inputSchema: {
      operator: z.string().min(2).describe('Operator or network as written in the timetable, e.g. "ÖBB", "Wiener Linien", "DB Regio AG Bayern".'),
      from: z.string().optional().describe('Start station (for a prefilled search, DB only).'),
      to: z.string().optional().describe('Destination station (for a prefilled search, DB only).'),
      date: time,
    },
    annotations: { title: 'Where to buy tickets', readOnlyHint: true, openWorldHint: false, destructiveHint: false, idempotentHint: true },
  }, async (a) => {
    const r = operatorTickets(a);
    const text = [r.shop ? `${r.shop.name} official tickets: ${r.shop.url}` : r.hint, r.search ? `Prefilled search: ${r.search.url}` : '', r.note || ''].filter(Boolean).join('\n');
    return { structuredContent: r, content: [{ type: 'text', text }] };
  });

  return server;
}

export { ROUTER };

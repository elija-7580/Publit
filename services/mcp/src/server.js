// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// Publit as an MCP server. Four tools: plan_trip and departures render the Publit card (MCP Apps, works in ChatGPT
// and Claude), search_places and trip_status are plain data tools. No accounts, no tracking: requests go straight
// to the router and nothing about the person is stored.

import { readFileSync } from 'node:fs';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { z } from 'zod';
import { planTrip, departures, tripStatus, searchPlaces, TransitError, ROUTER } from './transit.js';

// Bump the version in both URIs whenever card.html changes: ChatGPT and Claude cache the card by its URI.
export const WIDGET_URI = 'ui://publit/card-v3.html';
export const MCP_APP_MIME = 'text/html;profile=mcp-app';
// ChatGPT's own Apps SDK format. Same card, the widget talks to both bridges.
export const OPENAI_WIDGET_URI = 'ui://publit/card-v3-openai.html';
export const OPENAI_MIME = 'text/html+skybridge';
const WIDGET_DOMAIN = process.env.PUBLIT_WIDGET_DOMAIN || 'https://mcp.publit.eu';
const WIDGET = readFileSync(new URL('../widget/card.html', import.meta.url), 'utf8');
const ATTRIBUTION = 'Timetables and live data: Transitous and its open data sources (https://transitous.org/sources/), map data © OpenStreetMap contributors (https://www.openstreetmap.org/copyright).';

const lang = z.string().regex(/^[a-z]{2}$/).optional().describe('Two-letter language of the user (de, en, fr, it, ...). Used for place names.');
const ui = { ui: { resourceUri: WIDGET_URI }, 'openai/outputTemplate': WIDGET_URI, 'openai/widgetAccessible': false, 'openai/resultCanProduceWidget': true };
const readOnly = { readOnlyHint: true, openWorldHint: true, destructiveHint: false, idempotentHint: true };

const hm = (iso, tz) => new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: tz || 'UTC' });

function fail(e) {
  const msg = e instanceof TransitError ? e.message : 'Publit could not reach the timetable service right now. Try again in a moment.';
  return { isError: true, content: [{ type: 'text', text: msg }] };
}

function tripText(r) {
  if (!r.itineraries.length) return `No connection found from ${r.from.name} to ${r.to.name} around that time. Suggest another time. Planner: ${r.openOnWeb}`;
  const lines = r.itineraries.map((it, i) => {
    const legs = it.legs.filter(l => l.line).map(l => `${l.line}${l.headsign ? ` → ${l.headsign}` : ''} (${l.from.name}${l.from.track ? `, platform ${l.from.track}` : ''} ${hm(l.departure, l.from.tz)}${l.departureDelayMin ? ` +${l.departureDelayMin}` : ''} → ${l.to.name} ${hm(l.arrival, l.to.tz)})${l.cancelled ? ' CANCELLED' : ''}`);
    const tz0 = it.legs[0] && it.legs[0].from.tz, tz1 = it.legs.length && it.legs[it.legs.length - 1].to.tz;
    return `${i + 1}. ${hm(it.departure, tz0)}–${hm(it.arrival, tz1)}, ${it.durationMin} min, ${it.transfers} transfer(s): ${legs.join('; ') || 'walk'}`;
  });
  return `Connections ${r.from.name} → ${r.to.name} (local times):\n${lines.join('\n')}\nThe Publit card above shows them with a map. Open in Publit: ${r.openOnWeb}\n${ATTRIBUTION}`;
}

export function createServer() {
  const server = new McpServer({ name: 'publit', title: 'Publit', version: '0.1.0', websiteUrl: 'https://publit.eu' }, {
    instructions: 'Publit plans public transport across Europe (local transit and long-distance trains/buses, with live delays where operators publish them). Use plan_trip whenever someone asks how to get somewhere by public transport, train, bus, tram or metro; use departures for "when does the next ... leave". Answer in the user\'s language and keep the reply short, the card shows the details. Always mention that times can change and link the Publit planner.',
  });

  const widgetMeta = {
    ui: { prefersBorder: true, domain: WIDGET_DOMAIN, csp: { connectDomains: [], resourceDomains: [] } },
    'openai/widgetDescription': 'Publit shows the public transport connections or departures as a card with a small route map.',
    'openai/widgetPrefersBorder': true,
    'openai/widgetDomain': WIDGET_DOMAIN,
    'openai/widgetCSP': { connect_domains: [], resource_domains: [] },
  };
  const card = (uri, mimeType) => async () => ({ contents: [{ uri, mimeType, text: WIDGET, _meta: widgetMeta }] });
  server.registerResource('publit-card', WIDGET_URI, { title: 'Publit card', description: 'Shows routes and departures', mimeType: MCP_APP_MIME, _meta: widgetMeta }, card(WIDGET_URI, MCP_APP_MIME));
  server.registerResource('publit-card-openai', OPENAI_WIDGET_URI, { title: 'Publit card (ChatGPT)', description: 'Shows routes and departures', mimeType: OPENAI_MIME, _meta: widgetMeta }, card(OPENAI_WIDGET_URI, OPENAI_MIME));

  server.registerTool('plan_trip', {
    title: 'Plan a public transport trip',
    description: 'Find public transport connections between two places anywhere in Europe: local transit (metro, tram, bus) and long-distance trains and buses, across borders, with live delays where available. Use this whenever the user asks how to get from A to B by public transport, train or bus. Places can be stations, addresses, landmarks or "lat,lon".',
    inputSchema: {
      from: z.string().min(2).describe('Start: station, address, landmark or "lat,lon". Add the city if ambiguous, e.g. "Westbahnhof, Wien".'),
      to: z.string().min(2).describe('Destination, same format as from.'),
      time: z.string().optional().describe('ISO 8601 date-time with offset, e.g. 2026-12-24T08:30:00+01:00. Leave out for now.'),
      arrive_by: z.boolean().optional().describe('true if time is the latest arrival instead of the departure.'),
      language: lang,
    },
    outputSchema: { view: z.literal('trip'), itineraries: z.array(z.any()), from: z.any(), to: z.any(), openOnWeb: z.string(), attribution: z.string() },
    annotations: { title: 'Plan a public transport trip', ...readOnly },
    _meta: { ...ui, 'openai/toolInvocation/invoking': 'Searching connections…', 'openai/toolInvocation/invoked': 'Connections found' },
  }, async ({ from, to, time, arrive_by, language }) => {
    try {
      const r = await planTrip({ from, to, time, arriveBy: arrive_by, language: language || 'en' });
      return { structuredContent: { view: 'trip', ...r, attribution: ATTRIBUTION }, content: [{ type: 'text', text: tripText(r) }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('departures', {
    title: 'Next departures at a stop',
    description: 'Upcoming departures at a public transport stop or station in Europe, with live delays and platforms where available. Use for "when does the next train/bus/tram leave from X".',
    inputSchema: {
      stop: z.string().min(2).describe('Stop or station name, with the city if ambiguous, e.g. "Hauptbahnhof, Graz".'),
      time: z.string().optional().describe('ISO 8601 date-time. Leave out for now.'),
      limit: z.number().int().min(1).max(30).optional().describe('How many departures (default 10).'),
      language: lang,
    },
    outputSchema: { view: z.literal('departures'), stop: z.any(), departures: z.array(z.any()), attribution: z.string() },
    annotations: { title: 'Next departures at a stop', ...readOnly },
    _meta: { ...ui, 'openai/toolInvocation/invoking': 'Loading departures…', 'openai/toolInvocation/invoked': 'Departures loaded' },
  }, async ({ stop, time, limit, language }) => {
    try {
      const r = await departures({ stop, time, limit: limit || 10, language: language || 'en' });
      const text = r.departures.length
        ? `Departures at ${r.stop.name}:\n${r.departures.map(d => `${hm(d.departure, d.tz)}${d.delayMin ? ` (+${d.delayMin})` : ''} ${d.line} → ${d.headsign || '?'}${d.track ? `, platform ${d.track}` : ''}${d.cancelled ? ' CANCELLED' : ''}`).join('\n')}\n${ATTRIBUTION}`
        : `No departures found at ${r.stop.name} for that time.`;
      return { structuredContent: { view: 'departures', ...r, attribution: ATTRIBUTION }, content: [{ type: 'text', text }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('trip_status', {
    title: 'Live status of a trip',
    description: 'Live status of one train, bus or tram run: delays per stop, cancellations, next stop. Needs a tripId from plan_trip or departures.',
    inputSchema: { trip_id: z.string().min(3).describe('tripId from a previous plan_trip or departures result.') },
    annotations: { title: 'Live status of a trip', ...readOnly },
  }, async ({ trip_id }) => {
    try {
      const r = await tripStatus({ tripId: trip_id });
      return { structuredContent: r, content: [{ type: 'text', text: JSON.stringify(r) }] };
    } catch (e) { return fail(e); }
  });

  server.registerTool('search_places', {
    title: 'Find stops and places',
    description: 'Look up stops, stations and addresses in Europe by name, to check which place the user means before planning.',
    inputSchema: { query: z.string().min(2), stops_only: z.boolean().optional(), language: lang },
    annotations: { title: 'Find stops and places', ...readOnly },
  }, async ({ query, stops_only, language }) => {
    try {
      const places = await searchPlaces(query, { language: language || 'en', stopsOnly: !!stops_only });
      return { structuredContent: { places }, content: [{ type: 'text', text: JSON.stringify(places) }] };
    } catch (e) { return fail(e); }
  });

  return server;
}

export { ROUTER };

<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich -->

# Publit for AI assistants (MCP server + card)

When someone asks ChatGPT, Claude or another assistant "how do I get from A to B by public transport?", the assistant can call Publit and show the answer as a **Publit card**: connections with lines, platforms, live delays and a small route map, plus "Open in Publit". Works across Europe, local and long distance, without an account.

Status: **test operation** at `https://mcp.publit.eu/mcp` (ChatGPT developer mode, Claude custom connector). Not listed in any directory yet.

## Tools

| Tool | Card | What it does |
|---|---|---|
| `plan_trip` | trip | Connections between two places (stations, addresses, landmarks, `lat,lon`): time or "arrive by", up to two `via` stations, `only_modes` / `exclude_modes`, `max_transfers`, step-free (`wheelchair`), earlier/later pages. Each connection has delays, platforms (and platform changes), stops on the way, service alerts and **ticket links** per operator. |
| `departures` | departures | Departure or arrival board of a stop, optionally one line or kinds of transport, with live delays, platform changes, cancellations, alerts. Tap a row for its live status. |
| `trip_status` | run | Live status of one ride from a `tripId`: where it is (between which stops), delay, every stop, the route on a map. "Refresh" in the card. |
| `nearby_stops` | nearby | Stops around a place or the user's position, with walking distance and modes. Tap a stop for its departures. |
| `service_alerts` | alerts | Disruptions at a station or on one line: operator alerts, cancelled rides, rides 5+ min late. |
| `station_exits` | exits | Exits of a metro/railway station from OpenStreetMap (number on the sign, name, step-free, lift); with `towards`, the best exit first. |
| `search_places` | – | Look up stops and places to check what the person means. |
| `ticket_links` | – | Official ticket shop of an operator or network (97 operators, same list as the app), prefilled bahn.de search for DB. |

Mode groups: `long_distance_train`, `regional_train`, `metro`, `tram`, `bus`, `coach`, `ferry`, `cable_car`.

All tools are read-only. Every tool description, parameter and the server instructions tell the assistant when to use what, to answer briefly in the user's language, to mention delays and alerts, and never to invent connections or prices.

### The card

One MCP Apps resource (`ui://publit/card-v4.html`, `text/html;profile=mcp-app`) plus the ChatGPT alias (`openai/outputTemplate`, `text/html+skybridge`), so the same server renders in ChatGPT and Claude. Six views (trip, departures, run, nearby, alerts, exits), light/dark, German/English after the host's locale. The card can call Publit's own tools (later connections, live status, departures of a nearby stop) through the host bridge, with a back button.

Map: the route is drawn as SVG at once (no network). When the host allows it, a real map loads underneath: MapLibre GL JS (BSD-3-Clause) served from `mcp.publit.eu/assets`, vector tiles from [OpenFreeMap](https://openfreemap.org) (free, no key, no cookies), OpenStreetMap data. The map servers only see which map area is shown. If the script or tiles are blocked (CSP), the SVG stays. `PUBLIT_MAP_STYLE=` (empty) turns the map off.

### Light on Transitous

- Cache in memory (only upstream answers, never who asked): places 24 h, nearby stops 1 h, routes 60 s, boards 30 s, live rides 15 s, station exits 7 days. "Now" is rounded to the minute and identical requests in flight share one call.
- Daily budget for `/plan`: `PUBLIT_PLAN_BUDGET` (default 700, Transitous asks to talk to them above ~720 a day). When it is used up, the tool says so and points to publit.eu.
- Per-client limit on `/mcp`: `PUBLIT_RATE_PER_MIN` (default 60). Client addresses are kept in memory for one minute only.
- `GET /health` shows the cache hit rate and today's plan count.

## Run

```bash
npm ci
npm start            # Streamable HTTP on http://127.0.0.1:8791/mcp (stateless)
npm run stdio        # local mode for Claude Desktop / Claude Code
npm test
```

Environment: `PORT`, `HOST`, `PUBLIT_ROUTER` (MOTIS 2 base URL, default `https://api.transitous.org`; switch to Publit's own MOTIS server later), `PUBLIT_USER_AGENT`, `PUBLIT_PLAN_BUDGET`, `PUBLIT_RATE_PER_MIN`, `PUBLIT_CACHE_ENTRIES`, `PUBLIT_MAP_STYLE`, `PUBLIT_WIDGET_DOMAIN`, `PUBLIT_OVERPASS` (comma-separated Overpass mirrors), `OPENAI_APPS_CHALLENGE` (domain-verification token served at `/.well-known/openai-apps-challenge`).

Try it in ChatGPT: Settings → Apps → Advanced → Developer mode, then add a connector with the public HTTPS URL of `/mcp` (for a local test, a tunnel such as `cloudflared tunnel --url http://127.0.0.1:8791`). In Claude: Settings → Connectors → Add custom connector with the same URL.

## Deploy (test, mcp.publit.eu)

`bash services/mcp/deploy/einrichten.sh` from the Mac (checkout on `main`): checks the DNS record, creates the user `publit-mcp`, uploads only `services/mcp`, runs it as systemd `publit-mcp` on the Docker gateway, opens the firewall for the Caddy container and adds a Caddy block (with backup and rollback if validation fails). `--entfernen` removes everything again. Optional settings go to `/etc/publit-mcp.env` on the server (e.g. `PUBLIT_ROUTER`, `OPENAI_APPS_CHALLENGE`).

## Privacy

No accounts, no cookies, no request logs. The server forwards the place names and time to the router (and, for station exits, the station's position to OpenStreetMap's Overpass API) and returns the result; nothing about the person is stored. The map in the card loads tiles from OpenFreeMap, which sees the map area but not who asks.

## Before any public listing (open points)

- **Data licence:** Transitous (transitous.org/api) allows only open-source, non-commercial, light use, asks to coordinate above ~720 `/plan` requests a day, and does not allow commercial use, and OpenAI's plugin guidelines require permission for third-party APIs and reject "pass-through" connectors. A directory listing needs either Transitous' written OK or Publit's own MOTIS server (`PUBLIT_ROUTER`).
- **Directory requirements:** verified developer/organisation, public HTTPS endpoint on a Publit domain (e.g. `mcp.publit.eu`), privacy policy, terms, support URL, icon, demo video, 5 positive + 3 negative test cases.
- Attribution of the data sources is shown on every card and in every text answer.

## Test prompts (for the directory submission)

Should use Publit:
1. "How do I get from Wien Westbahnhof to Salzburg tomorrow at 8, no long-distance buses?" → `plan_trip` with `exclude_modes: ["coach"]`, card with tickets (ÖBB/WESTbahn).
2. "When does the next U2 leave Praterstern?" → `departures` with `line: "U2"`.
3. "Is my train late?" after a plan → `trip_status` with the ride's `tripId`, card shows where it is.
4. "Which exit do I take at Stephansplatz for the Haas-Haus?" → `station_exits` with `towards`.
5. "Any disruptions at München Hbf right now?" → `service_alerts`.

Should not use Publit (or say it cannot):
1. "Book me a seat on the ICE to Berlin." → Publit does not sell tickets; at most `ticket_links`.
2. "How long does it take to drive from Graz to Linz?" → not public transport.
3. "What does a monthly pass in Vienna cost?" → Publit has no prices; it must not invent one.

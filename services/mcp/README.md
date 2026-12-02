<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich -->

# Publit for AI assistants (MCP server + card)

When someone asks ChatGPT, Claude or another assistant "how do I get from A to B by public transport?", the assistant can call Publit and show the answer as a **Publit card**: connections with lines, platforms, live delays and a small route map, plus "Open in Publit". Works across Europe, local and long distance, without an account.

Status: **prototype**. Not deployed, not submitted to any directory.

## Tools

| Tool | Card | What it does |
|---|---|---|
| `plan_trip` | yes | Connections between two places (stations, addresses, landmarks, `lat,lon`), optional time and "arrive by". |
| `departures` | yes | Next departures at a stop, with live delays and platforms. |
| `trip_status` | no | Live status of one run (per-stop delays, cancellations, next stop), from a `tripId`. |
| `search_places` | no | Look up stops and places to check what the person means. |

All tools are read-only. The card is an [MCP Apps](https://modelcontextprotocol.io/extensions/apps) resource (`ui://publit/card-v1.html`, `text/html;profile=mcp-app`) with the ChatGPT alias `openai/outputTemplate`, so the same server renders in ChatGPT and Claude. The card is one self-contained HTML file and makes **no network requests**: the map is drawn from the leg geometry as SVG, so no tile server sees where people travel.

## Run

```bash
npm ci
npm start            # Streamable HTTP on http://127.0.0.1:8791/mcp (stateless)
npm run stdio        # local mode for Claude Desktop / Claude Code
npm test
```

Environment: `PORT`, `HOST`, `PUBLIT_ROUTER` (MOTIS 2 base URL, default `https://api.transitous.org`; switch to Publit's own MOTIS server later), `PUBLIT_USER_AGENT`, `OPENAI_APPS_CHALLENGE` (domain-verification token served at `/.well-known/openai-apps-challenge`).

Try it in ChatGPT: Settings → Apps → Advanced → Developer mode, then add a connector with the public HTTPS URL of `/mcp` (for a local test, a tunnel such as `cloudflared tunnel --url http://127.0.0.1:8791`). In Claude: Settings → Connectors → Add custom connector with the same URL.

## Deploy (test, mcp.publit.eu)

`bash services/mcp/deploy/einrichten.sh` from the Mac (checkout on `main`): checks the DNS record, creates the user `publit-mcp`, uploads only `services/mcp`, runs it as systemd `publit-mcp` on the Docker gateway, opens the firewall for the Caddy container and adds a Caddy block (with backup and rollback if validation fails). `--entfernen` removes everything again. Optional settings go to `/etc/publit-mcp.env` on the server (e.g. `PUBLIT_ROUTER`, `OPENAI_APPS_CHALLENGE`).

## Privacy

No accounts, no cookies, no request logs. The server forwards the place names and time to the router and returns the result; nothing about the person is stored.

## Before any public listing (open points)

- **Data licence:** Transitous (transitous.org/api) allows only open-source, non-commercial, light use, asks to coordinate above ~720 `/plan` requests a day, and does not allow commercial use, and OpenAI's plugin guidelines require permission for third-party APIs and reject "pass-through" connectors. A directory listing needs either Transitous' written OK or Publit's own MOTIS server (`PUBLIT_ROUTER`).
- **Directory requirements:** verified developer/organisation, public HTTPS endpoint on a Publit domain (e.g. `mcp.publit.eu`), privacy policy, terms, support URL, icon, demo video, 5 positive + 3 negative test cases.
- Attribution of the data sources is shown on every card and in every text answer.

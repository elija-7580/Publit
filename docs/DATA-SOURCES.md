# Data sources beyond Transitous

Research notes (checked from a server in Europe, 14 Oct 2026). "Works" means the endpoint answered with data without a key at that time. Feeds change; check again before relying on one.

## 1. Bike, scooter, moped and car sharing

### What Publit already gets
Transitous (`/api/v1/rentals`, used by the app) imports GBFS feeds listed in its feed config (mostly via transitland-atlas ids). Coverage by city (30 × 30 km box around the centre):

| City | In Transitous today |
|---|---|
| Munich | Call a Bike, Dott, MyRadl |
| Berlin | Call a Bike, Dott, Flinkster, nextbike |
| Hamburg | Flinkster only (no StadtRAD) |
| Cologne | Call a Bike, Flinkster, Zeus, nextbike |
| Vienna | WienMobil Rad only |
| Zurich | Bolt, Dott, Lime, Voi, Bird, Mobility, Velospot, carvelo, Zeus, … |
| Paris | Dott, Lime, Vélib', Voi, Zeus |
| Lyon | Citiz, Dott, Leo and Go, Vélo'v, Zeus |
| Brussels | Villo!, Zeus |
| Amsterdam, London, Madrid, Lisbon, Milan | Zeus only |
| Barcelona | Clem', Zeus |
| Oslo | Bolt, Getaround, Hyre, Oslo Bysykkel, Ryde, Voi |
| Stockholm | Voi |
| Budapest | MOL Bubi |
| Dublin, Rome, Copenhagen, Warsaw, Prague, Tallinn, Riga, Vilnius | nothing |

### Public GBFS feeds that work without a key but are missing in Transitous

| Provider | Cities | Auto-discovery URL |
|---|---|---|
| Bird | Munich, Madrid, Barcelona, Lisbon, Milan, Rome, Helsinki | `https://mds.bird.co/gbfs/v2/public/<city>/gbfs.json` |
| Donkey Republic | Munich, Copenhagen, Budapest (catalogue lists more) | `https://stables.donkey.bike/api/public/gbfs/3.0/donkey_<city>/gbfs.json` |
| Dott | Cologne, Brussels, Copenhagen | `https://gbfs.api.ridedott.com/public/v2/<city>/gbfs.json` |
| KVB-Rad (nextbike) | Cologne | `https://gbfs.nextbike.net/maps/gbfs/v2/nextbike_kg/gbfs.json` |
| Bolt | Brussels | `https://mds.bolt.eu/gbfs/3/336/gbfs` |
| Lime | Brussels | `https://data.lime.bike/api/partners/v2/gbfs/brussels/gbfs.json` |
| Felyx (mopeds) | Brussels, Amsterdam | `https://maas.zeus.cooltra.com/gbfs/<city>/3.0/en/gbfs.json` |
| Cooltra (mopeds) | Madrid, Rome (catalogue lists Milan, Barcelona) | same pattern as Felyx |
| Check (mopeds) | Netherlands | `https://api.ridecheck.app/gbfs/v3/<city>/gbfs.json` |
| Dublinbikes, Vilnius Cyclocity (JCDecaux) | Dublin, Vilnius | `https://api.cyclocity.fr/contracts/<city>/gbfs/v3/gbfs.json` |
| Moby | Dublin | via `api.sharebike.com` (see MobilityData catalog) |
| BiciMAD, Bicing | Madrid, Barcelona | `https://<city>.publicbikesystem.net/customer/gbfs/v3.0/gbfs.json` |
| AMBici (nextbike) | Barcelona area | `https://gbfs.nextbike.net/maps/gbfs/v2/nextbike_bs/gbfs.json` |
| BikeMi | Milan | `https://gbfs.urbansharing.com/bikemi.com/gbfs.json` |

Not usable without an agreement or key: StadtRAD Hamburg (DB API Marketplace "Shared Mobility GBFS", free key), Pony (key), Bleeper Dublin (HTTP 421), most Voi cities (random feed ids, 401), Lime Hamburg (404). Lime, Bolt and Voi publish open GBFS only where a city requires it.

### Catalogues and aggregators
- **MobilityData GBFS catalogue** – `https://raw.githubusercontent.com/MobilityData/gbfs/master/systems.csv`: 1,263 systems, 1,013 in Europe, almost all without authentication. The best list to keep Publit's coverage current.
- **MobiData BW** – `https://api.mobidata-bw.de/sharing/gbfs/`: 106 systems for Baden-Württemberg and neighbours (incl. Voi, Bolt, Lime, Bird), no key.
- **CityBikes** – `https://api.citybik.es/v2/networks`: docked bike share worldwide, free, no key (own format, not GBFS).

### Recommendation
1. **Upstream first:** add the missing feeds to Transitous (pull request to `public-transport/transitous`, `feeds/<country>.json`, entries with `"spec": "gbfs"` and the auto-discovery URL). Publit then gets them on the map and in routing without app changes, and so does everyone else.
2. **Optional app-side fallback:** fetch GBFS `free_bike_status` / `vehicle_status` and `station_status` directly for the visible map area from a small curated list (above), only where Transitous has nothing. Cache 60 s, respect `ttl`.

## 2. Backup timetable and journey APIs (if Transitous is down or thin)

| API | Coverage | Key | Status 14 Oct 2026 | Notes |
|---|---|---|---|---|
| `v6.vbb.transport.rest`, `v6.bvg.transport.rest` | Berlin/Brandenburg | no | works | HAFAS-based REST (journeys, departures, live) |
| `v6.db.transport.rest` | Germany (DB) | no | **down (503)** | community service, unreliable |
| `transport.opendata.ch` | Switzerland | no | works | connections, stationboard |
| Entur Journey Planner v3 (GraphQL) `api.entur.io/journey-planner/v3/graphql` | Norway | no (header `ET-Client-Name`) | works | full routing incl. realtime |
| TfL Unified API `api.tfl.gov.uk` | London | optional (rate limit) | works | journeys, arrivals, BikePoint (Santander Cycles), lift disruptions |
| Wiener Linien OGD `wienerlinien.at/ogd_realtime/monitor?stopId=` | Vienna | no | works | realtime departures, elevator outages |
| SL Transport `transport.integration.sl.se/v1` | Stockholm | no | works | departures, deviations |
| iRail `api.irail.be/v1/connections/` | Belgium (SNCB) | no | works | connections, liveboard |
| Self-hosted MOTIS (`europe.motis-project.de` demo answers) | Europe | – | works (demo) | same engine and API as Transitous; **not used by the app** (see "In the app" below); an own instance with Transitous' config would be a drop-in backup |
| Digitransit | Finland | free key | – | |
| Navitia / SNCF API | France / SNCF | free token | 401 without | |
| Rejseplanen | Denmark | free key | – | |
| Trafiklab ResRobot | Sweden | free key | – | |
| NS API | Netherlands | free key | – | |
| DB API Marketplace (Timetables, StaDa, FaSta) | Germany | free key | – | also elevator status (FaSta) and StadtRAD |
| IDFM PRIM | Île-de-France | free key | – | realtime, disruptions |
| Golemio | Prague | free key | – | realtime vehicles |
| BKK Futár | Budapest | free key | – | |
| UK Bus Open Data (BODS) | England buses | free key | 401 without | timetables + SIRI-VM vehicle positions |
| National Rail Darwin | Great Britain rail | free key | – | |
| Transport for Ireland | Ireland | free key | – | GTFS-RT |
| OASA telematics `telematics.oasa.gr/api/` | Athens buses | no | no answer from the test server | Athens buses; Transitous now has Athens too (see COVERAGE.md), so only needed for extra live data; test from a device |
| İBB open data `data.ibb.gov.tr` | Istanbul | no | works (catalogue) | GTFS and IETT data sets |
| ViaggiaTreno | Italy (Trenitalia) | no | 403 from the test server | unofficial |
| Transitland, Mobility Database API | worldwide feed catalogues | free key | – | for finding feeds, not routing |

### In the app
**Transitous only.** Build 29 briefly failed over to `https://europe.motis-project.de` (the MOTIS project's demo instance); that was removed again in build 42 (commit 939b386, `TransitousClient(backups: [])`), because the Transitous policy does not allow other MOTIS servers as a fallback. Publit talks to `api.transitous.org` and nothing else for routing, departures, map and search. The list of backup servers still exists in the client (empty, and `backupServer` for tests), so an own MOTIS instance could be added later.

Since build 66 two more hosts, both outside routing: **Overpass** (`overpass-api.de`, fallback `overpass.kumi.systems`; since build 170 only where Publit's own exit file `publit.eu/exits/v1/<tile>.json` has nothing) for numbered station exits (only the exit's coordinate, `StationExits`, can be turned off in Settings), and **publit.eu/api/wishes** for the in-app wish list (only when that screen is opened). Since 18 Dec 2026 also **publit.eu/r** (Publit-core `services/links`): only when someone taps Share on a route, the app posts the route link (names and coordinates of start and destination, departure, itinerary ID), language, time zone and arrival and gets a short link `publit.eu/r/…` with a link preview; stored without IP, deleted 30 days after the trip; no answer within 3 s means the long link (`ShortLinks`, iOS and Android).

### Recommendation
- Keep Transitous as the only source for routing. Add a small **fallback layer** used only when Transitous fails or returns nothing: per country one adapter (Entur, opendata.ch, TfL, Wiener Linien, SL, VBB/BVG, iRail) for departures first, journeys later. Services that need a key must not ship the key in the app (proxy or user-supplied).
- Longer term the most robust backup is a second MOTIS instance with the Transitous configuration.

## 3. Other useful data

- **Station entrances, exits, elevators, platforms (OpenStreetMap)** via Overpass (`overpass-api.de`, `overpass.kumi.systems`): `railway=subway_entrance`, `highway=elevator`, `public_transport=platform`. Free, no key; the main instance was overloaded (504) during the test, so cache results per station and use a fallback instance. Since build 170 Publit keeps its own copy for Europe: `publit.eu/exits/v1/<tile>.json` (0.25° tiles), made once a month from the Geofabrik Europe extract with osmium (publit-site `tools/exits.py`, workflow `exits.yml`), ODbL, © OpenStreetMap contributors; the apps and the MCP tool `station_exits` read it first and ask Overpass only where no file exists. In use for station exits (`StationExits`: `railway=subway_entrance`/`train_station_entrance`/`public_transport=entrance`, signed by `ref` or `name`, for metro and railway stations, per station, in memory, with the fallback instance): "Take exit B2" and the door on the live map.
- **Elevator status:** DB FaSta (key), Wiener Linien OGD, TfL lift disruptions.
- **Occupancy / crowding** (checked 2026-12-06, issue #315): Transitous (MOTIS 2) does **not** pass occupancy through: no field in its OpenAPI or in real `plan` answers. In use (`Crowding`, all open, no key): NS forecast (NDOV, CC0) and Swiss Occupancy Forecast (opentransportdata.swiss, open use with source; `data.opentransportdata.swiss/en/dataset/occupancy-forecast-json-dataset/permalink`, ~136 MB zip, all operators and weeks ahead), both turned into small day files on publit.eu; Entur Journey Planner `estimatedCalls { occupancyStatus }` live for Norway (NLOD, header only).
  Open but not used yet: Entur GTFS-RT `api.entur.io/realtime/v1/gtfs-rt/vehicle-positions` (occupancy for Vy, AKT, TRO, BOR, KOL, FIN, OST …); HSL `realtime.hsl.fi/realtime/vehicle-positions/v2/hsl` (GTFS-RT, occupancy on ~45 % of vehicles, trip ID empty: match by route, direction, start time; needs protobuf or a proxy); iRail `api.irail.be` (SNCB trains, low/medium/high, no key, 3 req/s per IP, no stated data licence).
  Key or contract: Trafiklab GTFS Sweden 3 / Regional realtime (free key), Digitransit Finland (free key), Rejseplanen 2.0 (application), De Lijn (free key), PRIM Île-de-France (free token, no occupancy dataset found), UK BODS SIRI-VM (free key). Not usable: DB/ÖBB occupancy only in their own HAFAS/vendo apps (unofficial endpoints, terms forbid it); OVapi GTFS-RT (NL) has no occupancy.
- **EU National Access Points** (official open data per country, mostly GTFS/NeTEx/GBFS): Mobilithek (DE), transport.data.gouv.fr (FR, API works without key), opentransportdata.swiss (CH), NDOV (NL), Entur (NO), Trafiklab (SE), Fintraffic (FI), nap.transportes.gob.es (ES), data.gov.gr (GR). Good places to find feeds for Transitous gaps.

## 4. Comparison with Abfahrt! (2026-10-17)

[Abfahrt!](https://www.abfahrt.now/attributions/) shows live departures across Europe from operator interfaces (TRIAS, HAFAS, EFA, SIRI, own APIs) rather than one GTFS router. Its sources line up with the gaps measured for Transitous (live share of departures, 2026-10-06):

| Gap in Publit (live share) | Source used by Abfahrt! | Access | Next step |
| --- | --- | --- | --- |
| Vienna (0–1 %) | Wiener Linien OGD, CC BY | no key, per stop (`monitor?stopId=`) | map Transitous stop IDs to RBL numbers; departure overlay, then a GTFS-RT converter for Transitous like `feeds/amtab-gtfsrt` |
| ÖBB / Krems (0–1 %) | ÖBB | HAFAS is not an official open API | check Mobilitätsdaten Österreich for an official real-time feed first |
| London Tube (0 %) | TfL Open Data | optional key | "Powered by TfL Open Data" attribution |
| Milan (0 %) | ATM Milano | to check | licence and endpoint |
| Stockholm (0 %) | Trafiklab, CC0 / CC BY 4.0 | free key | key via proxy, not in the app |
| Copenhagen (0 %) | Rejseplanen | free key | terms |
| Madrid (17 %) | EMT Madrid, CRTM, Renfe | key | |
| Bari | AMTAB | no key | converter built, deploy open |
| Rome, Naples | Roma Mobilità, ANM | to check | is the feed active in Transitous? |

Venice (ACTV ferries) is missing at Abfahrt!; Transitous has the timetable (no live times).

Abfahrt!'s licence column is coarse ("Open Data"): verify each licence before use. Order: Wiener Linien → ÖBB → TfL → ATM Milano → Trafiklab → Rejseplanen. A source that can be turned into GTFS-RT goes to Transitous (better routing and transfers for everyone); only otherwise an in-app overlay for departure boards. Every source used is credited in Settings → Data.

## 5. Extra live sources (build 47)

Transitous stays the router. Where its feed has no live time for a ride, `LiveOverlay` (Sources/API/LiveSources.swift) asks the operator's own system for the same ride (same line, timetable time within 90 s) and takes over the live departure, a cancellation and the platform; the arrival is estimated from the departure delay, and walks after the ride move with it. Alerts (diversions, closures, construction, disruptions) are added in any case, without duplicates. A live time from Transitous always wins. Lookups run side by side with a time budget (routes: shown first, corrected about a second later; boards: 2 s; live trip refresh: 3 s), answers are cached for 30–90 s, a failing server is left alone for a minute. Only the stop, line and time of a ride are sent; no account, no key.

| Area | Source | What | Terms |
|---|---|---|---|
| Vienna | Wiener Linien OGD `ogd_realtime/monitor` (stop by DIVA from Transitous' stop ID) | Live countdowns U-Bahn, tram, bus; current disruptions per line | Open data, CC BY 4.0 Stadt Wien – data.wien.gv.at |
| Austria | ÖBB HAFAS `fahrplan.oebb.at/bin/mgate.exe` (LocGeoPos, StationBoard) | Live times of trains (ÖBB, WESTbahn, GKB …) and of buses/trams where the regional network reports them (e.g. VVT Innsbruck); cancellations; platforms; HIM notes (construction, rail replacement) | Not an official open API (the ÖBB app's backend); used sparingly, cached. If it changes, rides keep their timetable times |
| Switzerland, Liechtenstein (build 58) | search.ch `timetable.search.ch/api/stationboard.json` (stop by Swiss number from Transitous' `ch:1:sloid:NNNNN` → `85NNNNN`; otherwise `completion.json?latlon=` within 100 m, only for Swiss time zones) | Live delays (`dep_delay` "+N"), cancellations ("X") and track changes of trains, trams, buses, boats, cable cars; asked only for rides without a Transitous live time | Free, no key; limit 10 080 departure boards per day (per client), cached 30 s |
| North Rhine-Westphalia (build 58) | VRR EFA `efa.vrr.de/standard/XML_DM_REQUEST?outputFormat=rapidJSON` (stop by DHID `de:05xxx:nnnn` from Transitous' stop ID) | Live times of monitored rides (`isRealtimeControlled`), cancellations, platforms, line notes; asked only for rides without a Transitous live time | Open EFA interface, no key; cached 30 s |
| Berlin, Brandenburg (build 58) | VBB HAFAS `fahrinfo.vbb.de/bin/mgate.exe` (LocGeoPos, StationBoard; stops with DHID `de:11…`/`de:12…`) | Live times, cancellations, platforms, notes; asked only for rides without a Transitous live time | Not an official open API (VBB web app backend); cached |
| Hesse (build 58) | RMV HAFAS `www.rmv.de/auskunft/bin/jp/mgate.exe` (DHID `de:06…`) | Same, incl. NVV (Kassel) | Not an official open API (RMV web app backend); cached |
| Lower Saxony, Bremen (build 58) | VBN HAFAS `fahrplaner.vbn.de/bin/mgate.exe`, request signed with `mic`/`mac` (MD5) (DHID `de:03…`/`de:04…`, or Transitous' `de-VBN_` stop IDs) | Same, incl. GVH (Hannover) | Not an official open API (VBN app backend); cached |
| Schleswig-Holstein (build 58) | NAH.SH HAFAS `nahsh.hafas.cloud/gate` (DHID `de:01…`) | Same | Not an official open API (NAH.SH app backend); cached |
| Rhineland-Palatinate (build 58) | VRN EFA `www.vrn.de/mngvrn/XML_DM_REQUEST?outputFormat=rapidJSON` (DHID `de:07…`) | Same as VRR | Open EFA interface, no key; cached 30 s |
| Trains in Bavaria (2 Jan 2027, #436) | Bahnland Bayern EFA `bahnland-bayern.de/efa/XML_DM_REQUEST?outputFormat=rapidJSON` (DHID `de:09…`) | Platforms and platform changes of trains, live times where Transitous has none | EFA interface without key, terms for third-party use not checked; cached 30 s |
| Trains in Germany outside NRW, Bavaria, Baden-Württemberg and Rhineland-Palatinate (2 Jan 2027, #436) | VRR EFA (as above) | Platforms of trains, platform changes at part of the stations | Open EFA interface, no key; cached 30 s |
| Trains in all of Germany, asked last (2 Jan 2027, #436) | NVBW EFA `www.efa-bw.de/nvbw/XML_DM_REQUEST?outputFormat=rapidJSON` (DHID `de:…`) | Platforms of trains; platform changes reliably in Baden-Württemberg, elsewhere mostly the planned platform | EFA interface without key, terms for third-party use not checked; cached 30 s |
| Venice | ACTV `oraritemporeale.actv.it/{nav,aut}/backend` | Live countdowns of vaporetti and buses where ACTV has them | Unofficial (the public departure screens) |
| Stockholm | SL Transport API `transport.integration.sl.se/v1` | Live departures (metro, pendeltåg, tram, bus, boat), cancellations, track, deviations | Open, no key (Trafiklab) |
| Lisbon area (wish #4, 28 Nov 2026) | Carris Metropolitana API `api.carrismetropolitana.pt/v2/arrivals/by_stop/<id>` (stop from Transitous' `pt-Carris-Metropolitana_NNNNNN`; Transitous writes Lisbon/Barreiro stops with a leading 3 where the API has 0) | Estimated arrivals of the buses (Transitous has their positions but no times); the ride by trip ID, else line, direction and time; asked only for rides without a Transitous live time | Open, no key; cached 30 s |
| London | TfL Unified API `Line/Mode/…/Status` | Line status (delays, closures, part suspensions) for Underground, Overground, DLR, Elizabeth line, trams | Open data, "Powered by TfL Open Data" |

For trains, all EFA servers are asked for rail only (`includedMeans=checkbox`, `inclMOT_0,1,13,14,15,16,18=1`): VRR caps a board at 40 departures, which trams and buses fill at a big station. Sample on 2 Jan 2027: of 245 trains that Transitous gave without a platform, 237 got one. Not built in: DB's own boards (IRIS answers without a key, but permission for third-party use is unclear; the DB Timetables API needs a key, which must not ship in the app).

Checked but not used for live times of local transport (build 58; for platforms of trains VRR, Bahnland Bayern and NVBW are in since 2 Jan 2027, see above): bahn.de's web API (blocks non-browser clients, "OPS_BLOCKED"); VRR EFA outside NRW (adds no live times there, e.g. Berlin, Dresden, Chemnitz, Kiel: 0 of 40); Bavarian (bahnland-bayern.de), BW (efa-bw.de), VVO, KVV, VVS, DING and MVV EFA servers and INSA (Saxony-Anhalt) HAFAS (no more live times than Transitous already has there, e.g. Kempten 2/15 vs 1/15, Pforzheim 25/40 vs 22/44, Magdeburg 12/14 vs 9/13); NAH.SH's old `nah.sh.hafas.de` (moved). Checked but not used: ViaggiaTreno (Trenitalia; blocks server requests, may work from devices – to test), Deutsche Bahn (Germany is already live through DELFI), iRail disturbances (redirects). Next candidates: Milan ATM, Copenhagen (Rejseplanen, needs key), Lisbon Carris (city buses and trams; no open live-time API found, Carris Metropolitana is in since 28 Nov 2026), Brussels STIB (key), Prague is already live.

## 6. Delay history for change chances (checked 17 Nov 2026)

Smart Routing's change chances use measured delays (`Publit-core/services/delay-history`). What can be used, and under which licence:

### Live feeds the service records itself

| Region | Feed (Transitous name) | Key | Licence | Used |
|---|---|---|---|---|
| Germany | DELFI GTFS-RT (`germany.motis-project.org/gtfsrt`) | no | CC BY-SA 4.0 | yes |
| Lower Saxony/Bremen | VBN (`gtfsr.vbn.de`) | no | CC BY-SA 4.0 | yes (fills gaps of DELFI) |
| Berlin/Brandenburg | VBB | registered user agent | CC BY 4.0 | no – Transitous' agent string is private; register our own with VBB first |
| Baden-Württemberg | amarillo-bw | key | – | no (ride sharing, not scheduled transit) |
| Switzerland | opentransportdata.swiss GTFS-RT | free key | opentransportdata.swiss terms (attribution) | yes, once `CH_OTD_KEY` is set on the server |
| Austria | only on-demand (Styria flex) in Transitous | – | – | **no open TripUpdates for scheduled transit** – keeps the old estimate |
| Northern Italy | BusOne proxy (STA Bolzano, Trentino, Verona, Venice, GTT Turin, …) | Transitous' private keys | – | **no** – needs our own agreement with BusOne or the operators |

The published tables are a derived database of CC BY-SA data: they are released under CC BY-SA 4.0 with attribution to DELFI e.V., VBN and opentransportdata.swiss (Settings → Data sources, and the header of the file page on publit.eu).

### Ready-made archives

| Archive | What | Licence | Can Publit use it? |
|---|---|---|---|
| [piebro/deutsche-bahn-data](https://github.com/piebro/deutsche-bahn-data) (Hugging Face) | DB trains at all stations, from DB's Timetables API, monthly Parquet since 2024-07 | data CC BY 4.0 (Deutsche Bahn), code MIT | **Yes**, with attribution. Useful to seed DB long-distance and regional trains, whose IDs must first be matched to DELFI route IDs (by train number and station EVA → DELFI stop); not done yet. |
| [Bahn-Vorhersage dataset](https://opus.bibliothek.uni-augsburg.de/opus4/files/127213/paper_doellmann.pdf) | DB delays since Sep 2021 | ODbL | Yes, but tables built from it would have to be ODbL too (share-alike for databases). Not used for now to keep one licence. |
| [Trafiklab KoDa](https://www.trafiklab.se/api/trafiklab-apis/koda/) | Historical GTFS-RT for Swedish regional operators since 2020 | Trafiklab's GTFS datasets are CC0; KoDa's own licence page was not found – ask Trafiklab before use. Needs a free API key. | Not yet: Sweden is not in the first regions, and the licence of KoDa itself must be confirmed. |

Nothing of this has been imported yet; the service starts from its own observations. Without enough observations the app keeps the old formula and says "Estimate".

## 7. Gaps noted from reports

- **Bus 240 Krems → St. Pölten (issue #135, checked 23 Nov 2026):** the data has no line 240 on this relation. A weekday of departures at Krems Bahnhof (400 rows) and the bus connections to St. Pölten Hbf list 101, 102, 103 direct and 446, 488, 489, 715, 720 with a change; none is 240. Every bus and train there comes with a line name (`routeShortName` and `displayName` set), so nothing is left for the app to name. If the line runs, it is missing in the Austrian feed (`at-PTA-Eastern-Region`), which is a matter for the feed, not the app.

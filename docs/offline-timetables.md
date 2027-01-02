# Offline timetables

Download a country in the app, and Publit plans routes there without a network: route search, departures, stop
search, stops on the map and a vehicle's stops. Scheduled times only. Settings → Offline timetables, on iPhone,
iPad and Android; Plan offers the country you are in on a card before the first search.

## How it fits together

| Step | Where |
|---|---|
| Which countries, from which feeds, under which licence | `tools/offline/areas.json` (written by `tools/offline/make_areas.py`, then checked by hand) |
| Feeds → one file per country | `tools/offline/build_packs.py` |
| Countries, sizes and where they are, for the card on Plan (comes with the apps) | `tools/offline/app_list.py` → `OfflineAreas.json` · `OfflineSuggestion` |
| Every week, publishing | `.github/workflows/offline-timetables.yml` → assets of the GitHub release `offline-timetables` |
| List, download, checksum, update, delete | `Sources/Stores/OfflineAreaStore.swift` · `android/…/offline/OfflineAreaStore.kt` |
| Files on the phone, which one answers | `Sources/Offline/OfflineLibrary.swift` · `OfflineLibrary.kt` |
| Reading the file | `OfflinePack` |
| Route search (RAPTOR) | `OfflineRouter` |
| Answering the API's requests in the API's own models | `OfflineAnswers` |
| When the phone answers instead of the server | `TransitousClient` |

The rest of the app does not know about any of this: the client answers with the same models as the server.

**When the phone answers.** No connection or a server error (HTTP ≥ 500): at once. A connection that is there but too
slow (one bar in a valley): after 10 seconds, and for the next two minutes after 3 (`OfflinePatience`). Times come from
the timetable before an old saved copy; names and places from the copy first, it also knows addresses. A route or trip
made on the phone has an ID starting with `offline:`; its pages, refreshes and trips are answered on the phone too, also
back online. The ID names the edition of the file: after an update it no longer counts ("Search again").

**What it cannot do**, so these searches still need the network: addresses and places other than stops, step-free routes,
bikes on board, driving or shared bikes to the stop, stops in between, prices, delays and disruptions. Walks are straight
lines × 1.3, there is no street map in the file. A route has to lie within one country's file (the files reach across the
border as far as the feeds do). Widgets, Watch and Siri outside the app have no access to the files.

A downloaded file is unpacked while its size and checksum are checked, and `check()` then looks at every reference inside it before it replaces the edition there. Names from the catalogue are only used when they stay in the folder (`isUsable`). Once there is a result, the router checks the three-second budget between iterations and reserves the cost of the last iteration before starting another. A long first iteration can exceed the budget. The next page continues at the last completed frontier.

## Countries and licences

Only feeds whose licence allows passing the data on. 36 countries; in 20 of them larger operators are missing
(`partial`), and the app says so. Hungary is the example: Budapest and a few cities are open, the national railway and the
Volán buses (MÁV) publish no open licence, so they are not in the file. Great Britain has buses, trams and the London Underground, but not the trains.

A feed comes in as a line in `areas.json` with its credit; the credit is shown in the app and in the text of the release:

| Entry | Taken from |
|---|---|
| `"file"` | Transitous' copy of that name (`*` allowed) |
| `"file"` + `"url"` | the publisher itself: feeds Transitous does not have (SNCF, Île-de-France, the Belgian railway, South Tyrol, small French networks). If the server does not answer, the country is built without it and the log says so; with `"needed": true` (the large ones) the country is not built at all and keeps last week's edition. |
| `"file"` + `"zone"` | the trips of a feed for all of Europe (FlixBus, BlaBlaCar Bus) that call at a stop in this time zone |
| `"file"` + `"url"` + `"reader"` | the publisher's file in another format, `netex` or `cif`, turned into GTFS first; `cif` also needs `"stations"`, the address of the list with the coordinates |

No country uses the two readers yet: `cif.py` (Network Rail's schedule: open
licence, but the file needs an account) and `netex.py` (the Italian national access point: Trenitalia and Italo, waiting
for a confirmation that the data may be passed on).

Each feed retains its licence and its own stop IDs. The builder removes a feed only when one retained feed already
contains every scheduled trip on every active day, with matching raw stop IDs, nearby positions,
passenger times and boarding rights at each relevant call. Mode and normalized line label must also agree,
except that trains may use different regional and national rail designations. A partially overlapping feed keeps
all its trips so that local services stay connected. A wholly redundant feed's qualified ID can still disappear. A trip with decreasing times or ambiguous call
order is rejected. Untimed calls inside a ride are through-only. Phone reservations (type 2) and frequency windows
without exact scheduled departures cannot be offered as unconditional trips.

Around a border several files know a place: Vienna lies in the boxes of Austria and Hungary. The card on Plan and the
order of the list therefore go by departures per quarter of a degree of latitude and longitude; the file with the most is
the country's own, and right at a border the phone's region decides between those that have at least a fifth of it. The
numbers come with the apps: after new countries have been published run `python3 tools/offline/app_list.py` and commit the
two `OfflineAreas.json`.

An edition covers 92 days from the day before it was built. Some operators publish less far ahead (the
Barcelona metro and Istanbul's buses a week or two): their rides end earlier, inside a file that is otherwise still valid.
So the app replaces a downloaded country on Wi-Fi every week, once its edition is six days old (13 until Build 184). If a country loses more than 40 % of its trips, the old edition stays
in the catalogue and the run says so (`catalogue()` in the builder). A country whose build fails keeps its edition
too. If the fixed regression tests (the `oracle` job) fail, nothing is published.

Sizes on 22.12.2026 (download / on the phone, MB): Germany 45/185, the United Kingdom 39/194, France 38/192, Italy
13/56, Spain 12/57, Poland 9/41, Switzerland 7/40, Czechia 7/31, Austria 5/27; the rest 6 or less to download. All 36
together 227 MB.

## The file (`PUBLITOT`, version 1)

Little endian. Published as raw DEFLATE of the whole file (`<id>-<date>.pot`), stored unpacked (`<id>.timetable`) and mapped
into memory. The catalogue names size and SHA-256 of the unpacked file.

Header: 8 bytes `PUBLITOT`, u32 version, u32 number of sections, then per section u32 id, u32 offset, u32 bytes. Sections
start at multiples of 8. An app refuses a version it does not know: **a change to anything below needs a new version
number and, as long as older apps are out there, both editions.**

| Section | Content | Type |
|---|---|---|
| 1 | what the file is (JSON: id, country, days, sources, box …) | bytes |
| 2, 3 | all texts (UTF-8), where each starts; text 0 is empty | u8, u32 |
| 10–15 | stops: lat, lon (1e-6°), name, platform, ID as Transitous has it, parent ID | i32, i32, u32 … |
| 20–25 | lines: short name, long name, mode, colour, text colour, operator | u32, u32, u8, u32 … |
| 30–33 | patterns (trips of a line with the same stops, none overtaking another): line, headsign, first call, first trip | u32 |
| 34, 35 | calls: stop; bit 0 no boarding, bit 1 no getting off | u32, u8 |
| 40–43 | trips in order of departure: start (s), running times, service, name | i32, u32 … |
| 44 | running times: arrival, departure per call after the start, in 10 s | u16 |
| 50 | services: one bit per day | u8 |
| 60–62 | per stop: which patterns call, at which position | u32, u32, u16 |
| 70–72 | per stop: stops within 500 m and how far | u32, u32, u16 |
| 80–82 | search: folded name, busiest stop of that name, departures | u32 |

Service days start at noon minus twelve hours, as in GTFS, in the country's time zone. Agency offsets
are calculated per service date. A trip whose offset changes has disjoint calendars in the same v1 file.
Inter-stop transfers include the nearest 24 stops within 500 metres in either direction and platforms sharing
a parent within 2 km. Both directions use the same distance. The phone reserves at least 60 seconds between
different stops, and the user’s change margin if longer. Names are folded the same way in
three places (`fold` in the builder, `OfflinePack.fold` in Swift and Kotlin); the tests hold them together.

## Tests

`tools/offline/tests/make_fixture.py` builds a made-up valley and compares it with the fixture both apps test against
(`Tests/OfflineTimetableTests.swift`, `OfflineTimetableTest.kt`, `OfflineClientTest.kt`). After a change of the format run it with
`--write`.

    pip install -r tools/offline/requirements.txt
    python3 tools/offline/build_packs.py --area at --out dist

The United Kingdom, France and Germany need 7 to 8 GB of memory and two to three minutes, once the feeds are there.


## Independent checks on Linux

The [results and scope](offline-oracle.md) distinguish valid but worse answers, missing routes and invalid journeys.
The weekly workflow compiles both native readers and routers once and runs the fixed regression tests; a failure
there stops publication. After each build it checks the actual candidate against the cached source ZIPs used for
that build. It never uses live routing services. An invalid answer, divergent result, unexplained improvement over
the reference, missing test input or broken runner gives a warning in the run and does not hold the country back.
The read-only **Offline oracle** workflow
supports a full run or a space-separated list of area IDs with `workflow_dispatch`. To test the spring clock change,
set the first day to `2027-03-22` and the duration to 14 days. The default is yesterday and 92 days.

From the repository root, on Linux with JDK 21, Gradle 8.14.3, Swift 6 and Python 3.13:

```sh
work=$(mktemp -d)
pip install -r tools/offline/requirements.txt cython setuptools
bash tools/offline/runners/build.sh "$work/runners"
python3 tools/offline/tests/make_fixture.py
python3 tools/offline/tests/test_builder.py
python3 tools/offline/tests/test_validation.py
python3 tools/offline/tests/test_edge_routes.py --runners "$work/runners"
# Optional acceleration of the same Python source with dijkstra.pxd type declarations.
(cd tools/offline && cythonize -i -3 dijkstra.py)
for area in at ch si; do
  python3 tools/offline/build_packs.py --area "$area" --cache "$work/gtfs" --out "$work/dist"
  python3 tools/offline/compare.py --entry "$work/dist/$area.json" --cache "$work/gtfs" \
    --runners "$work/runners" --count 360 --pages 20 --seed 20261226 --report "$work/reports/$area.json"
done
python3 tools/offline/report.py "$work/reports"
```

A fresh cache and a recorded first service date are important. Feeds change over time, so the seed alone cannot
reproduce a different edition. Only aggregate metrics and discrepancy indices need to leave the CI runner.
To inspect one discrepancy, re-create `list(sample(net, count, seed))[index]` with the same cache, area and dates.

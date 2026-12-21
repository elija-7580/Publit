# Offline timetables

Download a country in the app, and Publit plans routes there without a network: route search, departures, stop
search, stops on the map and a vehicle's stops. Scheduled times only. Settings → Data → Offline timetables, on iPhone,
iPad and Android.

## How it fits together

| Step | Where |
|---|---|
| Which countries, from which feeds, under which licence | `tools/offline/areas.json` (written by `tools/offline/make_areas.py`, then checked by hand) |
| Feeds → one file per country | `tools/offline/build_packs.py` |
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

A downloaded file is unpacked while its size and checksum are checked, and `check()` then looks at every reference inside it before it replaces the edition there. Names from the catalogue are only used when they stay in the folder (`isUsable`). A page of routes ends after three seconds when it has at least one; the next page goes on from there.

## Countries and licences

Only feeds whose licence allows passing the data on. 29 countries; in 13 of them larger operators are missing
(`partial`), and the app says so. Hungary is the example: Budapest and a few cities are open, the national railway and the
Volán buses (MÁV) publish no open licence, so they are not in the file. A feed comes in as a line in `areas.json` with its credit;
the credit is shown in the app and in the text of the release.

An edition covers 92 days from the day before it was built. The app replaces a downloaded country on Wi-Fi once its
edition is 13 days old. If a country fails in the weekly run or loses more than 40 % of its trips, the old edition stays
in the catalogue and the run says so (`catalogue()` in the builder).

Sizes on 21.12.2026 (download / on the phone, MB): Austria 5/27, Germany 43/176, France 27/144, Switzerland 7/40, Italy 8/35,
Spain 9/44, Poland 8/38, the rest below that.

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

Service days start at noon minus twelve hours, as in GTFS, in the country's time zone. Names are folded the same way in
three places (`fold` in the builder, `OfflinePack.fold` in Swift and Kotlin); the tests hold them together.

## Tests

`tools/offline/tests/make_fixture.py` builds a made-up valley and compares it with the fixture both apps test against
(`Tests/OfflineTimetableTests.swift`, `OfflineTimetableTest.kt`, `OfflineClientTest.kt`). After a change of the format run it with
`--write`.

    pip install -r tools/offline/requirements.txt
    python3 tools/offline/build_packs.py --area at --out dist

Germany and France need about 5 GB of memory.

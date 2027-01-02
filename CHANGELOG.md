# Changelog

## Unreleased

- **Platforms of trains in all of Germany** (#436, `EFASource`): a train that reaches Publit without a platform now gets it from Bahnland Bayern, VRR or NVBW, with a platform change where the source knows it (reliably in NRW, Bavaria and Baden-Württemberg, elsewhere partly). "9" and "9 D-G" no longer count as a change. Trains are also matched by their number. iOS and Android.
- **VoiceOver, the rest of #300** (wish #43): the live trip also says a delay of the ride ahead ("U6 is 5 min late.") and "Get off here: …" at the stop; the get-off alert's title is now "Get off at <stop>"; the compass and voice keys on the map say when they are on; Settings → Travel explains the get-off alert in one line.
- **Take the next one** (#324, wish #47, `SkipRide`): in the route details, a ride you won't catch is swiped aside ("Next one") or skipped with "Take the next one": the legs before it stay, and the rest is planned again from its stop after it leaves.
- **Walk hint opens the map** (#322, wish #49): on the live trip, a tap on the walk's "450 m · 6 min" lowers the panel and shows the way on the map; on the walk you are on, the map follows you and turns with you.
- **Departures at a stop, right on Nearby** (#337, wish #52, `NearbyStopSearch`): a "Search stop or place" field in the Nearby board, hits right under it; a tap opens that stop's departures (a place: its nearest stop within 1.2 km). Without location it sits under "Location is off" (now with "Open Settings"), with location at the end of the board.
- **I'm already on board** (build 138, `Aboard`, `AboardView`, beta tester feedback): Nearby's "Where to now?" row gets a round tram key "I'm already on board" next to the search key (a key, not a row, so the departures below keep their place). It lists the vehicles within 400 m of you, nearest first (positions as on the live map, `/map/trips` at zoom 16); tapping one loads its trip and opens "Plan from this vehicle" straight at "Where to?", so you no longer have to find the stop and the departure first. Idea of planning from a vehicle: BudapestGO (BKK Budapest). Tests in `AboardTests`.
- **Live trip with VoiceOver** (#300, wish #43, `GuideCueSpeaker`): with VoiceOver on, every new cue of the live trip (get off at the next stop, a turn, the next stage, a changed platform) is read out by VoiceOver, also while spoken directions are off. Before, cues were only shown and felt as a vibration unless spoken directions were switched on. Publit's own voice stays quiet then, so two voices never speak at once.
- **Map fixes (build 124)**: scrolled up, the map at the top is cut at the first card again (since build 121 a full-size map reached over the cards and MapKit took their taps); the station map's "wait while moving" for lines and vehicles lasts at most 1.5 s after a move starts, so a missing "did change" can no longer hold them back. UI test F41 opens the station map with the expand key, also after scrolling.
- **Data gaps hatched** (`HatchedPolygonRenderer`, `HatchedCircleRenderer`): areas without timetable data get fine grey diagonal lines and their outline instead of a grey fill (fills read like closed zones); close hatching and a solid edge for no data, light hatching and a dashed edge where only some modes are missing. Zoomed out, the thin train lines have no white edge (each railway was drawn twice over the grey rail network), and the rail network is at 45 %.

- **Wrong vehicle?** (#235, `RideCheck`, `RideWatch`): on a started trip, the location fixes already used for the get-off alert are laid onto the ride's line. Clearly away from it while moving like a vehicle, going back along it, or 1.5 km from where the planned run should be by its live times: a notice on the live trip with "I'm on this vehicle" or other routes from here, and one notification per ride. Quiet with inaccurate or missing fixes (tunnels), standing or walking, and for a line running one street over. Nothing leaves the iPhone.
- **Missed your stop?** (#236): riding on more than 400 m past the stop to get off at, along the vehicle's further stops, gives one notification (also on a paired Apple Watch, like all iPhone notifications) and a notice with routes from here and "Plan from this vehicle", with the trip's destination filled in. Settings → Started trips → "Wrong vehicle and missed stop" turns both off.

- **Live trip without GPS** (#237, `RideEstimate`, `RideEstimator`, `RideMotion`): underground or in a tunnel the motion sensors count the stops the vehicle makes (stop-and-go: a stand of 8 s after a run of 25 s), starting from the last fix on the line (or the boarding stop) and kept within two stops of the live times or timetable. The trip screen marks every position "Confirmed" or "Estimated" and says where it comes from (`RideBasisLine`); the Live Activity says "Estimated · Next stop: …"; the get-off alert keeps working from the estimate and says it is one (its own notification, once per ride; the clock reminder and a later GPS alert stay). Accelerometer only while there is no fix on a started ride; the motion coprocessor only if Motion & Fitness is already allowed. Settings → Travel preferences → "Estimate the position underground" (on).
- **Detect rides automatically** (#239, `RideDetection`, `AutoRideDetector`, `DetectedRideView`): optional, off by default. When on, the motion coprocessor's activity, the place you left (visits) and the departures there at that time suggest "On the U3 to …?"; pick where you get off and it runs as a Live Trip. Uses visits and significant location changes with "Always" location (no background GPS), otherwise checks when Publit opens. Location is asked only once the activity shows a ride; one departure search per ride, at most every 5 minutes, near a position rounded to about 100 m. Worked out on the iPhone. New `NSLocationAlwaysAndWhenInUseUsageDescription`, updated `NSMotionUsageDescription`, both in all 15 languages.

- **Station photos** (#240, `StopPhotos`, `StopPhotosSection`): the stop board ends with up to six freely licensed photos of the stop, its platforms and entrances from Wikimedia Commons (one `geosearch` request around the stop, 150 m for a station, 60 m for a street stop). Only CC0, public domain, CC BY and CC BY-SA; only photos whose title or description names the stop or shows public transport. Author and licence always under each photo, a tap opens the file page. Cached for a week, thumbnails in the URL cache, nothing in Low Data Mode; Settings → Stations → "Station photos" turns it off. Tests with recorded Commons answers (Munich Hbf, U Hallesches Tor).

- **Road traffic for buses** (#238, `RoadTraffic`, `RoadTrafficProvider`): optional (Settings → Smart routing, off by default). For bus legs without live times before a change, Apple Maps car ETAs on the same stretch (at departure and at 3 am) give the congestion; only the part beyond a 15 % timetable allowance and, with measured delays, beyond their median counts, at most 15 min. It only lowers the change chance (marked as estimate, with a line under the change) and can make `TransferRisk` say "may be tight"; times are never changed and operator real-time always wins. Tests for the combination logic (`RoadTrafficTests`).

## 0.1.3 (build 118) – live trip at a glance

- **Platform on the stage card** (`LiveGlance.platform`): next to the times, the platform that matters now: where the next ride leaves while walking to it or waiting, where the ride arrives while on board; orange on a platform change.
- **How fresh the times are** (`LiveFreshnessLine`, `LiveGlance.freshness`): one line over the stage card, always in view: green "Live · updated just now", grey "Timetable times · no live data", orange "Not current · as of 21:14" (older than 2.5 min) or "No connection · as of 21:14" (a load failed). A tap loads at once. Before, "Updated 21:14" was only at the very bottom of the pulled-up panel and a failed load said nothing there.
- **The open live trip loads every 30 s** (`LiveTripRefresher`): at once when it opens or the app comes back, then every 30 s (60 s in Low Power Mode), skipped when the app's own loop loaded it in the last 25 s. While riding the app loop loaded only every 1 to 2 minutes. `SavedTripView` no longer runs its own minute loop under the guide.
- **Fewer buttons**: the "Back to now" / "Trip overview" row in the panel is gone; the round map key and the first card do the same.

## 0.1.3 (build 116) – issue fixes and wishes from the community

Everything merged with #225 and #243; the bullets for it are under build 115 below. "What's new" and the release notes for this build are in `Sources/Shared/ReleaseNotes.json`.

## 0.1.3 (build 115) – a clearer connection list, release notes from one file

- **Apple Watch complication** (#222, idea from Reddit user Far-Communication307): "Next departure" can show a saved stop instead of the nearest one, optionally one line and direction (ready-made choices on the watch face, `NextDepartureIntent`); a tap opens that departure's whole trip (`publit://departure/…`, `WatchDepartureTripView`), and while a trip is under way it counts down to the next ride. Departure rows in Nearby and on a saved stop open the trip too. Saved stops and trips reach the complication through the App Group `group.io.github.elija7580.publit.watch` (`ComplicationStore`); without it only the nearest stop works.

- **Lines on the map without usable shapes** (`LiveMap.trackPoints`, `LiveMap.shapeKey`, #224): a stop-to-stop piece whose shape is more than 2.5 times (and over 1 km) longer than the straight line between its stops is drawn, and travelled by its vehicle, as that straight line. Metrovalencia's feed sent zigzags of 10 to 24 km for stations 500 m apart, so the map looked like spaghetti (Reddit, Valencia, 19 Nov 2026); a few Paris and Munich pieces had the same. Straight pieces are drawn once per colour for both directions.
- **Connection list** (`RouteStrip`, `RouteLineChips`, `RouteTimeStrip`): each ride is a `LineBadge` chip with its full line name; when the row is too narrow, walks go first, then rides under 15 min shrink to their mode symbol, then the rest is counted ("+2"). A 5 pt strip on the route's own duration shows riding, walking and waiting. Replaces the shared-axis `TimelineBar` in the list, which cut names ("Flix…") and left slivers (feedback 29 Nov 2026, Vienna → Bolzano overnight). `TimelineBar` stays for saved trips.
- **Earlier / later connections** (`MoreRoutesButton`): a centred capsule with a yellow arrow and the time it continues from ("Before 10:56 AM", "After 11:17 AM").
- **Route note** (`RouteNoteLine`): one tinted line instead of the bold warning row.
- **Twin routes** (`SmartRouting.withoutTwins`): routes on the same main ride that leave and arrive within a minute show once (fewest changes, then least walking).
- **What's new from one file** (#138): `Sources/Shared/ReleaseNotes.json` holds every build's items in all 15 languages and the release notes (en, de); `WhatsNew.entries` reads it, `scripts/release_notes.py` writes `docs/RELEASE_NOTES.md` and the store text. All earlier entries carried over.
- **What's new sheet** (`WhatsNewSheet`): shown with `sheet(item:)`, so the items are always there; with `isPresented` the sheet could render before them and show only the community card.
- **Apple Watch** (#139): "What's new in Publit" row on Home after an update, short list without demos.
- **Place search in your town first** (#112): hits more than 40 km from where the search is anchored (`SearchBias.farDistance`) come after everything near you and after Apple's suggestions, so "Torstr" in Berlin no longer starts with the stops in Ulm, Lübeck and Merzig. Without location access Home, Work or a saved place anchors the search (`SearchBias.anchor`). "Straße", "Strasse" and "Str." match each other, and a query with "…straße" also asks Transitous for stops spelt "…str." ("Friedrichstraße" now finds "S+U Friedrichstr. Bhf (Berlin)" instead of the stop in Munich). Tests with recorded Transitous answers for Berlin (`BerlinPlaceSearchTests`).

- **Tickets for every route** (#90, step 1: `TicketShopDirectory`, `TicketLinks`, `TransitRegion`): the route screen always has a "Tickets" section (before, the operator links were only in the switched-off old ticket feature), and each opened ride has "Tickets for this ride". Links go to the operator's or network's official shop: 97 operators (national railways of 29 countries, private railways, Eurostar, FlixBus, big city operators), 71 city networks (was 14), and for trains with an unknown operator the national railway of the country (from the stop ID or the time zone). Operators sharing a network get one link. No shop known: the route says so and offers a web search for the operator's tickets. All addresses checked with curl; the old ACTV, ATM, GVB and ZVV links answered 404 and were replaced. Feed links open only as https pages.

- **OpenStreetMap as map provider** (wish #33, `OSMTileOverlay`, `OSMTiles`): Settings → Map → Map provider now offers OpenStreetMap. The station map draws the standard raster tiles of tile.openstreetmap.org through an `MKTileOverlay` that replaces Apple's map, so stations, lines, vehicles and bikes stay as they are. Tile policy: the app's own User-Agent, a disk cache that follows the server's caching headers, at most two connections, only the tiles on screen; "Map data © OpenStreetMap contributors" always visible bottom right, linked to the copyright page. The tiles are light only, so the station map stays light in dark mode. Route and trip maps (SwiftUI `Map`) stay on Apple Maps. (OpenFreeMap was checked first: it only serves vector tiles, which MapKit cannot draw without a new map library.)
- **Vehicles as icons** (wish #32, `VehicleIconKind`, `VehicleIconArt`): a map layer, off by default, that draws each live vehicle as Publit's own picture (subway, tram, bus, coach, regional train, long-distance train, ferry, cable car, funicular) in the line colour, facing the way it goes, with the line name small beside it. Gliding unchanged.
- **Mode symbols and filters** (`ModeStyle`, `ModeGroup`): "Train" no longer sends `RAIL` and "Metro" no longer `METRO` to the server; MOTIS reads `RAIL` as every train including S-Bahn and metro, and `METRO` as the S-Bahn, so those came back through the filter. The S-Bahn gets its chip's symbol (`lightrail.fill`) everywhere instead of the mainline train; `FLEX` is labelled Bus and `ODM`/`OTHER` Other instead of Train; `METRO` from `/api/v1` answers counts as S-Bahn. Tests pin every MOTIS mode and the extended GTFS route types to symbol, chip and picture (`MapModesTests`).

- **Changes on the route map** (`RouteChangePoints`, `RouteChangeMarks`, #221, feedback from Reddit): every boarding is a 16 pt ring in the line's colour with the line badge above and the stop's name; where you get off and walk to another stop, a smaller dark ring with its name. Was a 10 pt white ring without a name. Same on the iPad map and in Google Maps.
- **Tap a step, see it on the map** (`TimelineLegRow`, `RouteMapScreen`, `RouteStepCard`, #221): a map key under each step's time (a walk also opens from the whole row). iPhone: the trip overview opens framed on that step, the rest faded, with a card to go through the steps ("Step 2 of 5", previous/next, "Whole route"). iPad: the big map moves to the step.
- **Apple Watch trip map** (`WatchTripMapView`, #221): stop names on the whole-trip map too.
- **Ride departure in the route list** (`RideDeparture`, `RideDepartureTime`, wish #34 on publit.eu/wuensche): after a walk of 2 min or more, the boarding fact ends with when the first bus or train itself leaves ("🚶 6 min · Marienplatz · Pl. 2 · 10:58"), live in the live colour, late with "+3", cancelled struck through; the stop name truncates before the time. VoiceOver: "Walk to …, platform 2, 6 min, Departs at 10:58, live, on time". Plan and Go now.
- **Own timetables** (#171, wish #12): Settings → Data → "Own timetables" (`OwnTimetablesView`) adds a GTFS timetable from an https address or a .zip file (Files, or "Copy to Publit"), up to 50 MB. It is read on the device in the background (`GTFSImport`, `GTFSCSV`: agency, stops, routes, trips, stop_times, calendar, calendar_dates; quoted CSV, BOM, CRLF, times past 24:00, calendar exceptions) and kept as a compact JSON index per timetable in Application Support (`OwnTimetableStore`). The list shows operator, stops/lines/trips and validity; delete by swipe.
- **Own timetables on the boards**: their scheduled departures appear in Nearby (same radius) and on stop boards, marked "Own timetable", without live data and without a trip page. Route planning, widgets, the watch and the map do not use them yet. `ZipReader.read` takes a size limit and no longer copies the whole archive per file.

- **Anywhere within N km** (#223, `AreaPlan`, `AreaRadiusButton`, `AreaMeetingRow`): in Plan, the start or destination can be "within 1/2/5/10 km" of a place (picked up or dropped off by car). One MOTIS search with the last/first street leg by car (budget from the radius) and one on foot, merged; only stops inside the radius count, the drive or walk is cut off, best routes first. Each route says where you get off and how far that is from the place, and shares the stop (with a map link) in one tap.

- **Wide layout panel** (`panelSafeArea`, `panelMargins` in `PanelMargins.swift`, #113): the floating Plan/Nearby panel ignores horizontal safe-area insets and stops its navigation controller from taking over the tab's layout margins. On the unfolded iPhone Duo the upright tab bar's trailing inset narrowed the list by about 100 pt (cards ending early, date chips cut, "Route options" wrapping letter by letter); on iPad the large title sat 8 pt from the panel edge, flush with it when the sidebar was open.
- Merged and released here: #213 (calmer route list), #212 (long-distance trains on the map), #209 (Lisbon live buses, own cycling speed), #217 (long Wallet ticket numbers).

## 0.1.2 (build 114) – vehicles on the map glide and stay

- **Vehicles on the map** (`LiveMap.glide`, `TransitMapModel.tick`, #210): pins glide a little longer than the 2 s tick, toward where the vehicle will be when the glide ends, so they no longer stop before every tick and are no longer a tick behind. The tick keeps a fixed beat. Reported by a user in Munich (lines 187 to 189, iPad Split View next to MVGO).
- **Buses standing at a stop** (`LiveMap.lookBack`): live trips are asked for from 3 min ago instead of 1 min, so a bus that stands at a stop does not vanish until it leaves.

## 0.1.2 (build 114) – a calmer, clearer route list

Feedback from a user on build 113 (Go now, Krems, 28 Nov 2026): the route cards read as a jumble of text.

- **When to leave** (`Reach.leaveText`, `ItineraryRow.leave`): more than an hour ahead the card says the clock time ("Leave at 18:02", "Departs at 18:02") instead of "Leave in 320 min". Go now uses the same line in the card as Plan (`leaveAlways`), "Walk all the way" included.
- **Facts under the bar** (`RouteFacts`): instead of one run of text ("2 changes · Walk to Unter-Meisling Ort · 6 min") two facts with their own symbol: on the left the walk to the first stop and the stop with its platform ("🚶 6 min  Unter-Meisling Ort"), on the right the changes. VoiceOver reads the full sentence as before.
- **Short rides in the bar** (`TimelineBar`): a ride of a minute or two keeps a block wide enough for its mode symbol instead of a blank sliver, so the number of changes matches what the bar shows.
- **Look-alike routes** (`SmartRouting.pruned`): of two routes leaving together, one that arrives at least 10 min later with no fewer changes goes when the faster one walks no longer than it saves (the same buses at 19:41 twice: walk 23 min and arrive 22:06, or change again and arrive 22:32).

## 0.1.2 (build 113) – the line on the map follows the ride, iPad map up to the top

- **Line of a ride on the map** (`LegShape.withoutDetours`, `Leg.tidyingShape`, `TransitousClient.usable`/`refresh`/`trip`, #114): the router draws a ride along the tracks of OpenStreetMap. Around large stations that line could leave the route between two stops in a row, run along other tracks and come back (Paris, 27 Nov 2026: RER A Châtelet – Auber, 1.7 km apart, came with 14.2 km of line). Such a piece is now replaced by the straight way between the two stops when it is at least 3.5 times as long as the straight way and at least 1 km longer. Rail, suburban rail, metro and tram only; buses, ferries and walks stay as the server sends them. Reported by a user.
- **iPad: map behind the panel** (`StationMapView.mapEdges`, #120): in the iPad layout the station map ignored only the bottom safe area, so a band in the background colour (black in dark mode) stayed above it. Behind the panel the map now reaches over all edges; on the iPhone it stays below the navigation bar as before. Reported by a user. Not seen on an iPad yet: CI runs on an iPhone simulator.
- **UI tests** (`openRoute` in F02 and F07, #136): since build 111 the first route in Plan can start behind the tab bar; the tests bring the row up before the tap. Test code only.

## 0.1.2 (build 112) – lock screen and get-off alert while the phone is locked

Second part of the stability review (27 Nov 2026). These change behaviour in the background and were not run on a device: see "to test on an iPhone" in the pull request.

- **Live Activity stays live while Publit follows the trip** (`LiveTripActivity.handOver(keeping:)`, `TripSession.refreshIfDue`): on going to the background every Live Activity was ended (it stays on the lock screen but leaves the Dynamic Island and can no longer be updated). The started trip that the location goes on following now keeps a running activity: live times every two minutes, boarding/riding/arrived and "next stop" as they change. It is handed over as before when the following ends, and ended after the arrival even when no fix comes any more. All other activities are handed over as before.
- **Location-based get-off alert** (`GetOffAlerts.wantsTracking`, `TripStatus.isBetweenRides`): the location followed each ride only from 2 minutes before it. With the phone locked earlier, or during a change of more than about 12 minutes, tracking was off, iOS suspended the app and the alert never came. It now follows a started trip from 20 minutes before the first ride until 10 minutes after the last one, without a gap.
- **Nearby widget and watch complication**: up to 10 departures per stop are loaded (4 before), and the Nearby widget has a timeline entry after each departure, so a train that has left drops off without a new load.

## 0.1.2 (build 112) – stability review

Review of the whole app before the first talks with operators (27 Nov 2026). Fixed:

- **Live times from the other direction** (`LiveMatch.towards`): a station board lists both directions of a line, often due in the same minute. The extra live sources (Wiener Linien, ÖBB, search.ch, VRR …) matched a ride by line and timetable time only, so a ride could take the delay or cancellation of the train going the other way. The ride's headsign now picks the departures going its way; with no resemblance at all, everything is as before.
- **"Later connections" vanished on refresh** (`PlanModel.laterPages`): the minute refresh of a "now" search (and pull to refresh) put the first page back and dropped the pages loaded with "Later connections". They stay now, paging continues where it was, and a page that arrives during a refresh is no longer thrown away.
- **Reminders did not follow delays with the screen locked** (`TripSession.follow`): background refreshes stored the new times without moving the leave and get-off reminders or announcing a platform change or cancellation; in the app nothing differed any more afterwards, so they were never moved. One failed background refresh also ended the background checks for the trip.
- **A late answer undid "Switch to this connection"** (`TripStore.update(_:with:replacing:)`): a live refresh asked for the old route and answered after the switch wrote the old route back.
- **Saved trips and tickets could be lost** (`JSONFile.loadList`, `JSONFileRescue`): one unreadable entry (or a file the iPhone could not read yet) made the store start empty, and its next save replaced the file. Lists are now read entry by entry, and the file as it was is kept as "….unreadable" before anything is written over it.
- **One odd ride failed the whole answer** (`LossyList`): a route or departure missing a field the API promises is skipped instead of showing "Unexpected response from the routing service".
- **Crashes on outside input**: a Wallet pass with a number field too large for a whole number; a shared-route link with an absurd time (`d=1e30`); absurd countdowns and delays from operator boards.
- **Smaller**: an overall time limit for requests that trickle in (90 s, live sources 20 s); the Apple Watch no longer waits for a location forever (20 s); a notification tapped to launch the app is opened once the app is ready instead of being dropped; the get-off alert is posted once when two fixes arrive together; trip tracking switches off when the location permission was taken away; the Departures widget keeps all loaded departures and reloads before a busy stop runs out; the Live Activity countdown reads the clock once.

## 0.1.2 (build 111) – earlier connections above the routes

- **Earlier connections** (`PlanModel.loadEarlier`, `PlanView`): "Now" and "Depart" searches only offered later connections below the list. A button "Earlier connections" above the first route now loads the page before it (the router's previous-page cursor), including trains that already left. A live refresh keeps the earlier routes loaded by hand above the refreshed ones (`PlanModel.keepingEarlier`). Asked for on 27 Nov 2026.

## 0.1.2 (build 110) – late trains stay in the list

- **Late trains in "now" searches** (`LateTrains`, `PlanModel.addLateTrains`): live delays for Austria and other regions come from other operators after the router answered (`LiveOverlay`), so a train whose timetable time had passed was missing although it ran late and could still be caught. A second search from 30 min before the searched time adds the routes whose first ride is due before it but, with live times, has not left yet.
- **No flip back to "on time" on refresh** (`LateTrains.carry`): a live refresh keeps the delays already on screen until the overlay has them again, and keeps a late train the server no longer lists until it has left. Reported on 27 Nov 2026.

## 0.1.2 (build 109) – leave earlier, still catch the train

- **Still catch the connection** (`CatchEarlier`, `CatchEarlierRow`, `RouteBuilder.lead`): Transitous plans Austria and other regions on the timetable; live delays from Wiener Linien, ÖBB and others arrive afterwards (`LiveOverlay`). When such a delay breaks a change on a route that has not started (or makes it unlikely, under 50 %), Publit now searches a way from the start to the connection's platform that arrives at least 2 minutes before it leaves, with live times, and joins it with the rest of the route. The latest way whose changes are safe (70 % or more) wins. Route details show "Still catch <line> · Leave x min earlier, at HH:MM", and the route list gets the rescued route too. The router never lists it itself: it leaves earlier for the same arrival, so it counts as dominated. Reported on 27 Nov 2026 (U1 → U4 → REX to Krems, U4 late at Wien Heiligenstadt, "no backup found").

## 0.1.2 (build 108) – plan from the vehicle you are on

- **Plan from this vehicle** (`OnBoardPlan`, `OnBoardPlanView`; in a vehicle's trip and in the map's vehicle sheet): you are already on a tram, bus or train and want to go somewhere else. Pick the destination; the search starts at the vehicle's next stop at its live arrival time, and a route that stays on the same vehicle becomes one ride from where you are. Routes that arrive later without fewer changes (get off and wait for the next tram the same way) are left out. A saved or started route refreshes its ride from the vehicle's trip (part ID `ride:<from>:<to>:<tripId>`, `TripRefreshCoordinator.fetch`) and the rest from the planned route.
- **Credit:** the idea comes from **BudapestGO**, the app of BKK (Centre for Budapest Transport), which introduced "On-board Journey Planning" in 2022. Thank you, BKK!

## 0.1.2 (build 107) – "Arrive by" lists only routes in your direction

- **Plan, "Arrive by"** (`Itinerary.runsBackwards`, `TransitousClient.usable`, #188): with smart routing on, a search by arrival time could list routes that start at the destination and end at the start (the bus in the wrong direction, walks with the lengths of the reversed route). The server answers that way when slower direct rides are asked for together with "Arrive by"; such routes are now dropped from every route search.

## 0.1.2 (build 106) – the Dynamic Island opens on a long press

- **Live Activity in the Dynamic Island** (`TripLiveActivity`, feedback on build 105): a long press on the island did nothing. The expanded view had grown to up to seven rows (two-line sentence, vehicle, "Then", next stop, progress, destination) and so went over the height iOS allows (about 160 pt), and iOS then does not open it at all. It now has a short top row (step icon, sentence in a smaller font, labelled countdown) and below it one line (on board: next stop and stops to go; otherwise the vehicle), the progress bar and the destination with "Show ticket". "Then: …" stays on the lock screen.

## 0.1.2 (build 105) – a faster way while you walk to a ride, Live Activity readable on the watch

- **Live trip** (`TripAlternative.faster`, `FasterWay`, `LiveTripView`, #110): while a trip goes to plan and you walk to a ride, Publit looks once per walk from where you are to the destination. When another stop, an earlier vehicle or another line arrives at least 3 minutes earlier, a green card "Faster" shows it; "Switch to this connection" takes it.
- **Live Activity on Apple Watch** (#176): in the Smart Stack the trip's card has its own fixed dark ground and light text; before, it took the iPhone's background colour and could hardly be read while the iPhone was in light mode. Lock screen and Dynamic Island are unchanged.

## 0.1.2 (build 104) – exit numbers more often, deleted tickets stay deleted

- Station exits: when no door lies on the walk's path, Publit takes the signed exit with the smallest detour towards where the walk goes, so the exit number shows more often (also `local_ref`, exit names after the station's name, a third Overpass server).
- Tickets: a ticket from the first ticket version that was deleted no longer comes back on the next launch or update.

## 0.1.2 (build 103) – the station map opens again

- **Pull to open the station map** (`MapHero`, feedback on build 102): in build 102 the pull no longer opened the map. The list bounced back in the same moment the finger let go, and that bounce took the pull back before the release was seen. Now only a pull back while the finger is still on the list cancels; any end of the touch (tracking or interacting ends) opens an armed pull. A device that reports no scroll phases opens at the mark as before build 102.

## 0.1.2 (build 102) – smoother way into the station map

- **Pull to open the station map** (`MapHero`, `NearbyView`, feedback on build 100): the map opens when the finger lets go, not in the middle of the pull; a light tap is felt when the pull is far enough, pulling back before letting go opens nothing. On iOS 18 the station map grows out of the map at the top (zoom transition) instead of sliding up, and the pull no longer also reloads the departures under the opening map.

## 0.1.2 (build 100) – widgets and complications, saved connections and lines, Wallet passes, plan around your ticket

- **Widgets** (`ShortcutsWidget`, `NearbyWidget`, #6, #19): "Shortcuts" opens the routes to Home, Work or your own places with one tap (Home Screen and Lock Screen); "Departures nearby" shows the stops closest to you, favourite stops first when you are near them.
- **Apple Watch complications** (`PublitComplications`, #18): the next departure at a chosen stop, or Publit with one tap, on the watch face.
- **Own shortcuts** (`SavedPlace.shortcut`, `ShortcutEntity`, #22): places can become shortcuts with their own symbol next to Home and Work, in Nearby, the watch, the widget and Siri ("Route to … in Publit").
- **Saved connections** (`SavedConnection`, #28): Plan has a star that saves the connection from → to; Favourites lists it with the next departure and the way back.
- **Lines in one direction** (`SavedLine.directionId`, #21): a line saved from its detail keeps its direction and opens that direction's departures.
- **Wallet passes** (`WalletPassImport`, `ZipReader`, #20): .pkpass files can be imported as tickets with their code, colours and fields.
- **Scanned PDF tickets** (`TicketRecognizer`, #5): text in pictures inside a PDF is read too and merged with the PDF's own text.
- **Plan around a ticket** (`TicketRoutePlanView`, `SectionPlanModel.aroundTicket`, #23, #24): a ticket's detail has "Plan around this ticket": the ride on the ticket stays fixed, the way to its start and on from its end is planned.
- **Plan in sections** (`SectionPlanModel.split`, #10): "Change at…" splits a section at a stop of the found route.
- **Station map** (`MapHero.pullToExpand`, `StationMapView`, #17): pulling Nearby down opens the station map, its "Departures nearby" pill leads back.

## 0.1.2 (build 99) – fixes from build 98, sections in your order, all routes on one map

- **Map at the top** (`MapHero`): whether the map has scrolled away is decided by the list's own scroll offset (iOS 18+), not by a rest position caught once; caught while a screen or sheet slid in, the map stayed hidden for good.
- **Vehicle position** (`TripProgress.position(path:)`): between two stops the estimated vehicle follows the ride's shape instead of a straight line (a Vienna–Venice bus was drawn in the middle of Styria).
- **Change chances** (`SmartChangesSection`, `ItineraryRow`): shown with smart routing off too; estimates show their percentage with "≈". Delay history is always loaded for the planned countries.
- **Plan in sections** (`SectionPlanView`, `SectionPlanModel.moveStops`): places can be dragged into another order (or with "Edit"); times and durations no longer get cut off, line badges wrap instead of being squeezed one letter wide.
- **All routes on one map** (`CompareRoutesMapView`): iPhone Plan has a map button with every route found, pick one and open it.
- **Ending a trip** (`LiveTripBar`): a started trip always shows in the bar, also when it was hidden before it started (it kept running out of sight); the X on a started trip ends it.
- **Ticket shop** (`TicketShop.isTestBuild`): buying in Publit only in TestFlight and development builds, never in the App Store version.

## 0.1.2 (build 98) – plan in sections, your way out, last connection, your trip on the watch

- **Version 0.1.2**: Apple closed 0.1.1 for new builds once it was approved for the App Store (upload of build 97 refused, error 90186), so build 97 never reached TestFlight and its changes below arrive with this build.
- **Boarding position and exit** (`ExitAdvice`, #162): for metro and train rides that end in a station, the route, the live trip, the Live Activity and the watch say where to board and which exit to take; "Choose exit" remembers your own exit per station and destination.
- **Last connection** (#161): Plan has a third time option "Last" next to Depart and Arrive; it lists the last connections that still arrive in the night after the chosen day and marks the one that leaves last. Home, Work and saved places have "Last connection" as an action.
- **Apple Watch and Live Activity** (`WatchAutoOpen`, #160): a started trip opens by itself on the watch; the Live Activity and the Dynamic Island show the step, a labelled countdown, the vehicle with line, direction and platform, and a progress bar.
- **Plan in sections** (`SectionPlanView`, `SectionPlanModel`, `RouteBuilder.chain`, #144): Plan has "Plan in sections": places in order with stops in between, for each section how to travel (public transport, on foot, by bike, by car) and which departure, and a stay at each stop. The sections chain by time and become one route that can be started and saved; only its public transport parts are asked for live times.
- **Share links** (`SharedRoute.parts`, `RouteBuilder.assemble`, #145): the link of a route built leg by leg carries its parts and opens with the same legs; older versions get the search as before.

## 0.1.1 (build 97) – go on another way, appointments as destinations, without long-distance trains, steadier maps

- **Walking** (`StreetComparison.walkIsAChoice`, #110): the walk is listed first among the routes when no ride gets there sooner door to door (waiting counts), also on the watch. Before, only its duration was compared with the fastest ride's.
- **Route options** (`RouteOptions.regionalOnly`, #119): "Without long-distance trains" leaves out high-speed, intercity and night trains, by mode in the search and by name or operator in the answer.
- **Trip** (`TripView`, #130): the menu on a stop of a trip has "Departures", which opens that stop's departure board.
- **Saved addresses** (#122): addresses that share an ID no longer replace or remove each other.
- **Onboarding** (#140): "routes wherever you go" instead of "across Europe".
- **Route details** (`LegChangeView`, `RouteBuilder.choices`, #142, with the core of #141): an opened ride has "Go on another way". It lists the ways to go on from where that ride starts, not before the legs in front of it arrive; the choice becomes a route of its own that can be started and saved. Live times of such a route are refreshed part by part (`TripRefreshCoordinator.refresh(route:)`).
- **Calendar** (`CalendarTrips`, `CalendarSuggestions`, #159): appointments with a place are offered as destinations in Plan, the place search and Nearby; off by default, access is asked for when it is turned on.
- **Stability** (`MapHero`, diagnostics of build 96): the app froze for 5.8 s in the map renderer on the way back from Tickets to Nearby, after iOS had warned about memory. The maps at the top of Nearby, Go now, a route, a trip and a line stayed alive under other screens and tabs; a covered map is now let go after 20 s, and at once in the background or on a memory warning, and built anew when its screen comes back.
- **Diagnostics** (`CrashReports`, `HangLog`): a memory warning notes how much memory Publit itself uses. A request that iOS froze with the app and that timed out in the background stays a step and is no longer an error entry.
- **Data** (#135): the feed has no bus 240 Krems → St. Pölten; recorded in `docs/DATA-SOURCES.md`.

## 0.1.1 (build 96) – no crash on first launch on a Mac

- **Onboarding** (`RootView`): the iPad app on a Mac ("Designed for iPad") crashed half a second after the first launch: the onboarding cover was presented in the very first render pass, and `OnboardingView` found no `LocationManager` in its environment (crash report build 67, macOS 27.2). The cover now opens from `onAppear`, and `LocationManager` and `FavoritesStore` are passed to it explicitly.

## 0.1.1 (build 95) – position beam, change map up close, live bar for later trips, Route map

- **Your position** (`HeadingDot`, `UserHeadingView`): the blue dot with a fading beam the way you face, like Apple Maps' own position (what the live trip had until build 79), instead of build 80's white arrow inside the dot. On every map.
- **Change map** in the live trip (`ChangeGuideCard`): opens on the change itself (get off, board, the way between, at least ~250 m) instead of `.automatic`, which also took in your position and showed half the country.
- **Live bar**: a trip started by hand stays in the bar however far ahead it leaves; it only took started trips leaving within 3 h, so a trip started for a later day vanished from the bar. The live trip's stage card shows the day or hours instead of "7476 min" for such trips.
- **Map at the top** (Route and every hero screen): placed every frame from the hero row's real position, not from a rest remembered once; on Route the rest was caught mid-push and the map lay over "Leave now".

## 0.1.1 (build 94) – the map really scrolls with the list; community card redone

- **Map at the top**: still stood still while scrolling in builds 91–93. A new UI test (F31) measured it: the list moved 240 pt, the map 0, while every position source reported the right offset. The cause was the map's lower edge, held at its rest: scrolling up moved the map up and made it taller by the same amount. Now the edge moves with the list. The row's place is handed to the map through an observed object (`MapHeroTrack`, global frame) instead of a preference; the list's scroll offset (iOS 18) is the fallback. F31 checks map and first card move by the same amount.
- **Settings → Community**: new card: header with the yellow community tile, "Suggest features and vote" and "Support Publit" as two tiles side by side (the support button was nearly invisible), "What's new in Publit" as a row with its own tile and a chevron, separators full width.
- **CI**: the CI workflow can run a single UI test on demand (`ui_only`).

## 0.1.1 (build 93) – the map scrolls with the list, no recent searches under the Plan form

- **Map at the top**: when scrolling, the cards slid under the map, which lagged or stood still (it followed the hero row's reported place, which a list does not report every frame). On iOS 18+ it now follows the list's own scroll offset every frame and goes up exactly with the content; iOS 17 keeps the row-based fallback.
- **Plan**: "Recently searched" no longer appears under the form; recent searches are in the place search (tap From or To). Under the form only results show, once a search has started.

## 0.1.1 (build 92) – the first card under the map is tappable again

- Build 91 placed the map at the top from the hero row's reported position, which inside the list is off; the map (a UIKit view that takes touches over its whole frame) reached over the first card, so "Where to now?" and other first cards could not be tapped at their top. The map is now placed from the bar's lower edge, where the row sits at rest, and only follows the row's movement.

## 0.1.1 (build 91) – maps edge to edge, a real pin

- **Maps at the top** (Nearby, a route, Go now, a departure's trip and now also a line) are edge to edge again, up under the bar and fading out right above the first card, as in build 87. Build 88 had put the map into the list's first row, which the list drew inset with rounded corners, like a frame around it. The map now lies over the list and moves along with it, so it stays movable and zoomable right there; it ends at the first card (MapKit's view takes touches over its whole frame, so it must not lie over the card). Pulling the list down stretches the map.
- **A line** (Lines → a line) shows its route with the vehicles in that map at the top instead of a card in the list; the expand key opens it full screen.
- **Choose on map**: a new pin (ink head with the yellow dot) that lifts while the map moves and sets down where it stops. The own tap gesture on the map is gone: it swallowed double-taps (no double-tap zoom) and made the map jump. Now pinch, double-tap, two-finger tap and rotate work as in any map; the pin always marks the middle.

## 0.1.1 (build 90) – maps you can touch, walking fix

- **A departure's trip** (tap a departure) shows its map at the top like Nearby and a route, with the expand key for the full map.
- **Maps everywhere work in their small size**: the map at the top of Nearby, Go now and a route moves and zooms right where it is, and on Nearby a tap on a station opens its departures. The expand key still opens the full map.
- **Walking navigation**: a walking-only route opened the first walk ever saved (an old walk in Annenheim, also in Apple Maps) instead of the one just planned. Walks have no ID from the router, and every walk matched the first saved one.
- **Settings → Community**: the card sits in one rounded group with "What's new in Publit" again, and the community icon no longer sticks out to the left.

## 0.1.1 (build 89) – measured change chances, change alerts, learning from your trips

- **Change alerts**: for a started trip (and trips with a running Live Activity) every coming change is recomputed when live data changes and, on foot between two rides, from how far you still are from the departure and how fast you walk. Below "likely" or when the connection is cancelled: a notification "Your connection at … is unlikely – n alternatives"; tapping it opens routes from the change stop (or from where you are) to your destination, leaving now. One alert per change, another only if it gets clearly worse; none for through-runs. Settings → Smart routing → "Change alerts".
- **Learn from my trips** (off by default, on the iPhone only): during started trips Publit measures how long each change really took and whether you made it, keeps only those values (no location track), and learns your own walking model – pace, stairs, lifts, platform and station changes, your own overhead – which also applies to changes you have never made. Changes made often also use your own success rate. "Reset learned preferences" deletes it.
- Background limits: iOS runs background refreshes when it chooses (often not every 15 minutes); during a started trip with learning or the location-based get-off alert, location fixes keep the checks going.

- **Smart routing**: the chance of a change now comes from measured delays where Publit has them (new table per country on publit.eu, built by `services/delay-history` from open real-time feeds): the feeder's arrival delay and the connection's departure delay at that stop, line and time of day, combined (a connection that often leaves late helps). With live data: the current forecast and how far such forecasts are usually off at that distance. The walk adds lifts, levels, a platform that changed after planning, a station change and big stations; "Extra time for changes" comes on top. Cancellation rates count. Through-runs (same vehicle continues) are always safe.
- Under each change: "Based on N past trips" or "Estimate". Without measured data the old rule of thumb stays, shown without a percentage. Few observations never give 99 %.
- Thresholds (Safe 90 %, likely 70 %) stay until the new chances are calibrated against real outcomes (docs/calibration.md).

## 0.1.1 (build 86) – the Nearby map everywhere

- The maps on a departure (trip view), "Track vehicle", a line, the platform map and the change guide now work like the Nearby map: you with the arrow the way you face, the stops by name where there is room (MapKit hides names that would overlap), the location button and the compass, movable and zoomable. Route maps get the location button too.
- What's new: "Nearby is a map" shows the real Nearby map (your position, the stations around you, tap one for its departures).

## 0.1.1 (build 85) – What's new you can try

- **What's new** after the update is now a short story instead of a list: an intro, one card per new feature with a small live demo (the search types itself, drag between the old and the new Plan, turn the beam on the map, tap a pass and watch the ICE disappear, a bus that rings one stop early, place names changing while the app stays the same), "Try it" to jump right there, the fixes, and the wish list and support last. Swipe or use the buttons; nothing moves on by itself, and Reduce Motion shows each demo still.
- Settings → Community → "What's new in Publit" opens it again.

## 0.1.1 (build 84) – Park & Ride to more stations

- **Park & Ride**: when the nearest station is more than 5 minutes' drive away, Publit also searches up to that drive plus 10 minutes (at most 25), so a second station on another line competes too (two stations about 10 km from home). Stations past your local one in the next town still stay out. Later connections follow the same rule.
- No station within 15 minutes: Park & Ride searches up to 25 minutes.

## 0.1.1 (build 82) – routes for your ticket

- Route options → My tickets: Deutschlandticket, BahnCard 100, KlimaTicket Ö, the VOR KlimaTickets (MetropolRegion, Region), Jahreskarte Wien, the KlimaTickets of Upper Austria, Salzburg, Tyrol, Styria, Carinthia and Vorarlberg (VMOBIL), and the Swiss GA. Several at once.
- Routes then only use rides the tickets cover, checked by train type and by the country or Austrian state where each ride starts and ends (from the stop IDs). No ICE with the Deutschlandticket, no train into Vienna with KlimaTicket Region, no CAT with any KlimaTicket.
- Tickets saved in Tickets are recognised and marked in the list. When no route is fully covered, Publit says so.
- The Deutschlandticket switch of builds 72–81 carries over. Fixed: its search asked for "RAIL", which in MOTIS means every train, so ICEs came back and were only dropped afterwards, leaving few or no routes.

## 0.1.1 (build 81) – clearer at a glance, community first, support Publit

- **Changes in a route**: the change block no longer repeats stop, line and direction from the steps around it. One line says where (“Change at Krems Bahnhof”) with your buffer as a badge, one line both times and platforms (“5:43 · Platform E2 → 5:52 · Platform 2”), a small line the lines and the walk. Warnings stay.
- **Route list**: “Recommended”, “Least walking” and the other labels stay on one line; when the reason beside them does not fit, it moves below instead of squeezing the labels.
- **What's new**: after each update a short note with what changed, and right below it the wish list – Publit is a community project.
- **Settings**: the wish list is a card at the very top (“Publit is a community project”); the start screen is under “General”.
- **Support Publit**: monthly support (1.50, 3, 5, 10, 20 or 50 € a month) or a one-time tip, from the community card in Settings and in What's new. It unlocks nothing; every feature stays free for everyone.

## 0.1.1 (build 80) – the same on every map

- **Your position with the arrow on every map**: the blue dot with the arrow the way you hold the iPhone is now the same in Nearby, the station map, the live trip, route and line maps and on the iPad. When the map is turned, the arrow still points the real way. The compass runs only while a map is on screen.
- **Station map close up**: zoomed in close (about 450 m), every stop gets its own pin, whatever runs there: each side of the street and each platform, as Nearby lists them. Further out, street stops are split by side as before, and from about 1.5 km stations are one pin.

## 0.1.1 (build 79) – arrow on your position

- **Nearby map**: your position is a blue dot with an arrow that points the way you hold the iPhone. The walk drawn to the nearest station (build 77) is gone again.

## 0.1.1 (build 78) – which way you face

- **Nearby map**: your position shows the direction you are holding the iPhone (the beam from the live trip), so you see which way to turn to the stations. The compass runs only while the Nearby map is on screen.

## 0.1.1 (build 77) – the way to the nearest station

- **Nearby map**: the walk to the nearest station is drawn on the map (Apple Maps' walking route, not a straight line), with an arrow showing which way to go. It follows you as you move.

## 0.1.1 (build 76) – map at the top, search like Apple Maps

- **Nearby**: the map is the picture at the top and the list scrolls over it, like a workout's route in a fitness app. No more panel to drag: pulling it opened the search by mistake and moved the map along. Tap the map or the expand key for the full station map.
- **Routes** ("Where to now?", Home and Work from Nearby) and **route details**: the same map at the top with the routes on it; tap it or the expand key for the full map.
- **"Where to now?"** opens the search as a page of its own instead of a window over the list; after picking a place the routes open directly.
- **Walks keep their path**: after a live refresh of a saved trip, walks were drawn as a straight line from start to end (right across rivers), because refreshes often come without the walk's path. The saved path now stays, also on shared routes. Trips whose path is already lost need to be saved again.
- **Station exits at railway stations too**: walks out of a train or S-Bahn station (not only the metro) name the exit from OpenStreetMap, by number or by name ("Take exit Nord"), and the live trip map marks the door to go out by.
- **Search like Apple Maps** in Plan (From/To), "Where to now?", Home/Work, saved places and the station map: addresses and places come from Apple Maps' autocomplete as you type, so every street and house number is found; stops still come from Transitous and lead when they match. The search field is active as soon as the search opens.

## 0.1.1 (build 75) – routes start and end at the station

- Routes from or to a stop are searched by its stop ID: no more extra "Walk 43 m" before the train or "Walk 5 m · 2 min" after arriving at the station itself, and the arrival time is the train's arrival. Falls back to coordinates if the stop ID is unknown or finds nothing. Cycling or driving to the first stop still starts at the coordinates.

## 0.1.1 (build 74) – Nearby as a map

- Nearby on the iPhone works like the live trip: the map fills the screen and the whole Nearby list is a panel over it (pull it down, half or up; it starts half). "Where to now?" heads the panel, so the search is there at every height. The map shows you and up to eight stations of the list with names; tap one for its departures. Settings and "Station map" stay at the top. Settings → Nearby → Map off, no location permission, or iPad: the list as before.

## 0.1.1 (build 73) – everything from the open branches

Merged in: community feedback (wish list, Apple Maps addresses, fixes), tapping a line in a trip, Austrian line names, at the stop without a walk, rows that lead with what matters.

- **Austrian regional trains** show their line like the ÖBB app and station boards ("R 44", "REX 3") instead of the train number ("R 6046"); the train number stays as detail.
- **Tap a line in a trip** (route details, live trip, Apple Watch) to open the vehicle's whole trip: every stop, map, line.

### Suggest features and vote, in the app
- **Settings → Suggest features and vote**: the wish list from publit.eu/wuensche right in the app. Suggest a feature, vote for others (tap again to take the vote back), sort by most votes or newest, see what is planned, in progress or done. No account: a random ID on the device marks your votes.
- Once after the update a short note points to it ("Show the wishes" / "Later").

### Fixes
- **Home and Work**: setting Work no longer removes Home (and the other way round) when the search gives both addresses the same ID, as seen with addresses in different countries.
- **Map lines**: a metro, tram or bus line that runs from A to B and back is no longer drawn with a straight line from one end to the other, as if it were a ring.
- **Search finds addresses with house numbers**: the place search (Plan, Home and Work, Saved) now asks Apple Maps for addresses and places next to Transitous, because OpenStreetMap often lacks the house number or the street. With a number in the query the address with exactly that number comes first. Settings → Search reads "OpenStreetMap and Apple Maps"; with Google chosen, Apple is not asked.
- **Search**: a big street in another city is found again from home. A town after a comma ("Corso Buenos Aires, Milano") turns off the pull towards your position; when no nearby result has all the words, Publit also searches without your position and puts those matches first.
- **Dropping a pin on the map**: letting go after the long press counted as a tap on the empty map and closed the pin's sheet right away. Now the sheet stays.
- **Countdowns**: the shared minute clock ticks right away when the app comes back from the background or the system time or time zone changes, so countdowns are never a minute behind.


## 0.1.1 (build 72) – Deutschlandticket routes, start with your stop

- Route options: "Deutschlandticket" shows only routes with local and regional transport (no ICE, IC, EC, FlixTrain, night trains or long-distance coaches). If a Deutschlandticket is saved in Tickets, the options say so.
- Settings → Start screen: "A saved stop" opens Publit with the departures of the stop you pick, every time.

## 0.1.1 (build 71) – station exit numbers

- Coming up from an underground station, the walk shows the signed exit number from OpenStreetMap: "Take exit B2" (or "Take exit B2 towards Ludwigstraße"), also in the change guide and the spoken directions. Where OpenStreetMap has no number, it stays "Exit towards …".

## 0.1.1 (build 70) – map in Nearby

- Nearby: a small map above the departures shows where you are and where the listed stations are, for orientation. Tap a station for its departures, tap the map for the full station map. Settings → Nearby → Map turns it off.

## 0.1.1 (build 69) – coverage map, all tester builds together

- The "Data gaps" map and the "Not reliable here" warnings now cover the real coverage of Transitous worldwide, not only Europe.
- The coverage atlas updates itself: publit.eu rebuilds it every week from all Transitous sources, and the app (and the watch) load the newest one at most once a day. A region that Transitous adds shows up without an app update; the built-in copy is used until then or when offline.
- Contains everything from TestFlight builds 66 and 67 (wide "Search routes" button at the bottom, timetable order, busy-server handling …) together with the later work on main (platform map, train types, Park & Ride …). Build 68 had missed the 66/67 changes.

## 0.1.0 (build 67) – busy server, calmer route list

- Transitous busy (HTTP 429): asked once more after two seconds; if it is still busy, a plain message ("Transitous is busy right now …") instead of a status code, and routes already on screen stay.
- Plan: "Tomorrow" (or a date) only on the first route of each new day, not on every row.
- Plan: the "Recommended: …" capsule no longer covers the last rows and notes; the list scrolls clear of it.
- Plan: short ride blocks in the timeline show the mode icon instead of staying blank; "Walk to …" stays on one line; even spacing in "1 change · 704 → …".
- Route detail for driving and cycling: no repeated "🚗 17 · Direct" chain and no empty gap under the time; the steps name the start, like the destination.
- Route map: the whole route fits the map's shape, so a north–south route in the wide preview keeps both ends in view.

## 0.1.0 (build 66) – everyday feedback (TestFlight)

- Line trip: each stop now reads like the departure rows on the start screen, stop on the left, time on the right (platform and delay before the time).
- Plan: one wide "Search routes" button under From/To, time and route options (as in the ÖBB app) instead of the small round icon next to the destination; disabled until a destination is set.
- Plan: routes are always in timetable order, later ones further down: by departure for "Depart", by arrival for "Arrive"; "Earlier/Later connections" keep that order.
- Plan: routes on another day than the one searched for are marked ("Tomorrow" or a date, system wording in every language); arrivals after midnight show "+1".
## 0.1.0 (main, after build 65) – tester feedback

- Park & Ride drives to a station near the start, at most 15 minutes, then the train. Before, the router could drive most of the way (8 min into town, then a 2-minute bus to the destination station, or past the local station to the next town). Routes where the drive is longer than the rides are dropped; if none are left, the usual routes show and driving is in "Other ways".
- No stop within walking reach (30 and 45 min found nothing): Publit now tries driving to the nearest station before suggesting a two-hour walk, and says so above the routes.
- Route details show the kind of train (Railjet Xpress, Intercity, Regional train …) and whether the vehicle is wheelchair accessible, where the timetable data says so.
- Paris: metro lines 3bis and 7bis are named as on the platforms (not "3B"/"7B"); RER directions show the terminus instead of internal service codes ("ZEMA", "NEGE").
- Train names: German ICE/IC trains no longer show DB's internal line number ("29") but the category ("ICE", with "ICE 1006" beside it); Hungarian (MÁV) Railjets show as "RJX 66" instead of "xpress 66".
- "Where to now?" can start somewhere other than the current location: tap "From … Change".
- Departures show the next stop with the platform ("Next: Karlovy lázně · Platform A"), so you can tell which way a line goes even if you do not know its destination. Also in the per-line view of Nearby.
- New in Settings → Stations, three switches:
  - **Platform map** (on): a station's platforms on a map, each with its lines and next stops.
  - **Departures by platform** (off): a "Platforms" view on the stop board, departures grouped by platform with where they go next.
  - **Change guide** (on): during a live trip, a map from the platform you arrive at to the one you leave from, with the walk, stairs, lifts, levels and exits, and whether it is step-free.
- Map: a short long press (under about a second) dropped a pin and closed it again right away, because letting go also counted as a tap on the empty map. The pin now stays.
- Platform map is compact: the map and a row of platform buttons; the tapped platform shows its lines and next stops. Not shown in the Lines view.
- Plan: the "Now" button next to the date and time no longer wraps letter by letter ("N/o/w") in English; with too little room it shows just the clock.
- New texts translated into all 15 app languages.

## 0.1.0 (build 65) – App Review fixes

- Onboarding: the location step has a single "Continue" button that always leads to the system permission request (the "Not now" button is gone; swiping on also asks).
- Settings → Smart routing: "Use my walking speed" shows "From Apple Health" with the Health icon right at the switch, so the Apple Health (HealthKit) use is visible before turning it on.

## 0.1.0 (build 64) – first App Store release

- Version reset to 0.1.0 for the first public release (earlier 0.6.0 builds were TestFlight only).
- Live Activity on Apple Watch: the trip's Live Activity appears in the watch Smart Stack with a compact layout (line, countdown, platform, next step).
- Watch tickets: code on pure white, details hidden in Always On so the code stays visible, system overlays hidden.

## 0.6.0 (build 63)

### Missing data is now said out loud
- **"Not reliable here"**: where open timetable data is missing, Publit now says so right where you look, and which data is missing (for example Carinthia: local and regional buses; Madrid: metro and city buses; Istanbul: metro, trams, ferries; places without any timetable data). It appears in Plan (start and destination), route details (start, changes, destination), Nearby, stop departures and the place lists, with a link to the coverage map of the website.
- **Map**: new layer "Data gaps" (Map layers, on by default) draws these areas in orange; a card over the map names the area in the middle of the map and what is missing.
- Works offline: the areas are bundled (generated from the website's coverage map by `tools/coverage/make_atlas.py`, see docs/COVERAGE.md); nothing about your position is sent anywhere.
- New texts translated into all 15 app languages.

### Apple Watch
- The Watch app is a small Publit of its own: live trip with one screen per stage and a map button for exactly that stage, the trip overview, saved trips, stops and places, search for a destination and trip planning on the watch, and your tickets with their codes (can be turned off in Settings). See docs/watch.md.

### Docs
- docs/DATA-SOURCES.md: the note about a fallback to motis-project.de was outdated (removed in build 42); Publit only uses api.transitous.org.

## 0.6.0 (build 62)

- Transfers: both vehicles with service identity, direction, arrival/departure station and platform, local times with live/timetable provenance, walking time and connection buffer. The shared overview is shown in route steps and ahead of the next change while riding, as well as on the connecting walk and boarding screen. Platform changes, cancellations and insufficient buffers are highlighted; unknown platforms are labelled.
- Train division: explicit operator notices remain visible in route details and trip guidance, with the original text and operator link. Initial notice detection supports German, English, French and Italian. No front/rear carriage allocation is inferred; a missing notice does not mean the train will not divide.
- New connection texts translated into all 15 app languages.

## 0.6.0 (build 61)

- Live trip: the ticket button now opens saved tickets without recognised validity dates (including imported KlimaTickets) instead of offering only “Add ticket”. Undated tickets remain labelled without dates; no validity is inferred. Known expired/future tickets and tickets assigned only to another trip remain excluded from the shared suggestions.

## 0.6.0 (build 60)

- iPad and iPhone Duo (unfolded): their own layout. The map fills the screen and the content floats over it in a panel on the left, like Apple Maps on iPad.
  - Nearby: the live transit map around you (stations, lines, moving vehicles) next to the departures.
  - Plan and "Where to now?": every route found on the big map, the recommended one in its line colours with line badges where you board, the others pale underneath. An opened route fills the map with its start, changes and destination.
  - Live trip: the stages and details stay open in the side panel, the map shows the whole way next to it (nothing to pull up).
  - Tickets and Saved: the list on the left, what you open on the right.
  - Tabs at the top that turn into a sidebar. In portrait and landscape the panel takes about a third to 40 % of the width, the map the rest.
- iPhone, Slide Over, narrow Split View and the folded iPhone Duo keep the iPhone layout.

## 0.6.0 (build 59)

- iPad: Publit now runs natively on iPad, in every orientation, in Split View and Stage Manager. Tabs sit in the floating tab bar at the top; lists, routes and settings stay in a readable column instead of stretching across the screen.
- iPhone Duo: built with the iOS 27 SDK (Xcode 27), so the app fills the inner display and resizes when you unfold, instead of running letterboxed. On the inner display Publit uses the same wide layout as on iPad.
- Builds, tests and TestFlight uploads now run on Xcode 27.

## 0.6.0 (build 58)

- Switzerland: live times everywhere. Transitous has the Swiss timetable but almost none of its live data, so Publit now asks search.ch (Swiss public transport data) for delays, cancellations and track changes of trains, trams, buses, boats and cable cars. Stops are matched exactly by their Swiss stop number, not by distance.
- North Rhine-Westphalia: where Transitous has no live time, Publit asks VRR's journey planner; stops are matched exactly by their national stop ID (DHID). Essen, Münster, Bonn, Aachen and the Ruhr get live times for many buses and trams that had none.
- More of Germany: where Transitous has no live time, Publit also asks VBB (Berlin and Brandenburg), RMV (Hesse), VBN (Lower Saxony and Bremen), NAH.SH (Schleswig-Holstein) and VRN (Rhineland-Palatinate). Measured: Wiesbaden 7 → 43 of 44 live, Oldenburg 19 → 34 of 44, Kaiserslautern 11 → 22 of 39, Bremen 31 → 40 of 42, Berlin-Spandau 35 → 41 of 41. Each German stop is asked of one server only, picked by its national stop ID.
- The extra sources are only asked for rides without a live time from Transitous (fewer requests, Transitous still wins).
- Carinthia (Villach, Klagenfurt, Spittal, Wolfsberg): local buses are still missing. Transitous currently skips the Carinthian timetable when importing, so there are no bus rides for ÖBB's live times to correct; this has to be fixed in Transitous.

## 0.6.0 (build 57)

- Pasted map links are found again even when a few characters went missing while typing ("httwww.google.com/maps/…"); the leftover characters no longer become the place name.

## 0.6.0 (build 56)

- Long trips open at once: the route screen shows time and lines first and the rest (changes, actions, steps) a moment later with a loader, instead of the tap seeming to do nothing.
- "Where to now?": tapping a route no longer redraws the comparison map with every route first; the map only redraws when the routes change.
- Route shapes: a cheaper cache key (it walked the whole encoded line on every draw).

## 0.6.0 (build 55)

- Map, Apple Maps style with the lines first: the new default look "Transit" (paler streets), bolder line colours on a light edge, stations as rounded squares with their mode symbol, Apple's places with their symbols.
- Map search: a scope bar (All · Stops · Places · Addresses), up to 25 hits with distance and the place's coloured symbol.
- "Find nearby": restaurants, cafés, bakeries, supermarkets, shops, pharmacies, hospitals, hotels, ATMs, parking, EV chargers, petrol stations, toilets, museums, parks and bars, all shown on the map in their colour; "Search this area" after moving the map. Typing a kind ("Pharmacies") offers all of them around.

## 0.6.0 (build 54)

- Route: the preview map frames the route itself (not your location), uses Publit's own marks (ring at the start, ink dot at the destination, small rings where you change) and is drawn just after the screen opens, so routes open faster.
- Route: time and lines sit in one calm card; the line chain has no arrows any more and walks are small chips, centred next to the line badges.
- Live trip: "Trip overview / Back to now" is a round key in the map's button column at the top left instead of a capsule over the stage strip; the duplicate full-screen map key is gone. Start and destination use the same marks as on the route.
- Live trip: opened full screen, so pulling the panel down can no longer swipe the whole trip away.
- Saved: "Find a line" removed.
- Plan: stray separator lines under "To" and under "Now" removed.

## 0.6.0 (build 53)

### Release
- TestFlight without a Mac: every build tag is archived, signed in the cloud with the App Store Connect API key and uploaded by GitHub Actions (.github/workflows/testflight.yml).
- Bundle ID is now io.github.elija7580.publit (widgets, watch app and share extension follow), matching the App Store Connect record.

## 0.6.0 (build 52)

### Design
- Nearby "Where to now?" now looks like Plan's From/To card: same label column, semibold text and the round ink search key (no grey well any more).
- Home, Work and the next trip use one row type everywhere (Nearby and Saved): a round soft key with the symbol, semibold title, place below, an arrow when the row starts a route.
- Live trip: "Trip overview / Back to now" moved off the map's buttons to the bottom right, on the top edge of the panel; it moves with the panel and hides when the panel is fully up. The duplicate round overview key on the map is gone.
## 0.6.0 (build 51)

### Onboarding
- First launch shows three short steps: what Publit is, why it asks for your location (Allow location / Not now), Home and Work (set them right there), and where the live trip and widget are. Skip at any time; shown once.

### Settings
- Start screen: open Publit on Nearby or Plan.
- Live data sources: which operators Publit asks besides Transitous (Wiener Linien, ÖBB, ACTV, SL, TfL) and for what.
- Export my data: saved places and lines, trips, search history and tickets as one JSON file via the share sheet.

## 0.6.0 (build 50)

### Design
- The design language is written down in full (docs/design/README.md): colours, type, spacing, buttons, chips, sheets, floating controls, screens, motion, writing, accessibility and a review checklist.
- Map: white mode chips with a hairline instead of grey ones; layers and "My location" are round white controls in one column at the bottom edge (the blue system location button and the layers button in the bar are gone); hints and errors float as white capsules.
- Secondary buttons ("Other connections", "Now", "Open in Maps", ticket actions) share one soft style instead of the system's blue bordered buttons.
- Floating capsules ("Back to now", "Recommended: …") and the map preview button share one white look with a soft shadow.

## 0.6.0 (build 49)

### Plan
- Depart/Arrive and the date and time are bigger and spaced out; a "Now" button sets the time back to now.
- The ✕ (Clear destination) is gone; a search button sits right next to the destination.
- Route rows: walks are dotted lines, minutes only where they fit (rides, and walks of 3 min or more).
- When the recommended route is further down the list, a floating "Recommended: 08:12 – 09:30" capsule jumps to it; the list stays where it is otherwise, and the capsule hides once the route is in view.
- Above the routes and in the route detail: the network and how to buy a ticket, e.g. "Venice · ACTV – Tickets in the AVM Venezia app or at ticket machines. Validate paper tickets before boarding." with a link to fares (14 cities so far).
- Walking, cycling and driving comparisons only when they are realistic (no 3-hour walks next to a 40-minute train); each opens in Apple Maps (or the app chosen in Settings) from the row's menu or the route detail.
- History shows where a destination came from: search 🔍, map pin 📍, favourite ⭐, line or link.

### Route detail
- One overview at the top, no repeated boarding list; each ride in the steps shows where to get on and off and opens to its stops, live source, notes and the get-off alarm.
- "All information without guarantee" note under the route and in Settings → Data.

### Map
- A tapped place or stop closes with a tap on empty map, the ✕ or a swipe down; its marker goes too.
- Buses, trams and ferries are drawn at the widest zoom that shows lines (the server only sent trains there).

## 0.6.0 (build 48)

### Live trip
- The live trip sheet no longer closes when you swipe down by accident; close it with the button.
- Walks are drawn on the map again, also when the router sends no shape (a straight line instead of nothing).
- New route during a trip: alternatives are compared with your trip ("8 min later than your trip"), "Switch to this connection" takes it over, "Other connections" lists more to switch to, and "New route from here" searches right there (the old button did nothing).
- A floating button on the map switches between "Back to now" and "Trip overview".
- The live bar no longer covers buttons and the last rows of a screen.

### Fixed
- The start button explains why a trip cannot start (connection already over, or a ride does not run) instead of doing nothing.
- Long trips (e.g. a 600 km train ride) open much faster: overview maps draw thinned lines instead of thousands of points. This load on the main thread was the likely cause of the app quitting on long trips.

## 0.6.0 (build 47)

### Live data where Transitous has none
- Delays, cancellations, platforms and disruptions now also come straight from the operators: Wiener Linien (Vienna), ÖBB (all of Austria: trains, and buses/trams where the region reports them, plus construction notes), ACTV (Venice vaporetti and buses), SL (Stockholm) and TfL line status (London).
- Routes appear as before and get live times about a second later; departure boards and the live trip refresh use them too. Walks after a late ride move with it.
- Route detail shows where live times come from ("Live · ÖBB"). Settings → Data: "Live data from more operators" (on by default) with credits.

### Fixed
- "Walk from  does not run": a walk to a cancelled stop no longer marks the whole trip as cancelled; only rides count.

## 0.6.0 (build 46)

### Code review: fixes and speed
- Map links typed or pasted without the slashes ("https:www.google.com/maps/…") or without "https://" ("www.google.com/maps/…", "maps.apple.com/…") are recognised as places.
- Diagnostics log: entries are written off the main thread (an error used to read and rewrite up to 400 KB on the main thread, a small hitch of its own); date formatters are reused instead of created per screen step.
- Fare prices reuse one formatter per currency instead of building one for every route row.
- 999.6 m shows as "1.0 km", not "1000 m".

## 0.6.0 (build 45)

### Design: softer and calmer
- Plan: From and To in one soft card joined by the logo's line (ring → dot), a round swap key; Depart/Arrive as a capsule switch next to the date and time; Route options as a soft chip. No more bevelled, edgy fields.
- Inputs and switches everywhere are flat soft wells with round corners, like the Nearby cards.
- One typeface: durations no longer use monospaced digits from a different font.
- Routes list: the "Recommended" chip is solid ink and readable in dark mode; "Walk to … · 1 min" is a quiet secondary line; warnings sit closer to their icon; "Updated" is no longer hidden behind the tab bar.
- Route preview: the leave/arrive card is a calm surface card instead of a bright white slab in dark mode, each time shown once; line chain with simple chevrons; boarding steps in aligned columns (time, line, stop).
- Nearby: no empty band between a station and its first departure.
- Fixed: Build 44 did not compile (live trip walk stage).

## 0.6.0 (build 44)

### Live trip
- Closing a started trip is "Minimize" (chevron down): the trip keeps running in the live bar. Ending it is in the ••• menu, without a stray confirmation over the map.
- The ••• menu also has the map style (Standard, Muted, Satellite, …) and 3D, the same settings as the Map tab, and spoken directions.
- Ticket button: tap shows the default ticket right away (code full screen); hold to pick another ticket, make it the default, see all or add one.
- A later walk picked in the trip shows its own way from where it starts (with a start dot), not from where you stand; "Open in Maps" for it starts there too.

### Tickets
- Looking at a route or a line shows no tickets; saved and started trips do.

### Smart routing
- Your walking speed comes from Apple Health (walking speed of the last 30 days) when you allow it, else from the step counter; Settings shows the source.
- Smart routing settings are also in the route options of Plan.

## 0.6.0 (build 43)

- Lines without an operator colour (e.g. many Italian feeds) now get a clear colour per mode instead of grey, so routes are colourful everywhere.
- Settings: link to the new privacy policy (website, German and English); the outdated note about a backup server is gone.
- Shared links point to the website (`/publit-site/open/`), which works again; links from older builds are still understood.

## 0.6.0 (build 42)

### Plan and map
- Routes always in time order; the best one is marked (Recommended, Fastest, Fewest changes, Least walking) instead of re-sorted. No sort menu.
- Route bars all start at the left; the longest route fills the width.
- No map toggle and no time axis row in the routes list.
- Trip of a line: tap any stop → “From <station> to here”, “Route here”, “Route from here”.
- Station map: mode filters float over the map; loading mark in the middle.
- Fix: crash when tapping a notification.
- Transitous only (no fallback to motis-project.de servers, per Transitous policy).

## 0.6.0 (build 41)

### Plan
- Routes stay current: a departure time of now follows the clock, routes refresh live, pull down to refresh, “Updated” time below the list.
- Where to go at a glance: each route shows the stop, platform and walk to get on; the route detail lists every boarding and the exit at the top.
- Station map: the loading mark sits in the middle of the map.

## 0.6.0 (build 40)

### Smart routing
- New default sort “Recommended”: routes ranked by how long they feel (waiting and walking count more, each change costs extra time), clearly worse routes are hidden. Badges: Recommended, Fastest, Fewest changes, Least walking, with a short reason.
- Each change shows how likely it works (safe / likely / risky, in percent) and a backup connection if you miss it.
- Live trip: warning and notification when a change is at risk, with the backup.
- Settings → Smart routing: on/off, Faster ↔ Fewer changes, extra time per change, own walking speed (step counter, optional), avoid steep walks, learn from chosen trips.

## 0.6.0 (build 39)

### Google Maps in the app
- Settings → Map → Map provider: route, compare and live trip maps can be drawn with Google Maps. Uses the same Google API key as the place search (enable “Maps SDK for iOS” in the Google project). Without a key, Apple Maps stays.

## 0.6.0 (build 38)

### Map and search, your choice
- Settings → Map: map style (standard, muted, satellite) and points of interest for every map in the app, not only the station map.
- "Open in …" goes to the app you choose: Apple Maps, Google Maps or Citymapper.
- Settings → Search: place search with OpenStreetMap (Transitous) or Google. Google brings shops, restaurants and sights as in Google Maps, in the same list; stops still come from Transitous. Needs your own Google API key (Places API).

## 0.6.0 (build 37)

### Live trip
- Pulling up the panel over the map no longer jitters: it follows the finger smoothly, keeps its direction for the whole drag and settles at down, half way or up. Down and half way the whole panel drags; up, the list scrolls and the handle pulls it down again.

## 0.6.0 (build 36)

### Better routes
- Short walks first: Publit searches with a 15 and a 30 min walk to and from the stops at once and keeps a route with the longer walk only when it arrives at least 10 min earlier (Punta Sabbioni → Cannaregio now stays on the 5.1 instead of walking half an hour to save a minute).
- No detours: routes that pass the destination and ride on, or come back to where an earlier leg started, are left out.
- Times in route details stay on one line, also with AM/PM.

### Sharing a place
- A place shared from Google Maps or another app always opens Plan with routes from where you are now, leaving now. Publit waits briefly for a fresh location instead of using an old one, closes settings and other sheets, and says so when it cannot find the place.

## 0.6.0 (build 35)

### Start screens in one style
- Nearby, Plan, Tickets and Saved share one look: settings on every tab, sort and map as round chips like the mode filters, one empty state (no more cut-off titles), "Find a line" as a row in Saved.
- Warnings ("Tight change", "Long walk", service changes) look the same everywhere: the symbol in its colour, the words in ink. Critical ones get a tinted card.
- The trip under way is shown once, in the live bar, not again as "Active trip" and "Next trip".

### Bevelled inputs
- "Where to now?" and From/To are fields pressed into the card; the swap button is a raised key; Depart/Arrive is Publit's own switch instead of the system segmented control.

### Nearby stations
- Tap a station to open it. The new button next to it plans a route there from where you are, leaving now. A long press offers "Route here" and "All departures".

### Route taps and the trip
- Route rows always open. Trip lines look like Apple Maps (the part ahead strong, travelled faded) in each line's colour.
- The live trip is map-first with a panel (peek, half, full), swipeable stage cards with a big countdown, the stage details in the trip list, clear labels ("Take U6 towards …", "Get off at …"), a walk from where you are when you left the planned path, "End trip" at the top and an automatic end at the destination.
- The route preview has a small map at the top and a timeline of the legs; a card says when to leave and when you arrive.

## 0.6.0 (build 34)

### Far stops are shown, not hidden
- Nearby looks for departures within 500 m, 1.5 km and then 5 km. When the nearest stop is far (from 1.5 km), the board lists it anyway and says so above the list: "The nearest departures are 2.9 km away, about 48 min on foot." Station headers show the walking time from 400 m. Example: Cavallino-Treporti, 3 km from the Punta Sabbioni ferry, used to show an empty board.
- Route search tries walks of 30 min, 45 min and then up to 2 h to the first and from the last stop before it says "No connections". Routes found with a longer walk than usual carry a note: "These routes include a long walk: up to 40 min to or from the stop."
- With a shorter walking limit set in Route options, the message names that limit instead of a plain "No connections".
- The empty board says "No departures within 5 km" and offers the station map.

### Map: tap places, drop pins, search sights
- Apple Maps points of interest (museums, shops, beaches …) are on by default on the station map and can be tapped: the place sheet shows distance, walking time, "Route here" and "Route from here".
- A long press anywhere drops a pin with the same sheet; the address follows when Apple knows it.
- The map search combines stops and towns from Transitous with places from Apple Maps ("Museum", a shop name) around the visible map.

### Start screen type
- Weights follow the type tokens: the destination in departure rows is semibold (the station name stays the heaviest text), "now" is as large as the minute figures, "min" and the delay are lighter, "Next trip" has the weight of the other rows in its card, "All departures" is medium.

### Circle lines
- Lines that start and end at the same place (ACTV 5.1/5.2 at Lido, town buses that loop) no longer read as going the wrong way. A leg on such a line says "Towards S. Alvise · Circle line" (where you get off); a departure board says "Circle line" instead of "Towards Lido" at Lido. Piers of the same place ("Lido S.M.E. "A"" and ""B"") count as one.

### Started trip
- The stop list draws one continuous line from the first to the last stop; the rows no longer break it into pieces (it looked like a rope ladder). Travelled parts are faded.
- Walks on all route maps are a row of dots like in Apple Maps instead of thick dashes.
- The map has two new buttons: "Show whole trip" (the whole route on the same map, with start and destination; tap again to go back to the stage) and "Trip overview" (the whole route full screen).

### Places from other map apps
- Publit is in the share sheet: share a place or a dropped pin from Google Maps, Apple Maps or any app that shares a map link, pick Publit, and Publit opens with routes there from where you are ("Where to now?"). Opening the app from the extension uses a way Apple does not allow for extensions: fine for own installs, may be rejected in App Review.
- A map link pasted into the place search (Google Maps incl. short links maps.app.goo.gl, Apple Maps, OpenStreetMap, `geo:`) or plain coordinates ("45.4436, 12.3264") is shown as the place it points to. Short links are followed once; when a link only names a place, Publit searches that name.
- New link `publit://place?name=…&lat=…&lon=…`: routes there from where you are ("Where to now?").

### Apple Watch
- First watch app (watchOS 10): the nearest stops with their next departures (line, direction, minutes, live), the same 500 m / 1.5 km / 5 km steps and far-stop note as on the iPhone. It loads from Transitous on its own and installs with the iPhone app.

### Tests
- ReachTests (radii, walk steps, walking time, long-walk note from a real Cavallino → San Zaccaria answer, picked places, merged search). SharedPlaceTests (circle lines with real ACTV names; Google, Apple Maps, OSM and geo links; Google short link with name; coordinates in a Google page; `publit://place`). UI tests F18 (far stop at Cavallino), F19 (dropped pin) and F20 (pasted map link). UI test failures are repeated as GitHub annotations, so they are visible on pull requests.

## 0.6.0 (build 33)

### Back to the build 31 layout
- Build 32's screen rebuild is reverted: Nearby, Plan, the started trip, trip overview and sections, Tickets, the native tab bar and the map/button arrangement are again exactly as in build 31.
- Ink & Dot stays a styling layer only (ground, ink actions, hairlines, yellow dot), as described in docs/design/README.md. Removed the remaining shadows on ticket cards and the started live bar.

### Kept fixes from build 32
- DurationFigure's ScaledMetric has a declaration-time wrapped value (build 31 did not compile on iOS).
- Ticket field assignment uses embedded PDF text boxes on unrotated pages; raster/rotated pages still use on-device OCR.
- Settings shows version and build number.
- NativeLayoutTests cover both fixes.

## 0.6.0 (build 31)

### Reliability and clearer trips
- Refresh requests percent-encode `+` in itinerary/trip IDs; base64 IDs no longer become spaces and cause HTTP 400. Backup requests preserve the encoding.
- Calendar events carry one short `publit://trip/<id>` link to the saved trip on this device, rather than a long encoded route plus an unavailable web link.
- Walking distance uses GPS progress only for the current walk and only near its path; previewed and distant walks keep their planned length.
- The live trip bar can be pulled up, settles with a spring, and animates countdown changes. Lists and vertical scrollers reserve its measured height, including large text; a failed-refresh banner reserves space instead of covering content.
- Total and leg durations use larger tabular numbers with small localized units. Route comparison timelines show leg minutes where there is room.

### Ticket review before saving
- Shared files now go through the same review as in-app imports. Nothing is saved until Save; repeated document/page imports remain deduplicated.
- The review offers tappable text boxes on the selected PDF page or image. Zoom, tap text, correct it and assign it to a ticket field, including validity dates. Recognition stays on-device; source bytes and codes stay unchanged.

### Matte Ink & Dot
- All content loading indicators use the logo stroke and landing dot, with a static mark for Reduce Motion.
- Floating app controls use opaque matte surfaces and hairlines, not material blur. Native system bars remain platform-managed.
- Switches use a contrasting green on-state. Settings diagnostics load once per opening without animated row changes.
- Added translations in all 15 app languages and regression tests for query encoding, field mapping, date handling and walking previews. Shared-import UI tests now require review.

## 0.6.0 (build 30)

### Ink & Dot everywhere
- The design now covers every screen, not just Nearby: all lists (Plan, routes, trips, lines, stops, map sheets, tickets, settings, search) sit on the flat warm grey ground; the system blue is gone. Main actions ("Search routes", "Add ticket", …) are ink slabs, links, toggles and selected options are ink, swipe actions are ink/dark grey instead of blue, indigo and yellow, the current location is the yellow dot.
- System dialogs and share sheets follow too (accent colour in the asset catalog is ink).
- Delays on the map use the delay colour; ticket screens use the same ground as the rest of the app.

## 0.6.0 (build 29)

### Backup server when Transitous is down
- If Transitous cannot be reached or answers with a server error, Publit asks the MOTIS project's Europe server instead (same engine, same data and IDs, run separately at TU Darmstadt; live times included). Routes, departures, search, maps, sharing vehicles and saved trips keep working.
- After a failure the backup is asked first for three minutes, so not every request waits for a dead server; then Transitous is tried again. When neither server answers (usually the iPhone's own connection), nothing changes: the saved offline copies are shown as before. Settings → Data mentions the backup.

## 0.6.0 (build 28)

### Clear message where there are no timetables
- When no route is found, Publit checks whether open timetables exist around the start and the destination. Instead of a plain "No routes" it then says "No timetable data for this area yet" (or names the start or the destination) and explains that Publit uses open timetables (Transitous) and none are published there. If the check itself fails, the usual message stays.

### Docs
- docs/DATA-SOURCES.md: sharing feeds (bikes, scooters, mopeds) that are public but missing in Transitous, backup timetable APIs per country (with/without key, status), and other useful open data (entrances, elevators, occupancy, national access points).

## 0.6.0 (build 27)

### Faster route search
- Routes come back in about a second everywhere. Cycling and driving the whole way (the comparison under the routes) are now asked separately and show up as soon as they arrive: a car route through a big city took the server up to ten times as long as the transit search (Paris: 12 s instead of 1 s), and the whole list waited for it. Street routes are reused for 15 minutes; the guide's "next connection" search no longer asks for them at all.

### Live Activity ends with the trip
- After the arrival the Live Activity shows "Arrived" for three minutes and then disappears, instead of staying on the lock screen for hours.
- When the app goes to the background, nothing can update the Live Activity any more: it now ends with its last state, keeps counting down and disappears by itself five minutes after the expected arrival. Back in the app it is running again with live times. Activities of removed or finished trips go at once.

### Dark line colours stay visible
- Near-black lines (e.g. Munich S8) on dark backgrounds and white or pale yellow ones on light backgrounds: badges get a visible edge, and route lines, timeline bars, progress, stop lines and map lines are lifted just enough to stand out. All other line colours stay exactly as the operator publishes them.

### Tests and coverage
- UI tests F02, F03 and F07 fixed: rows under the comparison map and under the live trip bar are scrolled into the clear before tapping (drags start above maps, which would pan instead), and F03 picks Home in the destination search (Plan has had no quick destinations since build 14). Failing UI tests now leave a screenshot (`failed-<test>.png`) in the CI results; their failure messages (`ui-failures.txt`) follow once `.github/workflows/ci.yml` is updated from docs/ci-workflow.yml (the agent may not change workflows).
- docs/COVERAGE.md: what Transitous covers in Europe – cities without data (Athens, Malta, Minsk), partial networks (Istanbul, Kyiv, Pristina) and where live data is missing.

## 0.6.0 (build 26)

### Guide: finding your way in the city
- Platform changes: when the live data moves a departure to another platform, the guide shows "Platform changed (was 3)" at the wait stage, the live bar and the Live Activity (lock screen and Dynamic Island) show the new platform marked as changed, and a notification tells you right away ("Platform change: S8 now leaves from platform 2."). Cancellations of a followed trip are announced the same way. Notifications only come if you already allowed them.
- Exits: when a walk starts underground (U-Bahn, S-Bahn), the guide says which way to surface: "Exit towards Ludwigstraße", or the side of the station ("Exit on the north side") when no street is known.
- Compass direction: the walk shows an arrow that turns with your iPhone ("Head north-east") and, at the end, "Destination in 120 m" with the arrow for the last metres. A new button turns the map with you. Without a compass the arrow has north at the top.
- Haptics and optional spoken directions: a new stage, a turn, "get off at the next stop" and platform changes give a short vibration; spoken directions can be switched on in the guide's toolbar (they lower other audio briefly). Only while the guide is open.
- Changes: a card shows where you change: from which line, from platform to platform (or "Same platform 4"), levels, the walk and the time to spare ("Very tight change" when it gets close).
- Tickets: "Show ticket" right in the wait and ride stages when a saved ticket fits the trip.
- Missed a connection or a cancellation: the guide looks for the next connection from where you are and offers it at the top with "Switch to this connection" (one tap, the guide continues with it) or "New route from here".
- The Live Activity shows what comes next ("Then: U3 at 14:32").

## 0.6.0 (build 25)

### Map: layers, satellite and search
- The layers button opens a sheet instead of a menu. Map: Standard, Muted (paler streets, stations and lines stand out), Satellite (with names) and Satellite without names. Switches for 3D terrain and buildings (the map tilts when switched on), places of interest (shops, sights; Apple's transit icons stay off, the stations are Publit's own) and traffic. On the map: stations (new, can be hidden), lines, vehicles, bikes and scooters. Everything is kept for the next time.
- On satellite maps the map, station names and pins switch to dark, like Apple Maps; pin label outlines and vehicle arrows now follow dark mode.
- Search places and towns right on the map (field below the title): results prefer what is around the map's centre. Picking one flies there and marks it: a city or district as a whole (stations and live vehicles stay visible), a village, a stop, an address or a single place up close. Stops open their departures, places and addresses a sheet with distance, "Route here" (closes the map and plans from your position) and "Open in Apple Maps". Towns and districts leave the map free; tap the marker for the sheet.

### Fix
- Build 24 still did not compile. The real cause: the archive's "Delete archived tickets" action returned a number, which left the whole screen ambiguous for the compiler (reported at the toolbar).

## 0.6.0 (build 24)

### Navigation: a started trip guides you step by step
- "Start trip" (on the trip, or ▶ in the live bar) turns the trip screen into a guide in stages, like Moovit: walk → wait → ride → (change) → arrive. A row of stages at the top shows done, now (yellow dot) and ahead; tap one to look ahead, "Back to now" returns. The stage follows the live times and, while the screen is open, your position (at the stop early → waiting; still far from the stop → walking).
- Walk: distance and time left, the departure you are walking to (with platform, and "Walk faster to make it." when it gets tight), the next instruction ("In 35 m · Turn left onto Ludwigstraße") and the full directions with stairs and levels ("Take the stairs down (level −1)"). The router marks stairs and levels but hardly ever turns, so turns are derived from the path's shape; stairs follow the walking direction. "Open in Apple Maps" hands the walk to Apple Maps with spoken guidance. Off the path → "New route from here".
- Wait: line and direction, "Departs in 4 min", delay, platform, tight-change warnings, disruptions, stops and time to the stop to get off.
- Ride: "Get off at …", stops left and arrival with delay, "Now at …" / "Next: …", progress in the line's colour and all stops on a line with the yellow dot where you are. While the screen is open the position comes from GPS (laid onto the line, accepted within three stops of the live times), otherwise from the live stop times. Still at the stop well after departure → "Missed it?" with a new route from here.
- The map shows the stage's leg in full colour (the rest faded), you, the vehicle and the next turn, and moves to the stage.
- GPS is precise (every 5 m) only while the guide is open and the app is in front; nothing runs in the background.
- Starting a trip sets a get-off reminder for each ride when notifications are already allowed, and moves them with live delays; ending the trip removes them. Walking directions are kept with saved trips and refreshes.

### Fix
- Builds 22 and 23 did not compile ("ambiguous use of toolbar" in the ticket archive): the archive's menu is now typed toolbar content.

### Live bar
- A started trip shows like a running workout: a dark bar with a ring for the trip so far, "Live trip", what to do now, the line, and a big countdown to the next moment (leave, departure, get off). Tap opens the guide. Trips not started yet have ▶ to start them.

## 0.6.0 (build 23)

### Resource use
- Answers in memory keep their decoded form: going back to a screen, or a second screen showing the same departures, no longer decodes the same JSON again. The memory limit (24 MB) counts decoded answers at about three times their size.
- Live answers (departures, vehicles, trips; fresh for seconds) are copied to disk for offline use at most every two minutes per board instead of on every refresh. Large disk use within a session is pruned right away instead of at the next launch.
- In the background, kept answers shrink to the newest 4 MB (and map stops are dropped); on a memory warning all of them go. A smaller suspended app is less likely to be ended by iOS.
- The freeze watchdog sleeps while Publit is in the background, and the diagnostic step trail is written at most every two seconds instead of on every step.
- Live refreshes of saved trips are written once after they settle (2 s) instead of the whole trip file on every refresh; edits are still written right away, and pending refreshes when the app goes to the background.
- In Low Power Mode, or when the phone is hot, open screens (Nearby, map vehicles, Plan, trips, lines, shared routes, live bar) refresh half as often. Live Activities and reminders keep their timing.

## 0.6.0 (build 22)

### Tickets: archive
- Expired tickets stay in the list for one more day (delayed trip, late check), then move to the new archive at the end of the ticket list ("Archive", with count). The archive is sorted by month, newest first, and searchable (title, operator, stations, passenger, ticket number, notes) – e.g. for refunds or expense reports. Nothing is deleted automatically; "Delete archived tickets" removes them with their originals after a confirmation.
- Any ticket can be moved to the archive by hand (long press on the card, or the ⋯ menu of the ticket), e.g. a used-up undated ticket; "Move back to tickets" brings it back (an expired one then stays in the list). Archived tickets are no longer offered for trips.

### Tickets: better recognition
- Operators: the issuer in a UIC rail barcode wins, otherwise the operator named nearest the top (partners and sales agents further down no longer win). 30 more operators and transport associations (Italo, Trenord, Eurostar, iryo, PKP Intercity, MÁV, ZSSK, SŽ, DSB, SJ, Leo Express, BLS, ZVV, PostAuto, RATP, VOR, OÖVV, VVT, Salzburg Verkehr, Verbund Linie, Graz Linien, Linz AG, Wiener Lokalbahnen, HVV, VBB, MVG, RMV, VRR, VVS, KVB, VGN, DPP).
- Products: Standard-Ticket, Einfach-Raus-Ticket, Quer-durchs-Land, Bayern-Ticket, Niedersachsenticket, Semesterticket, Jobticket, Kurzstrecke, Streifenkarte, (Super)Sparbillett, GA, Navigo, Travelcard, Frecciarossa; BahnCard/Vorteilscard/Halbtax only when nothing else matches. Ticket types in more languages (Dutch, Spanish, Portuguese, Polish, Czech, Swedish, Hungarian, Turkish).
- Route: timetable rows as on DB/ÖBB tickets ("Berlin Hbf 14.10. ab 08:30 … München Hbf an 12:31": first departure to last arrival), "A → B → C" (B as via), "von … nach … über …", French/Italian/Dutch/Swedish "de … à …", "da … a …", "van … naar …", "från … till …", more labels (Abfahrtsbahnhof, Zielbahnhof, Einstieg, Origen/Destino, Vertrek/Aankomst …). New "Via" field in the editor and on the card.
- Validity: shared-month ranges ("14.–20.10.2025", "28.12.–03.01.2026"), dd/mm/yy, dd-mm-yyyy, "Oct 14, 2025", "14th October 2025", "14 de octubre de 2025", month names in 12 languages, French times ("08h12"); a length printed with the start ("Gültig 90 Minuten", "24-Stunden-Karte", "7 Tage gültig ab …") sets the end; return tickets cover outbound to return day; validated/activated times count as start; more purchase-date words are ignored.
- Passenger: more labels (Passager, Nome, Naam, Pasażer, Cestující …), traveller counts ("2 Erwachsene", "1 Adulto"; not "bis zu 5 Personen") and reductions (BahnCard 25/50/100, BC 50, Vorteilscard, Halbtax, Carte Avantage, Railcards) are added, e.g. "2 Erwachsene · BC 50"; advertising lines are skipped.
- Class: "Klasse: 2", "KL. 1", "2e klas", "1. třída", "Klasa 2", "Second/Standard Class", "première classe" ….
- Price: totals before other prices ("Gesamtbetrag" before "Fahrpreis"), tax lines ("MwSt 19 %") ignored, "2 x 19,90 € = 39,80 €" gives the result, thousands separators ("CHF 1'250.00"), "Fr. 12.80", "19,– €", more currencies.
- Ticket numbers: many more labels (Bestellnummer, Vorgangsnummer, Référence du dossier, Codice prenotazione, Localizador, Boekingsnummer, Numer biletu, Číslo dokladu, Bokningsnummer …).
- Patterns are compiled once, so reading a page is much faster.

## 0.6.0 (build 21)

### Diagnostics
- The diagnostics file now records more than freezes: crashes and hangs reported by iOS (MetricKit, delivered at the next launch, with the stack of the thread that crashed), unexpected exits (the app ended while it was open – crash, watchdog or out of memory), memory warnings, and failed requests (network error code, HTTP status, or the field that could not be read in an answer). The same error within 5 minutes is noted only once.
- Each entry has a header with kind, time, version and build, device and iOS version, then the last 40 steps (screens, taps, requests with status and duration).
- Settings → Diagnostics shows the counts, "Share diagnostics" (one text file with device, language, time zone, memory, power and thermal state, the current steps and all entries), "Report a problem" (opens a new GitHub issue with version, device and counts filled in) and "Delete diagnostics".
- Still no places, stops or tickets in the log; nothing leaves the device unless shared.

## 0.6.0 (build 20)

### Design "Ink & Dot", first screen: Nearby
- New design language (docs/design: principles, tokens, clickable prototype): flat opaque cards on a warm grey ground, glass only for floating controls (tab bar, live trip bar), ink instead of a brand colour, the logo's yellow dot only for "you" and "live".
- Nearby: each station heads its own card (bold name, distance; the nearest stop has the yellow dot) instead of a grey header above it; cards on the new ground; buttons and links in ink.
- Departure boards (Nearby and a station's departures): the minutes are the big figure ("4 min", orange when late), clock time, delay and Live/Timetable small underneath; a cancelled departure shows its time struck through in red. Rows are centred vertically.
- Mode chips everywhere: the selected chip is ink (black, white in dark mode) instead of blue.
- Live trip bar: progress drawn as the logo's stroke with the yellow dot at the current position; hairline border unless late or cancelled; corner radius 22 like the cards.
- Other screens are unchanged for now. Not yet seen on a device.

## 0.6.0 (build 19)

### Sharing
- Shared links now carry the route itself instead of this phone's saved-trip ID, so they work for anyone with Publit and on any device. The route (Transitous itinerary ID, compressed), start, destination and departure are in the link; the receiving iPhone fetches it again from Transitous with live times.
- "Share arrival" (before arrival) sends the arrival text plus that link; after the trip the button is "Share trip". Departure boards have "Share departures".
- Links are https (`https://elija-7580.github.io/Publit-/open/#…`), so messengers make them tappable. The small page (`docs/open/index.html`) shows the route or stop, opens Publit, or offers Apple Maps / Google Maps for people without Publit. The part after `#` stays in the browser. Needs GitHub Pages: Settings → Pages → Deploy from a branch → `main` / `/docs`.
- Opening a route link: if it is one of your saved trips, that trip opens; otherwise the route with live status (refreshed every 90 s) and "Save trip". If Transitous no longer knows the route, "Search this route" fills Plan with the same places and time.
- Calendar entries link to the route too (URL field `publit://route?…`, notes with the web link), so they also open on another device or after the trip was deleted.
- Not yet confirmed on a device. The link includes the exact start point (e.g. home), as any shared route does.

## 0.6.0 (build 18)

- Trip tickets: several tickets for one trip are all shown, oldest first. A ticket added from a trip now always belongs to that trip; before, only tickets recognised as a single ticket were linked, so one recognised (or changed on the check screen) as a day pass, return ticket or other could drop out of the trip. The ticket section on the trip lists all tickets instead of the first three.
- Tickets added in the wallet without a trip now also show on a trip when their dates cover its departure, like passes. Not yet confirmed on a device.

## 0.6.0 (build 17)

- Live trip bar: a trip that is under way now shows as a bar at the bottom of every tab, above the tab bar. It appears for a trip started with "Remind me to leave", otherwise for a saved trip from 30 minutes before departure until 5 minutes after arrival.
- The bar shows the line of the current or next vehicle (or walking/arrival), the status ("Leave in 4 min", "Change at …", "Arrived"), the delay and a progress line. A tap opens the trip; the x hides the bar for that trip. While visible it updates the times every 90 seconds.
- Not yet confirmed on a device.

## 0.6.0 (build 16)

- Freeze log from build 15: no more freezes on the trip screen. Two short ones remain: 3.2 s when opening "Where to now?" (the same SwiftUI loop asking itself for the next update), and text layout while the app went to the background.
- "Recently searched" showed its time with `Text(date, style: .relative)`, which redraws itself every second. It now shows the time to the minute from the shared minute clock ("5 minutes ago", "now"). Likely cause of the 3.2 s, not confirmed on a device.

## 0.6.0 (build 15)

- Station map: the mode filter was sometimes not drawn (an empty strip under the bar) while its chips still took taps (screenshot from build 14). It was a horizontally scrolling row; on the map it is now one fixed row of symbols (All, Train, S-Bahn, Metro, Tram, Bus, Ferry) without scrolling, on a plain background. VoiceOver reads the mode names. Not yet confirmed on a device.
- Plan: the symbol legend (walk, change, …) under the routes is gone; the start and end time of the time axis stay.

## 0.6.0 (build 14)

### Plan
- No "Quick" section. Choosing From or To lists Home and Work first, then the current location, other saved places and recent places.
- The swap button sits between From and To on the right, not in the navigation bar.
- "To the first stop" is no longer on the Plan screen (it is in Route options, also reachable from Settings); Route options is one small line.
- Routes load after "Search routes" once both ends are set. After that, changing places, time or options searches again by itself; clearing the destination starts over. A recent search or "Plan again" searches at once.

### Station map: stations and vehicles missing at times
- An area counted as loaded as soon as its stations were downloaded, before their pins were made. If that was cut off (map closed, app in the background), the area stayed empty until the map was moved far enough. It now counts only once the pins are there.
- A failed station download is tried again after 5 s (before: only when the map moved), with a short note.
- After returning to the map, the live layer (lines and vehicles) loads again at once instead of after up to 30 s.
- The first map position is used even if MapKit reports no region change for it.

## 0.6.0 (build 13)

- Build 12 fixed the freeze on the trip screen (confirmed on the device).
- Station map: the mode chips (Train, Bus, …) have their own space below the navigation bar instead of floating over the map. They could end up hidden, and then an active filter hid stations and vehicles without showing why.
- Stops have "Route here" and "Route from here": both open the Plan tab with the stop as destination or start (the other end stays). From the station map, the map closes so Plan is visible.
- Plan is for planning only: From/To, time, options, Home/Work and recent searches. Saved trips moved to Saved: upcoming trips right below Home and Work, past trips on their own screen ("Plan again" switches to Plan).

## 0.6.0 (build 12)

### Freeze on the trip screen (freeze log from build 11)
- The call stacks show no app code: the main thread is inside SwiftUI's drawing, and while drawing SwiftUI asks itself for the next update (`requestUpdate(after:)`) again and again, until about 15 s have passed: the period of the trip screen's timeline. After the trip has loaded it repeats for another ~15 s.
- All timelines (`TimelineView`) are replaced by plain clocks: departure countdowns read one shared minute clock, the trip and map-vehicle screens keep their own time and update it every 15 s, the route status every 30 s, the line map every 5 s. Nothing else changes on screen. Likely cause, not confirmed on a device.
- The fixed timeline start from build 10 is removed.

## 0.6.0 (build 11)

### Better freeze log
- The log from build 9/10 shows the freeze starting as soon as a trip opens, before its data has loaded (7.5 s), then about 15 s more after loading. It had no build number, so it is unclear which build was running.
- Each freeze entry now has the build number and device model, and the main thread's call stack (function names from the app and iOS) at 2, 5 and 8 s. That shows where the app is stuck. No stack is taken while Xcode's debugger is attached (it would stop on the signal used).

## 0.6.0 (build 10)

### Freeze on the trip screen (freeze log from build 9)
- Still about 15 s without response after tapping a departure in Nearby, even for a short trip (13 stops, 102 map points), and already about 2 s while the trip screen opens, before the map is shown. So neither the map's size nor the list refresh explains it.
- What the trip and route screens share is "Show ticket" in the navigation bar: an item that is empty when there is no ticket, with its ticket sheets inside the bar. It is now added only when there is a ticket, and the sheets hang on the screen. Likely cause, not confirmed on a device.
- Periodic timelines (trip, route, line, map vehicle) use a fixed start instead of restarting their schedule on every redraw.

## 0.6.0 (build 9)

### Freeze when opening a trip from Nearby (freeze log from build 8)
- The log showed a 14.6 s freeze one second after opening a trip from the Nearby board, right after returning to the app. Likely cause: the board first shows the last saved departures, then the fresh ones arrive with new live times. A departure's list ID contained its live time, so a new delay made it a different row, and the trip opened from that row was closed while it was still open. Not yet confirmed on the device.
- Departure IDs now use the timetable time; repeated departures in a response appear once.
- Trips open from the Nearby board by value, so they stay open when the board refreshes or the departure leaves it.
- Trip screen: stops, alerts and the map shape are worked out once per load. The map is redrawn only when the route or the vehicle moves, and has no title labels.
- Alerts with the same priority and title keep a fixed order (before, the order could change on every redraw).
- Freeze log also notes when Nearby and a trip have loaded (counts only).

## 0.6.0 (build 8)

### Freezes (reported as "scene-update" hangs on 0.1.0 and 0.6.0 build 7)
- Both device reports show the main thread busy laying out views for more than 10 s, the second while a back swipe started. The reports contain no app code, so the screen is not known yet; the changes below remove likely causes and are not confirmed on a device.
- Route actions: the button grid is no longer a `LazyVGrid` inside a list row; a fixed two-column layout measures each button once.
- Route summary and connection legend choose their layout by text size instead of `ViewThatFits`, so a row cannot switch height between layout passes. The line chain places badges exactly as it measured them.
- "Add ticket" sheet on the route screen is attached once instead of to every ticket row.
- A trip unsaved on the route screen is deleted shortly after the back animation, not during it. Closing a screen with nothing to delete no longer redraws other screens.
- New: Settings → Diagnostics. If the app does not respond for 2 s or more, the time and the screens opened just before are written to a local file that can be shared. Only fixed screen names and times; nothing leaves the device unless shared.

## 0.6.0 (build 7)

### Fixes from device testing (need confirmation on the device)
- Paper-ticket scan: add the missing camera usage description (`NSCameraUsageDescription`, 15 languages); without it iOS stops an app that opens the camera.
- Ticket import: a ticket appears only after its document and metadata are written; write errors are reported, and a failed save leaves no ticket or orphan document behind. Photo/file pickers no longer cancel the running import. No automatic logo lookup while saving.
- Live data: malformed route shapes, invalid coordinates, non-finite distances and extreme delays are rejected; MapKit only gets valid coordinates. The reported live-data crash had no crash log, so its cause is not confirmed.
- Widget: stop search asks for stops only and skips entries without a valid ID or coordinate.

### Loading
- Nearby: one load per location/mode change instead of competing loads, smaller first request, last board shown first, small GPS movements reuse the board.
- Map: panning and zooming no longer cancel loading; stations, vehicles and rentals load separately and stay visible. Loaded areas are reused; stop grouping runs off the main thread. A failed live layer shows a note and retries after 10 s.
- Lines open with the departures already shown; Plan does not repeat the same search within 45 s.
- No timings measured on a device for this build; server response time is outside the app.

### Navigation and layout
- Lines tab removed: saved lines and stops are in Saved, with "Find a line". Plan shows the next saved trips.
- Route actions: full-width divider under Start trip, even two-column grid with wrapping labels (one column with large text).
- Connections: legend and "How to read connections" explain the timeline bars (later departures start farther right; coloured = ride, grey = walk, dotted = wait). Timelines can be turned off in Settings.
- Saved trips: tapping "Saved" on an open trip unsaves it, but the trip stays on the device until that screen closes, so it can be saved again. Opening a stop or ticket from the trip does not count as closing; after a relaunch the trip is still saved.
- Settings: travel preferences (route options, timelines, map layers).
- Map: larger labels; bike and scooter pins show type, availability and provider and open details. Walking lines use crisp dashes.
- Launch animation: only the moving icon, no spinner underneath.

### Getting to the first stop
- Plan: choose Walk, Bike (Bike & Ride) or Car (Park & Ride) to the first stop. Walking variants stay in the list for comparison. Shared bikes/scooters stay in Route options. Park & Ride is slow on the Transitous server (about 20–25 s in tests) and uses a 45 s timeout.

## 0.5.1 (build 6)

### Shared tickets
- Register PDF/image Open In / Copy to Publit handlers. When iOS hands Publit a local document, recognize it locally and auto-save recognizable tickets with their unchanged source. Uncertain documents go to review; a unique ticket page is selected automatically from PDFs up to 12 pages, otherwise the user chooses. Exact repeated document/page imports do not create duplicates.
- Automatic validity uses labelled date contexts only, not arbitrary dates. Unknown validity stays unknown; recognition does not verify authenticity. Reversed dates require correction rather than silently swapping them.
- Simulator fixtures and F16 cover real PDF/image recognition and multi-page/review paths. Source-app share-sheet visibility still needs device testing; this is a document handler, not a Share Extension.

### Performance review
- Periodic departures, routes and vehicles pause in background/hidden screens; Nearby polls movement every five seconds after its first fix instead of every half-second.
- Fix shared-request cancellation: each cancelled waiter leaves immediately; the last waiter cancels the download. A stale completion cannot remove a newer flight.
- Skip redundant OCR when a PDF already has embedded text; analyze pages sequentially; bound file reads at 25 MiB and PDF auto-analysis at 12 pages. Page-choice thumbnails release when offscreen.
- Do not retain responses larger than the entire 24 MiB memory cache. Updating an existing entry no longer evicts half the cache. Operator-image cache has explicit count/cost limits.
- Fix UI checks affected by the fifth tab (German Saved) and ensure the route sort control is scrolled into view before tapping.


## 0.5.0 (build 5)

### New
- Tickets tab: add a ticket from a PDF, photo, screenshot or paper scan. Publit reads it on the iPhone (nothing is uploaded), you check the details, and the code is ready for the gate at full brightness. Day, weekly and annual passes show up on every trip while they are valid; single tickets can belong to a trip ("Add ticket for this trip", "Show ticket" on route and trip screens, Live Activity button).
- Operator logos on tickets: suggested for known operators from Wikimedia Commons (via Wikidata), or chosen from several suggestions, from Photos, or none. Only the operator name is sent.
- Apple Wallet (optional, needs a Pass Type ID and the signing service): passes carry the operator logo and icon.
- Codes stay as issued: QR, Aztec, PDF417 and Data Matrix are redrawn from the scanned symbol (same version, error correction and binary content), Code 128 from its content; EAN, UPC, ITF, Code 39/93 and Codabar are shown cut out of the original with their quiet zone. Redrawn codes use whole screen pixels per module, without smoothing.
- Bus and tram stops on either side of the road are separate when you zoom in and on Nearby, each with its directions ("→ Moosach · Pasing"); departures and walking directions go to exactly that stop.
- Stop screen: "Walk there" with the walking time to that stop (opens Apple Maps on foot) and a labelled "Route here".
- Short launch animation while location and the first departures load underneath (skipped with Reduce Motion).

### Faster and more reliable
- Station pins stay where they are while zooming and panning: each station sits on its main platform instead of the average of whatever is loaded, and the area loaded is slightly larger than the screen. Station names hide instead of overlapping, and drop the city ("Karolinenplatz", not "München, Karolinenplatz").
- Identical requests that overlap share one download; a dropped connection or a busy server (502–504) is retried once.
- Live Activity: refreshed every 10 min when the trip is more than an hour away, every 3 min within the hour, every minute shortly before leaving and near the end of a ride, every 2 min on long rides. Unchanged content is not sent to the lock screen, the headline no longer holds a minute count that goes stale, and live refreshes skip the fare data.
- GPS stops while Publit is in the background. No second response cache in memory or on disk.

### CI
- `docs/ci-workflow.yml`: faster workflow (cancels outdated runs, skips doc-only commits, boots the simulator during the build, UI tests on demand with `[ui]` or `[ui F14 F15]` in the commit message and nightly). It replaces `.github/workflows/ci.yml` once copied there (see `docs/ci.md`).

## 0.4.0 (build 4)

### New
- Lines tab: the lines around you and your saved lines, searchable by line number ("U6", "bus 52") or destination, and stations by name. Filter by mode.
- Line screen: the route on a map with the vehicles on it now (estimated from live departure times), both directions, alerts, every stop with minutes from the start. Tap a stop for its timetable for any day, by hour.
- Station map: line routes in their colours and live vehicles moving along them, tap a vehicle for its trip and next stops. Shared bikes, e-scooters and their stations as a layer. Layers can be switched on and off; modes filter lines and vehicles too.
- Shared bikes and e-scooters in route planning (Route options, off by default): routes can start or end on a rented vehicle, with a link to the provider's app.
- Notifications for disruptions on saved lines: alerts and cancelled departures, checked on opening and in the background (Settings → Notifications).
- Sort routes by departure, fastest, fewest changes or least walking.
- Share arrival: send your live arrival time from a route or trip; when a followed trip runs late, Publit offers to send the new time.

### Faster
- The station map uses MapKit directly: line routes are grouped by colour into few overlays, vehicles glide between positions instead of being redrawn, and pins cluster.
- Map data loads only for the visible area and only while the map is on screen; lines and vehicles appear from street level, rentals when zoomed in further. Answers are decoded and simplified off the main thread and cached briefly.
- Line search uses one request for all departures nearby (cached 30 min); timetables for a day are cached for hours.

### Not included
- Vehicle occupancy: Transitous publishes no occupancy data, so Publit cannot show how full a vehicle is.

## 0.3.0 (build 3)

### New
- Filter by mode: chips on Nearby (kept between launches) and at every station: All, Train, S-Bahn, Metro, Tram, Bus, Ferry, Other. Only modes that run there are offered.
- Lines at a station: every line with its next departures per direction; tap for the line, swipe to save it.
- Route options for Plan and "Where to now?": transport modes, number of changes, walk to and from stops (5–30 min), step-free (wheelchair). The active filters are shown under the button.
- Walking, cycling and driving the whole way, next to the routes ("Other ways"), with the difference to the fastest public transport route. Driving times are without traffic and parking. Can be switched off in Route options.
- Search scopes: All, Stops, Addresses, Places.

## 0.2.0 (build 2)

First update after 0.1. Install it on top of 0.1: saved places, trips and history stay.

### New
- Nearby: live departures grouped by station, alerts, rail replacement buses, "Where to now?" with Home and Work, the next saved trip.
- Plan: trips for later (depart at / arrive by), more connections, walking when it is about as fast, routes from and to the current location.
- Route screen: summary and actions first (start trip, save, calendar, leave reminder), steps, map, fares.
- Saved trips with live status, a calendar entry that links back, a leave reminder and a Live Activity on the lock screen.
- Trip screen: every stop of a vehicle with live times and an estimated position. Save a line at a stop.
- Station map, departures widget, Siri and Shortcuts ("Take me home"), offline copies of the last answers.
- 15 languages.

### Faster
- Nearby shows the last board at once and no longer restarts while GPS settles.
- Times in server answers are read several times faster; route answers with thousands of times decode sooner.
- Offline copies are written to disk in the background, after the answer is already on screen.
- Screens no longer redraw on every location fix; departure countdowns redraw together once a minute.
- Station search reuses cached answers around the same place (search bias rounded to about 1 km).

### Fixed
- A pending leave reminder now moves when live times shift the departure (delay or earlier train).
- Station map: a station split by name no longer gives two pins with the same ID (wrong sheet on tap).
- Switching a trip's reminder on or off always redraws the saved-trip rows.

### Privacy
- Coordinates in requests are rounded to about 1 m, search bias to about 1 km.

### Not in this version
- Tickets as passes are built (`Sources/Tickets`) but not switched on. See [docs/tickets.md](docs/tickets.md).

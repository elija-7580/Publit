# Publit clean-up: what can go, what belongs on the servers (09.12.2026)

A read of the Android and iOS sources after the merge. Nothing here has been removed yet, except
"Open directions in" on Android. Each item needs the owner's yes. A = Android, I = iOS.

## Remove (ranked by how much it simplifies)

| # | What | Where | Why |
|---|---|---|---|
| 1 | "Open directions in" / "Open in …" (Apple Maps, Google Maps, Citymapper) | I: `Util/DirectionsApp.swift`, `SettingsView`, `ItineraryDetailView`, `RouteOptionsView`, `LiveTripView`, `WalkThereRow` (also asks Apple for walking times) | **Removed on Android 09.12.** Still on iOS. |
| 2 | Reading tickets on the phone (OCR, 600–800-line text parser with a table of operators) | A: `tickets/TicketTextParser.kt`, `TicketRecognizer.kt`, `TicketVision.kt`, 12 MB `assets/tessdata/`. I: `Tickets/TicketTextParser.swift`, `TicketRecognizer.swift`, `TicketFieldMapper*` | Sherlane already reads tickets (AI import). Two ways to add a ticket. |
| 3 | Own timetables (download any GTFS URL, parse on the phone) | I only: `OwnTimetablesView`, `OwnTimetableStore`, `GTFSImport`, `GTFSCSV`, `ZipReader` | Calls arbitrary servers; routing doesn't use it; iOS only. |
| 4 | Old ticket screens behind `Features.tickets = false` | I: `TicketsView.swift`, `TicketStore`, `ShowTicketIntent`, settings rows | Compiled, never shown. |
| 5 | Links to third-party ticket shops (97 shops, 71 regions with boxes, bahn.de search, empty partner links) | A: `data/TicketLinks.kt` (+ dead `FlixCities`). I: `TicketLinks.swift`, `TicketShopDirectory.swift`, `TransitRegions.swift`, `ShopSearch.swift` | Buying is the Sherlane shop now. |
| 6 | Fare estimate from MOTIS (never shown: TransitGraph sends no fare transfers) | A: `data/Fares.kt`. I: `Models/Fares.swift`, `FareSection.swift` | Dead code. |
| 7 | Transitous/MOTIS leftovers | I: `transitousURL`, `backupServer`, `ServerFailover`, `RequestCoalescer`; A: `assets/coverage.txt`; both: one-time Transitous migrations | Dead once the rollout is done. |
| 8 | Release story (≈3,500 lines of hand-drawn demos) | A: `ReleaseStoryScreen`, `ReleaseStoryDemos`, `ReleaseStory`. I: `ReleaseStoryView`, `ReleaseStoryDemos` | Splash, onboarding, tour, What's new and story: five intro surfaces. A plain What's-new list does the job. |
| 9 | Wallet pass updates from issuers' servers | I: `WalletPassRefresher` (on); A: `WalletPassUpdates` (already off) | Calls third-party servers (breaks "two APIs only" on iOS). |
| 10 | Apple place search and walking times | I: `PlaceSearchModel`, `AppleSearch`, `CLGeocoder`, `MKDirections` | TransitGraph has search; Android already uses only that. |
| 11 | Dead views and composables | I: `LinesView`, `SavedConnectionRow`, `AttributionFooter`, `BoardingSteps`, `FirstMilePicker`, `LineDeparturesView`, `MapCompassView`, `NextChangeCard`, `UserHeadingView`, `WideMapScreen`, `SherlaneUsualRoutesView`, … A: `SavedScreen.kt` (`KeyRow`, `moveActions`, `PlaceText`, `LineDeparturesScreen`), `TripStatus.LiveRefresh` | Nothing uses them. |
| 12 | Map hand-offs for pages that no longer exist (`compare`, `offlineboard`, `gtapp://`) | A: `OurMapHandoffParser.kt`. I: `OurMapHandoffs.swift` | Left from the MAUI app. |
| 13 | Several "report a problem" paths (email, GitHub twice, Sherlane feedback) and iCloud sync beside account sync | I: `SettingsView`, `ICloudSync`, `CloudSync` | One feedback path (Sherlane), one sync (the account). |
| 14 | Owner's call — big extras: plan in sections, build your own route, "anywhere within N km", day overview, lost time, "I'm on board", automatic ride detection (iOS), learned walking pace, CarPlay, train-part/exit advice (its data is gone) | both | Each is hundreds to thousands of lines for a niche use. |

## Move to the servers (each is an API change: needs the owner's yes first)

| # | What the app computes today | API | Effort |
|---|---|---|---|
| 1 | Price summary (complete? as-of date?). **Android and iOS already disagree**: iOS takes the earliest as-of date, Android the latest. | Sherlane `fares/price` returns `isComplete`, `asOf`, `unknownCount` | S |
| 2 | "My own ticket covers this ride" (Deutschlandticket, Klimaticket): parses Transitous stop ids TransitGraph no longer sends, so likely broken | Sherlane fares | M |
| 3 | Route ranking, badges, "recommended", learned weights (`SmartRouting`) | TransitGraph `plan` | L |
| 4 | Old-router workarounds (`LateTrains`, `LongerWait`, `CatchEarlier`) | TransitGraph routing (probably just delete) | M |
| 5 | Grouping stops into stations, platforms, lines per station | TransitGraph (stations are already merged there) | M |
| 6 | Line labels, train numbers, colours and text colour, contrast | TransitGraph answers | S–M |
| 7 | Live status: delay/stale state, change at risk, disruption fingerprints | TransitGraph realtime | M–L |
| 8 | Tracking rules (fixed ride, 15-min missed, 2-h stop) | Sherlane/TransitGraph journeys | S |
| 9 | Search bias and ranking | TransitGraph search | S–M |
| 10 | The MOTIS-shaped model adapter (`TransitGraphMapping`, 467 + 663 lines) | Answer in the app's shape, or simplify the models | L |

## Found on the servers while testing (not changed: needs the owner's yes)

- **Zagreb trams have no departures and no lines.** `stations/7134` (Frankopanska, tram) answers `routes: []` and `departures: []`
  at 08:20 on a weekday, and the same for the stops around Jelačić Square. So Home says "No departures soon" and Nearby
  "No stops within 500 m". The ZET timetable looks unlinked from its stations (feed version, reconciliation or agency decision).
- `stations/{id}/notices` lists one notice twice (its title alone, then with its text). The app now merges them.

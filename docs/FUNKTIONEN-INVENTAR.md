# Funktions-Inventar (automatisch erzeugt)

> Nicht von Hand bearbeiten. Erzeugt von `scripts/feature_inventory.py` (CI: `features-doc.yml`).
> Die ausführliche Beschreibung steht in [FUNKTIONEN.md](FUNKTIONEN.md).

**375 Views, 11 App Intents, 5 Widgets in 140 Dateien.**

## `Sources/Account/AccountViews.swift`
- Views: `AccountSettingsRow`, `BetaBadge`, `AccountBetaNotice`, `AccountView`, `SignInForm`, `SignInSheet`, `AccountSyncSection`, `AccountTicketsSection`, `AccountTicketLink`, `AccountTicketRow`, `AccountTicketView`, `AccountTicketsCard`, `PublitTicketBuySection`, `BuyTicketSheet`
- Sichtbare Texte: Publit account · Signed in · tickets, saved routes · Sign in (optional) · Beta · The Publit account is still in beta: signing in may not work yet. Everything else in Publit works without an account. · Manage on publit.eu · Sign out · Delete account · Sign out on this iPhone? · Your tickets stay in your account and come back when you sign in again. · Delete account? · Password · Delete · Cancel · Sign in on publit.eu · Create account · Sign in · Tickets you buy are kept in your Publit account, so they are safe and also on publit.eu. · Keep saved places and routes in my account · See them on publit.eu · Last synced %@ · Saved places and routes · Your other phones with the same account get them too. · No valid ticket right now. You buy tickets at a connection in the route planner. · My Publit tickets · Past tickets · Refunded, no longer valid · Valid for · Ticket number · Price · Print, Wallet or pass on: on publit.eu · Ticket · Show on this iPhone · Ticket code · Live code, renewed every 10 seconds · Buy ticket · %@ · Buy ticket · Tickets from Publit · Bought. The ticket is in your account and on the Tickets tab. · Tickets · Travellers: %d · Full name · Year of birth · Personal ticket · The name is printed on the ticket and checked against an ID. · Pay %@ · Sign in to buy · You pay on Stripe's secure page (card, Apple Pay). The ticket is bound to this iPhone and shows a live code. · Done

## `Sources/Account/RideBetaView.swift`
- Views: `RideBetaEntry`, `RideBetaSheet`
- Sichtbare Texte: Buy tickets in Publit · Tickets for this ride · Departure · Single ticket · Your tickets are in the Tickets tab. · Sign in to buy · Try again · Ticket · Buy ticket · Done · No ticket for this trip · Tickets cannot be bought right now. Please try again later.

## `Sources/App/DesignSamples.swift`
- Views: `DesignSampleView`

## `Sources/App/PresentationSampleView.swift`
- Views: `PresentationSampleView`
- Sichtbare Texte: Departures · Alerts · Steps · Route · Trip · Active trip · Done

## `Sources/App/PublitApp.swift`
- Views: `RootView`, `AdaptiveTabs`
- Sichtbare Texte: Nearby · Plan · Tickets · Saved · Done · Minimize · Choose a ticket · Choose a trip or place

## `Sources/Intents/PublitIntents.swift`
- Views: `DeparturesSnippet`, `StopsNearbySnippet`
- App Intents: `NextDeparturesIntent`, `StopsNearbyIntent`, `DeparturesNearbyIntent`, `GoHomeIntent`, `GoToWorkIntent`, `GoToPlaceIntent`, `ShowTicketIntent`
- Sichtbare Texte: Offline. Times from the downloaded timetable (%@), without delays. · Offline. Showing data from %@. · No departures from %@ in the next hour. · %@ to %@ · %@ is cancelled · %@ now · %@ in %lld min · At %@: %@. · Nearest stop: %@, %@ away. · No stops within %@.

## `Sources/Shared/DirectionLabel.swift`
- Views: `DirectionLabel`
- Sichtbare Texte: Towards · Circle line · Direction unavailable

## `Sources/Shared/OpenShortcutIntent.swift`
- App Intents: `OpenShortcutIntent`

## `Sources/Shop/CheckoutView.swift`
- Views: `CheckoutView`, `TicketShopSection`
- Sichtbare Texte: Buy tickets · Close · Checking prices … · Your journey · Publit cannot sell every part of this route yet. Buy the rest from the operator. · Adults: %@ · First name · Last name · E-mail · Ticket holder · I accept the conditions of carriage and the ticket conditions of the sellers. · Total · Pay %@ · You pay on a secure payment page (card, Apple Pay and more). You are only charged for tickets that are booked. · Try again · Not in Publit · Your tickets are in the Tickets tab. · No ticket could be booked. You were not charged. · Some parts could not be booked. You were only charged for the booked tickets. · A ticket is not ready yet. The seller also sends it by e-mail. · Done · Buy tickets in Publit

## `Sources/Tickets/PassSamples.swift`
- Views: `PassSampleView`

## `Sources/Tickets/Views/AddToWalletButton.swift`
- Views: `AddToWalletButton`
- Sichtbare Texte: The Wallet pass could not be created.

## `Sources/Tickets/Views/LogoPickerView.swift`
- Views: `LogoPickerView`
- Sichtbare Texte: Operator · Search · No logo found. Try another name or choose an image. · Suggestions · Choose image · No logo · Logo · Cancel · Website icon

## `Sources/Tickets/Views/PassArchiveView.swift`
- Views: `PassArchiveView`
- Sichtbare Texte: No archived tickets · No matches. · Expired tickets move here a day after they end. They stay on this iPhone until you delete them. · Archive · Delete all archived tickets? · Delete archived tickets · Their copies and originals are removed from this iPhone. · More

## `Sources/Tickets/Views/PassCardView.swift`
- Views: `PassCardView`, `ValidityBadge`, `BarcodeView`
- Sichtbare Texte: From · Type · Via · Valid from · Valid until · Passenger · Class · Price · Shows the code full screen. · %@ code · No code found. Show the original instead. · No code · Valid now · From %@ · Expired

## `Sources/Tickets/Views/PassDetailView.swift`
- Views: `PassDetailView`, `FullScreenCodeView`
- Sichtbare Texte: Ticket deleted · Expired on %@ · Updated %@ · Updates automatically · Show original · Plan around this ticket · Notes · Edit · Delete · More · Ticket image unavailable · Original ticket · Done · Delete this ticket? · Delete ticket · The copy and its original are removed from this iPhone. · %@ code

## `Sources/Tickets/Views/PassEditorView.swift`
- Views: `PassEditorView`
- Sichtbare Texte: Preview: %@ · Read on your iPhone. Check every detail before you save. · Assign fields on the ticket · Ticket · Title · Operator · Type · Route · From · Via · Validity · Valid from · Valid until · Details · Passenger · Class · None · Class %@ · Price · Ticket number · Look · Symbol · Notes · Check ticket · Edit ticket · Cancel · Save · Ticket could not be saved · Logo · Remove logo · Operator logo · Suggested from Wikimedia Commons. Choose another if it is not the right one. · Code · No code · Remove code · Use the %@ code · No code found on this page. Publit shows the original instead. · This code is shown exactly as on the original ticket. · Apple Wallet cannot show %@ codes. Publit can. · Only codes that stay the same work here. Codes that change every few seconds only work in the operator's app. · From ticket · The end date must not be before the start date. · Ticket already saved

## `Sources/Tickets/Views/PassImportView.swift`
- Views: `PassImportView`, `PagePicker`, `PDFPageChoice`
- Sichtbare Texte: Reading ticket… · This file could not be read. · Try another file · Cancel · The photo could not be loaded. · Photo or screenshot · PDF, image or Wallet pass · Scan a paper ticket · Add ticket · Which page is the ticket? · Choose page · Page %lld

## `Sources/Tickets/Views/PassWalletView.swift`
- Views: `PassWalletView`, `PassCards`, `PassArchiveButton`
- Sichtbare Texte: Tickets · Add ticket · No current tickets · Archive · No tickets yet · PDF, image or Wallet pass · Move back to tickets · Move to archive

## `Sources/Tickets/Views/TicketFieldMapper.swift`
- Views: `TicketFieldMapper`, `TicketFieldAssignSheet`
- Sichtbare Texte: Tap a text on the ticket and choose what it is. · Reading ticket… · No text found on this page. · This file could not be read. · Assign fields on the ticket · Done · Text · Ticket · Cancel · No date found in this text.

## `Sources/Tickets/Views/TicketRoutePlanView.swift`
- Views: `TicketRoutePlanView`
- Sichtbare Texte: Stations not found · Publit could not find the stations of this ticket. Check From and To on the ticket, or plan in sections yourself. · Finding the stations… · Plan around this ticket

## `Sources/Tickets/Views/TripPassesView.swift`
- Views: `TripPassesView`, `TripPassSection`
- Sichtbare Texte: No ticket for this trip · Add ticket · Tickets · Show ticket · Done · Default ticket · All tickets · Add ticket for this trip

## `Sources/Tickets/Views/ZoomableDocumentView.swift`
- Views: `ZoomableDocumentView`
- Sichtbare Texte: Original ticket

## `Sources/Views/AboardView.swift`
- Views: `AboardView`
- Sichtbare Texte: Waiting for your location… · No vehicles near you right now. · Pick the one you are sitting in: the lines passing where you are, the likeliest first. · I'm already on board · Done · Next stop: %@ · Here at %@ by the timetable · %lld min late · This ride has ended.

## `Sources/Views/AreaPlanViews.swift`
- Views: `AreaRadiusButton`, `AreaRadiusSheet`, `AreaMeetingRow`
- Sichtbare Texte: Within %lld km · Exact place · Start: %lld km · Destination: %lld km · Anywhere nearby · Destination · Start · Done

## `Sources/Views/BoardingViews.swift`
- Views: `BoardingLine`, `RouteFacts`, `RideDepartureTime`, `BoardingSteps`
- Sichtbare Texte: Walk to %@ · Board at %@ · → %@ · Get off at %@

## `Sources/Views/CalendarSuggestionViews.swift`
- Views: `CalendarAppointmentRow`, `CalendarPlanSection`, `AppointmentBanner`, `CalendarSettingsSection`
- Sichtbare Texte: No place found for “%@”. · Today · Shows routes that get you there on time · From your calendar · Your appointments as destinations · Turn on · Not now · Leave by %@ to arrive %lld min early · No connection arrives before %@ · Suggest appointments as destinations · Open Settings · Calendar · Calendar access is off for Publit. Turn it on in the Settings app.

## `Sources/Views/CatchEarlierRow.swift`
- Views: `CatchEarlierRow`
- Sichtbare Texte: Still catch %@ · Leave %@ earlier, at %@ · Leave at %@ · %@ at %@

## `Sources/Views/ChangePointView.swift`
- Views: `ChangePointView`, `ChangePointChoicesView`
- Sichtbare Texte: Planned · %@: get off at · The way up to the ride stays as it is. From the new stop, Publit looks for the way on. · Another place, by search or on the map · Change somewhere else · Cancel · Try again · From %@, after %@ · The ride does not stop there in time, so another way there is shown.

## `Sources/Views/ChooseOnMapView.swift`
- Views: `ChooseOnMapView`, `CenterPin`
- Sichtbare Texte: Choose on map · Finding the address… · Move the map to place the pin · Confirm location · Dropped pin

## `Sources/Views/CommuteViews.swift`
- Views: `CommuteSheet`, `CommuteSuggestionCard`, `CommuteTodayCard`
- Sichtbare Texte: On these days Publit finds the connection that gets you there in time. · Days · Commute · Arrive by · Depart at · Line · Any line · Notifications · Leave at %@ for %@ · Way back · Remove commute · Cancel · Save · Make this a commute? · You took it on %lld days, usually arriving by %@. Publit can tell you when to leave and when it is late. · Not now · Today · Tomorrow · Your commute · %@ at %@ from %@, arrive %@. · %@ at %@ is cancelled · %@ is %lld min late

## `Sources/Views/CompareRoutesMapView.swift`
- Views: `CompareRoutesMapView`
- Sichtbare Texte: Done · Show route

## `Sources/Views/Components/CloseKey.swift`
- Views: `CloseKey`

## `Sources/Views/Components/CoverageBanner.swift`
- Views: `CoverageBanner`, `CoverageMapNote`, `CoverageMark`
- Sichtbare Texte: Not reliable here · Publit uses open timetable data (Transitous). Where it is missing, connections can be incomplete or wrong. · Coverage map · Close

## `Sources/Views/Components/DepartureRow.swift`
- Views: `DepartureRow`
- Sichtbare Texte: Circle line · Direction unavailable · Cancelled · +%lld min · Next: %@ · Own timetable · Rail replacement bus · now · min · Towards %@ · at %@ · cancelled · live, %lld minutes late · live, on time · timetable time, no live data

## `Sources/Views/Components/Design.swift`
- Views: `BottomBarFade`, `SignatureDot`, `InkProgress`, `Notice`, `NoticeBackground`, `InlineNotice`, `SoonBanner`, `PlaceKeyRow`, `WhereToField`
- Sichtbare Texte: Coming soon

## `Sources/Views/Components/DurationFigure.swift`
- Views: `DurationFigure`

## `Sources/Views/Components/InkDot2.swift`
- Views: `PhaseFigure`, `PhaseWarning`

## `Sources/Views/Components/LineBadge.swift`
- Views: `LineBadge`, `AttributionFooter`

## `Sources/Views/Components/LiveFreshnessLine.swift`
- Views: `LiveFreshnessLine`
- Sichtbare Texte: Tap to update now. · Live · updated just now · Live · updated %lld min ago · Timetable times · no live data · Not current · as of %@ · No connection · as of %@

## `Sources/Views/Components/LiveTripBar.swift`
- Views: `LiveTripBar`
- Sichtbare Texte: Live trip · End trip · Start trip · Hide · Open trip · min

## `Sources/Views/Components/LogoLoader.swift`
- Views: `LogoLoader`
- Sichtbare Texte: Loading…

## `Sources/Views/Components/MapHero.swift`
- Views: `MapHeroSpace`
- Sichtbare Texte: Show map · Hide map · Map

## `Sources/Views/Components/ModeFilterBar.swift`
- Views: `ModeFilterBar`
- Sichtbare Texte: All · Filter by mode · Next departure first

## `Sources/Views/Components/OfflineCard.swift`
- Views: `OfflineCardSection`, `OfflineCard`
- Sichtbare Texte: Plan routes without a network · Download %@ once (%@). Routes, departures and stop search then work there offline. · %@ is downloaded. Publit now plans routes there without a network, too. · Download · All countries · Dismiss

## `Sources/Views/Components/OfflineNote.swift`
- Views: `OfflineNote`, `OfflineTimetablesHint`
- Sichtbare Texte: Download timetables for offline use

## `Sources/Views/Components/OptionTiles.swift`
- Views: `OptionTile`

## `Sources/Views/Components/PlanOptionsTiles.swift`
- Views: `PlanOptionsRow`, `PlanOptionChip`, `PlanOptionTile`
- Sichtbare Texte: Filters

## `Sources/Views/Components/PlanQuickFilters.swift`
- Views: `PlanQuickFilterChips`
- Sichtbare Texte: Line %@ · Only routes with this line · Filters · Line, e.g. 4 or U3 · Show routes · Show all routes · Cancel · Plan lists only routes that ride this line. · Remove

## `Sources/Views/Components/PublitNoticeCard.swift`
- Views: `PublitNoticeCard`
- Sichtbare Texte: Dismiss

## `Sources/Views/Components/RideBasisLine.swift`
- Views: `RideBasisLine`

## `Sources/Views/Components/RouteStrip.swift`
- Views: `RouteStrip`, `RouteLineChips`, `ModeChip`, `RouteTimeStrip`, `RouteNoteLine`, `MoreRoutesButton`

## `Sources/Views/Components/StoryChrome.swift`
- Views: `StoryHeader`, `StoryStat`
- Sichtbare Texte: Page %lld of %lld · Close · Back

## `Sources/Views/Components/TicketArt.swift`
- Views: `TicketArt`

## `Sources/Views/ConnectionGuideView.swift`
- Views: `ConnectionGuideView`, `ConnectionSymbols`, `ConnectionLegendRow`
- Sichtbare Texte: All rows use the same clock. Later departures start farther right. · The coloured blocks are rides. Thin grey sections are walking; dotted gaps are waiting between legs. · This is a comparison, not live progress. Check the departure times, line names and change warnings. · How to read connections · Ride · Walk · Wait · Time axis · Done

## `Sources/Views/CrowdingRow.swift`
- Views: `CrowdingRow`
- Sichtbare Texte: NS forecast · Forecast from %@ · Class %@ · Live from %@ · Train length changes on the way · Coaches: %lld · Many seats free · Few seats free · Standing room only · Very full

## `Sources/Views/DayOverviewView.swift`
- Views: `DayOverviewView`, `HourBars`, `DayRouteRow`
- Sichtbare Texte: No connections found for this day. · %lld connections · Could not load the connections. Try again in a moment. · Whole day · Done · Connections per hour · Live data

## `Sources/Views/DelayAlertSettings.swift`
- Views: `DelayAlertSettingsSection`
- Sichtbare Texte: Delays on your trips · Off · %lld min · Allow notifications for Publit in Settings.

## `Sources/Views/DetectedRideView.swift`
- Views: `DetectedRideView`
- Sichtbare Texte: Riding now? · Not now · From %@ at %@ · Where do you get off? · Could not load this ride. Check your connection.

## `Sources/Views/ExitAdviceViews.swift`
- Views: `ExitAdviceRow`, `ExitAdviceLine`, `TrainPartGlyph`
- Sichtbare Texte: Your choice · Take exit %@ · Your exit · Publit remembers this here and sends it anonymously, so the hint gets better. · Use Publit's suggestion · Not right? · Publit remembers this exit for this station and destination. · Choose automatically · Exit %@

## `Sources/Views/FareSection.swift`
- Views: `FareSection`, `RegionTicketRow`
- Sichtbare Texte: Fare estimate · Fare information · Fares and tickets: %@

## `Sources/Views/FavoritesView.swift`
- Views: `FavoritesView`, `PastTripsView`, `ShortcutSymbolMenu`, `SavedLineRow`, `SavedStopRow`, `SavedConnectionRow`, `CommuteRow`, `SupportNudgeCard`
- Sichtbare Texte: Remove · Change · Set %@ · Set up a commute · Remove shortcut · Plans a route to %@ · Add shortcut · Home and Work · Connections · Way back · Commute · Lines · Nothing else saved yet · Save stops from their departure board, lines from a trip, connections from Plan, or add places with +. · Stops · Places · Home · Work · Make a shortcut · Saved · Add · Your statistics · Upcoming trips · Remove commute · Edit · New commute · Commutes · Last connection · Plan again · Past trips · Icon · At %@ · Support Publit · Publit has no ads and no tracking. Your support pays for servers and keeps development going. · Not now

## `Sources/Views/FlightViews.swift`
- Views: `FlightBanner`, `FlightSheet`
- Sichtbare Texte: Be at the airport by %@ (%lld min before) · Leave by %@ · No connection arrives before %@ · Change · Search flights · Train to %@ · To my flight · Enter your flight from %@ and arrive in good time. · From · Departure · Flying to (optional) · Remove · City or airport code · Hand luggage only · Cancel · Save

## `Sources/Views/GoNowView.swift`
- Views: `GoNowView`
- Sichtbare Texte: From · Change · Later connections · From your location · from %@ · Route · Done

## `Sources/Views/ItineraryDetailView.swift`
- Views: `CompareMapView`, `ItineraryDetailView`, `RouteSummary`, `RouteMap`, `RouteMark`, `VehicleKindLine`, `LegRow`, `GetOffButton`, `StatusBanner`, `TimelineLegRow`, `TimelineEndRow`, `TimelineRail`, `LeaveHero`, `ViaPassageRow`
- Sichtbare Texte: Destination · Driving times are without traffic and parking. · Steps · Next one · Go on another way · Return trip · Save as commute · Route · The connection could not be loaded. Check your connection and try again. · No later departure found. · Live · Cancelled · Rail replacement bus · Timetable · This trip is cancelled. · Pick up at %@ · Return at %@ · Rent in the provider's app · +%lld min · Reminder set · Remind me to get off · We'll notify you at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · On time · Show on map · Line %@: all stops and map · Board at %@ · Get off at %@ · Service changes on this route · Take the next one · Change somewhere else · Arrive · Via %@

## `Sources/Views/LaunchSplash.swift`
- Views: `LaunchSplash`

## `Sources/Views/LegChangeView.swift`
- Views: `LegChangeView`, `LegChoiceRow`, `ShiftRouteSection`
- Sichtbare Texte: The ways to go on could not be loaded. Check your connection and try again. · Try again · No other way to go on from here. · Later · From %@, after %@ · The way up to here stays as it is. Only ways you can still reach are listed. · Go on another way · Cancel · Live data · Your route · On foot · Earlier · Same connection, another time · The same lines and changes, one departure earlier or later. · No earlier departure with the same lines found. · No later departure with the same lines found. · The connection could not be loaded. Check your connection and try again.

## `Sources/Views/LinesView.swift`
- Views: `LinesView`, `LineRefRow`, `LineDetailView`, `LineMap`, `LineStopRow`, `LineTimetableView`
- Sichtbare Texte: Saved lines · At %@ · Allow location access to see the lines around you, or search for a station. · No lines found nearby. · No lines for these modes. · No line nearby matches. Try a station below. · Stations · Lines · Line, destination or station · Direction · Towards %@ · %lld stops · Tap a stop for its timetable. · Vehicle positions are estimated from live departure times. · Done · Saved line · Save line · %@ to %@, next stop %@ · +%lld min · Day · No departures on this day. · %lld departures · Scheduled times. Live delays are on the departure board.

## `Sources/Views/LivePhaseTile.swift`
- Views: `LivePhaseTile`
- Sichtbare Texte: See alternatives · %@ walk · %@ is cancelled · Next stop · arrive %@ · Get off at %@ · Stay on board · Walk to %@ · Change at %@ · Departs in %@ · Tight change · to spare · %@ to spare · Arrive at %@

## `Sources/Views/LiveSourcesView.swift`
- Views: `LiveSourcesView`
- Sichtbare Texte: Europe and beyond · Routes, timetables and live times where operators publish them · Vienna · Live departures, disruptions, lifts out of service · Austria · Trains, and buses and trams where reported: delays, cancellations, construction work · Switzerland · Delays, cancellations and track changes of trains, trams, buses and boats · North Rhine-Westphalia · Live times of buses, trams and trains where Transitous has none · Berlin and Brandenburg · Hesse · Lower Saxony and Bremen · Schleswig-Holstein · Rhineland-Palatinate · Baden-Württemberg · Platforms and live times of trains where Transitous has none · Bavaria · Venice · Live times of waterbuses and buses · Stockholm · Live departures and disruptions · Lisbon area · Live times of buses around Lisbon · London · Line status and disruptions (Powered by TfL Open Data) · The extra operators only get the stop, line and time of a ride, never your location or account. · Live data sources

## `Sources/Views/LiveTripChanges.swift`
- Views: `NextChangeCard`, `LiveChangeRow`
- Sichtbare Texte: Stay on board · Safe change · Change should work · Risky change · Connection cancelled · Change at %@ no longer works · %@ to spare · Very tight change · Change at %@ · min

## `Sources/Views/LiveTripView.swift`
- Views: `LiveTripView`, `GuideStopRow`, `ExitMark`, `GuideMap`, `TurnCard`, `HeadingRow`, `PlatformChangeLabel`, `AlternativeRow`, `TilePager`
- Sichtbare Texte: Trip · No connections found. · You seem to be off the route. · Missed it? · Connection cancelled · Got off · Kept on this ride because you are still on board. · Still on board · Late and the trip moved on? Keep the ride on screen until you get off. · Get off at %@ · Faster · Trip overview · Route details · Board here · Show on map · Walk faster to make it. · At the stop, Publit switches to the ride by itself. · In %@ · Directions · +%lld min · On time · Rail replacement bus · This trip is cancelled. · Next stop · in %@ · Line %@: all stops and map · You have arrived · Arrive at %@ · Destination in %@ · End trip · Map style · 3D terrain and buildings · More · Turn off spoken directions · Turn on spoken directions · Backup: %@ at %@ · Your change at %@ may not work. · Your change at %@ may not work (%lld %%). · Departs in %lld min · Departs now · Departed %@ · Board at %@ · Now at %@ · Next: %@ · Take %@ towards %@ · Take %@ · Get off here · Pl. %@ · Stop turning the map · Turn the map with you · Back to now · Follow my location · Take exit %@ · No compass: the arrow has north at the top. · Your trip: arrive %@ · Looking for the next connection… · No other connection found right now. · Keep my trip · Fewer connections · Other connections · New route from here · Walk · Arrive %@ · Switch · Switch to this connection · Earlier connections · Change at %@ · now · min

## `Sources/Views/LostTimeSection.swift`
- Views: `LostTimeSection`
- Sichtbare Texte: This month · This year · All time · Your delays appear here once a trip with live times has arrived. · Late arrivals: %lld of %lld · Longest delay: %@ · %lld× late · Lost time · Reset lost time · Reset lost time? · Cancel

## `Sources/Views/Map/DisruptionMarks.swift`
- Views: `DisruptionSign`
- Sichtbare Texte: Disruption at %@: %@

## `Sources/Views/Map/GoogleMapView.swift`
- Sichtbare Texte: Apple Maps

## `Sources/Views/Map/OSMTileOverlay.swift`
- Views: `OSMAttribution`, `RailNetworkAttribution`
- Sichtbare Texte: Map data © OpenStreetMap contributors · Rail network © OpenRailwayMap (CC BY-SA), © OpenStreetMap contributors

## `Sources/Views/Map/TransitMapView.swift`
- Sichtbare Texte: Dropped pin · Available now: %lld · Available now · Show rental details

## `Sources/Views/Map/VehicleIconArt.swift`
- Views: `VehicleIconStrip`

## `Sources/Views/Map/YouAreHere.swift`
- Views: `HeadingDot`

## `Sources/Views/NearbyMap.swift`
- Views: `NearbyMap`

## `Sources/Views/NearbyStopSearch.swift`
- Views: `NearbyStopSearch`
- Sichtbare Texte: Remove · At %@ · No matches. · Departures at a stop · No station found near “%@”.

## `Sources/Views/NearbyView.swift`
- Views: `NearbyView`, `StopGroupHeader`, `StopDeparturesView`, `LineAtStopRow`
- Sichtbare Texte: Nearby · Station map · Location is off · Allow location access in Settings to see departures near you. Trip planning works without it. · Open Settings · Departures unavailable · No departures for these modes · Show all modes · No departures nearby · No departures within 5 km. The station map shows stops further away. · Couldn't refresh. Times may be out of date. · %lld more stops: %@ · Show normally · Route here · All departures · Show %@ less · Hide this stop · Hide line %@ in Nearby · Active trip · Where to now? Route from your location · I'm already on board · Next trip: %@ · Next appointment: %@ · Here · %lld min · Departures · Lines · Platforms · Alerts · Towards %@ · Station plan · Route from here · Share departures · No upcoming departures. · Saved line · Save line · Edit in OpenStreetMap · Wrong platforms, stairs or entrances? Fix them with your own OpenStreetMap account. It helps every map, Publit too. · Done · Save · Direction unavailable · Next: %@ · now

## `Sources/Views/OfflineTimetablesView.swift`
- Views: `OfflineTimetablesView`, `OfflineAreaRow`
- Sichtbare Texte: Downloaded · There are new timetables every week. Publit updates downloaded countries by itself on Wi-Fi. · Try again · Countries · The files come from GitHub, which sees the download but not your searches: those stay on your device. · Offline timetables · Delete · This timetable has run out. · Some operators are missing: their timetables may not be passed on. · Timetable data: %@ · Valid until %@ · Cancel · Update · Download

## `Sources/Views/OnBoardPlanView.swift`
- Views: `OnBoardPlanView`
- Sichtbare Texte: Where to? · Routes start with this ride: stay on, or change at a stop still ahead. Idea: BudapestGO (BKK Budapest). · Plan from this vehicle · Done · On board %@ · Now at %@ · Next stop: %@, in %lld min · This ride has ended. · No connections found.

## `Sources/Views/OnboardingView.swift`
- Views: `OnboardingView`
- Sichtbare Texte: Page %lld of %lld · Welcome to Publit · Skip · Continue · Show me around · Public transport, without the noise. · Departures near you, routes wherever you go and a guide until you get off. No ads, no account, no tracking. · Tour · A quick tour · One minute, right in the app: Publit points at the important places and you try them out. Skip it any time.

## `Sources/Views/OwnTimetablesView.swift`
- Views: `OwnTimetablesView`, `OwnFeedRow`
- Sichtbare Texte: Reading timetable… · Own timetables · Add from address · Import a .zip file · Add a timetable · No own timetables yet. · Delete · Your timetables · Stops: %lld · Lines: %lld · Trips: %lld · Valid %@ – %@ · This timetable has run out.

## `Sources/Views/PlaceSearchView.swift`
- Views: `PlaceSearchView`, `PlaceHitRow`, `PlaceLabel`, `CategoryIcon`
- Sichtbare Texte: Cancel · Current location · Choose on map · From your calendar · Saved · No matches. · from %@ · Remove · Clear history · Recently searched · Save

## `Sources/Views/PlanStartSections.swift`
- Views: `PlanStartSections`, `PlanModeTiles`
- Sichtbare Texte: Change · Remove · Home and Work · Way back · Connections · Transit

## `Sources/Views/PlanView.swift`
- Views: `PlanView`, `DayChip`, `JourneyRail`, `ItineraryRow`, `TimelineBar`
- Sichtbare Texte: Swap · Depart · Arrive · Last · When · Arrive by · Day · Depart at · Now · The latest you can leave and still get there tonight. · Search routes · Last connection: %@ · Recommended: %@ · Whole day · Map · Routes · Plan · Via · Remove via · Stay · Move up · Move down · Add stop · Plan in sections · Plan each part separately · No station found near “%@”. · Where to? · not set · Earlier connections · Before %@ · Later connections were searched too. Try another time, or show all routes. · Show all routes · Later connections · After %@ · Updated %@ · Walk all the way · Cancelled · Change at %@ may be tight · Change at %@: %lld %% chance · Service changes on this route · Departed · Live data · Fare estimate: %@

## `Sources/Views/PublitLogo.swift`
- Views: `PublitLogo`, `PublitAppIcon`

## `Sources/Views/RecentSearchesSection.swift`
- Views: `RecentSearchesSection`
- Sichtbare Texte: from %@ · Remove · Clear history · Recently searched · Cancel

## `Sources/Views/ReleaseStoryDemos.swift`
- Views: `StoryLineBadge`, `LiveTilesDemo`, `RouteTilesDemo`, `CityBusesDemo`, `LineColoursDemo`, `CommuteDemo`, `RerouteDemo`, `StatisticsDemo`, `OnBoardDemo`, `OfflineDemo`, `FlightDemo`
- Sichtbare Texte: Ride · Get off at %@ · Change at %@ · Platform %@ · %lld min · Train · Tram · Bus · Fewer changes · Less walking · Metro · No timetable data · Commute · Home · Work · Leave in %lld min · %@ is %lld min late · Cancelled · Switch to this connection · 12A  · Trips · Kilometres · Lost time · I'm already on board · Where to now? · Offline timetables · Download · Downloaded · To my flight · Be at the airport by %@ (%lld min before) · Leave by %@

## `Sources/Views/ReleaseStoryView.swift`
- Views: `ReleaseStoryView`, `StoryChip`, `StoryDemo`, `TypingDemo`, `BeforeAfterDemo`, `NearbyMapDemo`, `CompassDemo`, `TicketsDemo`, `FlowChips`, `GetOffDemo`, `SectionsDemo`, `EuropeDemo`, `LiveGlanceDemo`, `DaysDemo`, `TilesDemo`, `RadiusDemo`, `LiveRadiusDemo`, `BoardingDemo`, `CyclingSpeedDemo`, `LastConnectionDemo`, `PlacesDemo`
- Sichtbare Texte: What's new in %@ · Continue · Let's go · Next · Try it · new things · bugs fixed · asked by you · Also new · %lld bugs fixed · Also fixed · And many smaller ones. Thanks to everyone who reported them. · Publit is a community project · What should come next? · You asked · Testers asked · New · Your address, found. · Search where your thumb is. · Now · Before · Search routes · Direction · Left · Ahead · Right · Next stop: %@. Get ready to get off. · Overnight · Stop in between · Be there by · Add a stop in between · Live · updated just now · Platform %@ · Route options · All modes · Anywhere nearby · Destination: %lld km · Exact place · Plan in sections · Get off at %@ · %@ from %@ · Live around you · Get off at %@ · %@ from here · Board at the back · Board at the front · Your choice · Closest to your next train · Not right? · Your cycling speed · From Apple Health · %lld min · Last connection · Nearby · Search · Live trip

## `Sources/Views/RideCheckRow.swift`
- Views: `RideCheckRow`
- Sichtbare Texte: I'm on this vehicle · Plan from this vehicle · The vehicle's trip could not be loaded. · Dismiss

## `Sources/Views/RideDetectionSettings.swift`
- Views: `RideDetectionSettingsSection`
- Sichtbare Texte: Detect rides automatically · Location is not set to “Always”: Publit checks only when you open it. · To find the ride, Publit asks the timetable server for departures near a rounded position (about 100 m), as for Nearby.

## `Sources/Views/RideGlanceCard.swift`
- Views: `RideGlanceCard`
- Sichtbare Texte: Next stop · min · Board at %@ · Now at %@ · Next: %@

## `Sources/Views/RouteMapFocus.swift`
- Views: `ChangePointMark`, `RouteMapScreen`, `RouteStepCard`
- Sichtbare Texte: Board at %@ · Trip overview · Done · Step %lld of %lld · Whole route · Get off at %@ · From %@ · Start

## `Sources/Views/RouteOptionsView.swift`
- Views: `RouteOptionsView`, `RouteOptionsButton`, `StreetComparisonSection`, `FirstMilePicker`, `OwnTicketsView`
- Sichtbare Texte: Without long-distance trains · Without long-distance buses · Transport modes · To the first stop · Park & Ride searches take longer. · Changes · Walk to and from stops · %lld min · Step-free · Bike on board · Shared bikes and e-scooters · Compare with walking, cycling and driving · None · My tickets · Smart routing · Your %@ is saved in Tickets. · Route options · Reset · Done · All modes · Other ways · Driving times are without traffic and parking. · About as fast · %@ faster · %@ slower · %@ · %@ · Saved in Tickets

## `Sources/Views/RunSwitchRow.swift`
- Views: `RunSwitchRow`
- Sichtbare Texte: Back to the planned connection

## `Sources/Views/SavedTripView.swift`
- Views: `SavedTripView`, `SavedTripRow`
- Sichtbare Texte: Trip not found · It was removed from this device. · Live status unavailable. Showing saved times. · from %@

## `Sources/Views/SectionPlanSectionViews.swift`
- Views: `SectionRow`, `SectionOptionsMenu`, `SectionSummary`, `SectionLines`, `SectionChoiceView`
- Sichtbare Texte: Add a stop here · Choose a place for each stop. · Waiting for the section before. · This section could not be loaded. · Try again · No way found for this section. Try another way to travel or another time. · Choose another departure · This connection can no longer be reached. · Plan again · The ride on your ticket · Connection kept · Keep this connection · Change at… · Without long-distance trains · Without long-distance buses · Changes · Step-free · Bike on board · Reset · Options for this section · Selected · The sections after this one are planned again from when you arrive. · Choose a departure · Cancel · Earlier · Later

## `Sources/Views/SectionPlanStopViews.swift`
- Views: `SectionStopRow`, `SectionStopSheet`, `SectionStopDetails`, `SectionDayHeader`, `SectionChip`, `SectionClearButton`
- Sichtbare Texte: Be there by · Arrive %@ · Leave at %@ · Overnight · No stay · Stay overnight · Stay: %@ · Stay · Set a departure time · Depart at · Remove stop · Stop in between · Done · Stay after arriving · Remove arrival time · Arrives %@, %@ too late · Not possible in time from here. Start earlier or stay shorter. · Leave %@ at %@ · Only %@ to change · %@ to change · %@ here

## `Sources/Views/SectionPlanView.swift`
- Views: `SectionPlanView`
- Sichtbare Texte: Add a stop in between · Depart at · Now · Depart · Each section starts when the one before has arrived, plus the time you stay. · Hold a place and drag it to change the order. · Plan in sections · Reverse journey · Your section plans · %lld days · Fare estimate: %@ · %@ at stops · Choose a place for each stop. · Section %lld: the kept connection can no longer be reached. · Section %lld has no way yet. · Too late at %@ · Show route

## `Sources/Views/ServiceAlertsView.swift`
- Views: `ServiceAlertRow`, `ServiceAlertsView`
- Sichtbare Texte: Show fewer alerts · Show all alerts (%lld)

## `Sources/Views/SettingsCategory.swift`
- Sichtbare Texte: General · Travel preferences · Offline timetables · Map · Stations · Search · Tickets · Apple Watch · Notifications · Data · Diagnostics · About

## `Sources/Views/SettingsView.swift`
- Views: `SettingsView`, `SettingsButton`
- Sichtbare Texte: What's new in Publit · Take the tour · Report a problem · By email · On GitHub (account needed) · Tell us what went wrong. Version and device are filled in for you. · Community · No settings match your search. · Search settings · Settings · Done · Plan · Nearby · Start screen · A saved stop · Stop · Save a stop with the star on its departures first. · Tickets tab · Tab bar · Without the tab, your tickets are in Settings → Tickets. · Single ticket · Suggestions · %@ · %@ · Fare information · Buy tickets · Add ticket for this trip · Get-off alert · Wrong vehicle and missed stop · Estimate the position underground · Live Activity: stops instead of time · Started trips · Get-off alert: a notification with sound before your stop, so you know when to get off. · Travel preferences · Show connection timelines · How to read connections · Ink & Dot 2.0 · Experiments · A calmer design for the live trip and changes. · Map at the top · Map · Map provider · Map style · Points of interest · Lines · Vehicles · Vehicles as icons · Lines when zoomed out · Vehicles when zoomed out · Bikes and scooters · Open directions in · Google Maps uses the Google API key under Search, with “Maps SDK for iOS” enabled. Without a key, Apple Maps is shown. · Platform map · Departures by platform · Change guide · Station photos · Show less in Nearby · Stops served only by these move below the others, folded into one row. Routes still use them. · No hidden stops. Hide one from its menu in Nearby (touch and hold the stop). · Show again · Hidden stops · Hidden from Nearby only. Search, the map and routes still use them. · No hidden lines. Hide a line from the menu in Nearby (touch and hold). · Hidden lines · Hidden from Nearby only. Stop boards and routes still use them. · Place search · Google API key · Tickets · My tickets · Ticket apps per operator · Tickets on Apple Watch · Apple Watch · Disruptions on saved lines · Sync with iCloud · A ticket's original (PDF or photo) stays on the device you added it on; its details and code come along. · Reminders and the trip you have started stay on their device. Past trips are not synced. · Routing and timetables: Transitous and its data sources · Map data © OpenStreetMap contributors · Live data from more operators · Exit numbers from OpenStreetMap · Live data sources · Own timetables · Export my data · Freezes · Failed requests · Crashes and unexpected exits · No problems recorded · Share diagnostics · Delete diagnostics · Public transport, without the noise. · Source code and feedback · Privacy policy · Version · Publit is open source (MIT). No account, no ads, no tracking. Saved places, trips and tickets stay on this device.

## `Sources/Views/SharedRouteView.swift`
- Views: `SharedRouteView`
- Sichtbare Texte: This route could not be loaded. · It may be too old or no longer in the timetable. You can search for it again. · Search this route

## `Sources/Views/SmartRoutingViews.swift`
- Views: `RouteTagLine`, `SmartChangesSection`, `ChangeChanceRow`, `SmartRoutingSettingsSection`
- Sichtbare Texte: Last connection · Recommended · No change: nothing to miss · Smart routing · Changes · Feels like %@: waiting, walking and changes count more than riding. · Based on %lld past trips · Estimate · Same vehicle continues · Stay on board · Safe change · Change should work · Risky change · %@ to spare · Very tight change · Change at %@ · About %@ more to the platform than the planned walk (counted) · Traffic on the road: the bus may be up to %lld min late (estimate) · Arrive %@ · still makes the next change · If missed: %@ at %@ · No backup found if you miss it. · Faster · Fewer changes · A change counts like %lld extra minutes. · Extra time for changes · None · +%lld min · Use my walking speed · From Apple Health · Your walking speed · From the step counter · Not enough walking measured yet. · Use my cycling speed · From your bike rides in Apple Health · Your cycling speed · No bike rides found in Apple Health yet. · Avoid steep walks · Road traffic for buses · Learn from my choices · Learn from my trips · Learned from %lld changes. Stays on this iPhone. · How long your changes take, from your started trips. Stays on this iPhone. · Suggest commutes · Trips you take often show up in Saved as a commute to set up. Stays on your device. · Change alerts · Suggest other ways · Reset learned preferences

## `Sources/Views/StationMapView.swift`
- Views: `StationMapView`, `MapLayersSheet`, `MapPlaceView`, `MapSelectionView`, `RentalDetailView`, `VehicleTripView`
- Sichtbare Texte: Stations could not be loaded. · Live layer unavailable. Stations still work. · My location · Departures nearby · Updating live layer… · Stations · Search places, sights and stops · Done · Close · OpenStreetMap's servers did not answer. Try again in a minute. · Zoom in to see stations · Map layers · Find nearby · All %@ in this area · No places found · 3D terrain and buildings · Places of interest · Traffic · Map · The map comes from OpenStreetMap (Settings → Map). Map styles, 3D, places and traffic are for Apple Maps. · Lines · Vehicles · Vehicles as icons · Bikes and scooters · Data gaps · Rail network · On the map · Satellite maps load more data. In 3D, tilt the map with two fingers. · Edit in OpenStreetMap · Map data © OpenStreetMap contributors · Distance · On foot · %lld min · Route here · Route from here · Provider · Available now · Open in the provider's app · Renting needs the provider's app and an account there. · Towards %@ · Position estimated from live stop times. · Position estimated from the timetable. · %lld min late · Plan from this vehicle · Next stops · Line %@: route and timetable

## `Sources/Views/StationPlanView.swift`
- Views: `StationPlanView`, `WayRow`, `PlanPin`
- Sichtbare Texte: Station plan is off · Station plans come from OpenStreetMap. Turn on “Exit numbers from OpenStreetMap” in Settings to load them. · Turn on · Couldn't load the station plan · No station plan yet · OpenStreetMap's servers did not answer. Try again in a minute. · Nobody has mapped this station's platforms, lifts and stairs in OpenStreetMap yet. · Try again · Edit in OpenStreetMap · Station plan · All floors · Floor %@ · From · Step-free (lifts only) · Between platforms · Platform %@ · Platform · Platforms: %lld · Lifts: %lld · Escalators: %lld · Entrances: %lld · About %lld min (%@) · No lift between these floors is mapped. Ask staff or check the signs. · Same floor.

## `Sources/Views/StationViews.swift`
- Views: `StopMap`, `PlatformChipsSection`, `PlatformMapSection`, `PlatformPin`, `PlatformSummaryRow`, `FlowLines`, `PlatformHeaderRow`, `ChangeGuideCard`
- Sichtbare Texte: All · Platforms · Next: %@ · Get off here · Board here · Same platform · %@ walk · Step-free · With stairs

## `Sources/Views/StopPhotosSection.swift`
- Views: `StopPhotosSection`, `StopPhotoCard`
- Sichtbare Texte: Photos · Photos from Wikimedia Commons under free licences. They may be older than the station today. · Opens the photo on Wikimedia Commons

## `Sources/Views/SupportView.swift`
- Views: `SupportView`
- Sichtbare Texte: Support Publit · Publit has no ads and no tracking. Your support pays for servers and keeps development going. · Thank you! You support Publit with %@ a month. · Thank you for supporting Publit! · Manage subscription · Support is not available right now. · Try again · Monthly · Monthly support renews every month until you cancel it. Cancel it any time in your App Store account. · One-time · Restore purchases · Support unlocks nothing: every feature stays free for everyone. · Active · per month · %@ per month

## `Sources/Views/TicketAttachmentView.swift`
- Views: `TicketAttachmentView`
- Sichtbare Texte: Ticket image unavailable

## `Sources/Views/TicketCard.swift`
- Views: `TicketSummaryCard`
- Sichtbare Texte: Pass · Single trip · Valid until %@ · Expired · Stored copy · Open ticket app

## `Sources/Views/TicketsView.swift`
- Views: `TicketsView`, `AddTicketView`, `TicketDisplayView`, `LinkedTicketAppsView`, `ShowTicketButton`
- Sichtbare Texte: No tickets yet · Passes · Single trips · My tickets · Add ticket · Type · Choose screenshot · Replace screenshot · Screenshot · This is not a valid link. · Open app · A web address (many ticket apps open from their website link) or the app's own link, e.g. appname://. · Expires · Valid until · Done · Cancel · Save · Couldn't save ticket. Please try again. · No ticket · Add tickets in Settings → My tickets. · Tickets · Stored copy · Ticket %@ · Show original · Open ticket app · This ticket has no screenshot or link. · A stored screenshot may not be accepted. Use the operator's live ticket when required. · Add · Link · Suggestions · Ticket apps · Show ticket

## `Sources/Views/Tour/TourOverlay.swift`
- Views: `TourOverlay`, `Spotlight`
- Sichtbare Texte: End tour · Step %lld of %lld · Back · Continue · Start exploring · Next · Tour

## `Sources/Views/TransferCard.swift`
- Views: `TransferCard`, `TrainDivisionNotice`
- Sichtbare Texte: Walk to %@ · Change at %@ · %@ walk · Tight change · to spare · %@ to spare · Connection cancelled · Change at %@ no longer works · Very tight change · Live

## `Sources/Views/TravelStatsSections.swift`
- Views: `TravelStatsSections`, `TravelHeatGrid`, `ModeShareBar`, `PunctualityRing`
- Sichtbare Texte: Month · Year · All time · Your %@ in review · Your statistics fill up as you save or start trips. Every trip that is over counts. · Reset statistics · Reset statistics? · Cancel · Trips you still have saved are counted again. · Trip · Trips · by public transport · on board · CO₂ saved against the car · Trips over time · On time · 1–10 min late · Over 10 min late · Punctuality · Arrivals at your destination with live times. Under 1 min late counts as on time. · By mode · 1 ride · %lld rides · %@ on time · Your lines · When you travel · 1 trip · %lld trips · Countries · 6–9 · 9–16 · 16–19 · Evening

## `Sources/Views/TripActions.swift`
- Views: `TripActionsSection`, `TripActionBar`, `TripTicketSections`, `TicketSection`, `UnknownTicketShopRow`, `RideTicketButton`, `TicketCardButton`
- Sichtbare Texte: End trip · Saved · Save trip · Add to Calendar · The calendar entry links back to this trip with its live status. · Share arrival · Share trip · Reminder on · Leave reminder · Trip ended · Allow notifications for Publit in Settings. · This trip starts now. · We'll remind you at %@. · Follow it on the lock screen. · Live updates on the lock screen start 8 hours before. · Turn on Live Activities for Publit in Settings to follow it on the lock screen. · Tickets · Add ticket for this trip · My tickets · Publit does not know the ticket shop for %@ yet. · Search the web for %@ tickets · Tickets for this ride

## `Sources/Views/TripLineDiagram.swift`
- Views: `TripLineDiagram`
- Sichtbare Texte: Hide stops · Show stops

## `Sources/Views/TripView.swift`
- Views: `TripView`, `TripMap`, `StopTimeRow`, `LineDeparturesView`
- Sichtbare Texte: Track vehicle · Stop following · Follow on lock screen · Plan from this vehicle · Stops · From %@ to here · Route here · Route from here · Reminder set · Remind me to get off here · Departures · Line %@: route and timetable · Done · Saved line · Save line · No longer on the lock screen. · This departure has already left. · Follow it on the lock screen and in the Dynamic Island. · Live updates on the lock screen start 8 hours before. · Turn on Live Activities for Publit in Settings to follow it on the lock screen. · Reminder removed · We'll remind you at %@ to get off at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · Not departed yet · Arrived at %@ · At %@ · Between %@ and %@ · No live data for this trip. Position estimated from the timetable. · Position estimated from live stop times. · Estimated vehicle position · Pl. %@

## `Sources/Views/VehicleTrackingView.swift`
- Views: `VehicleTrackingView`
- Sichtbare Texte: Estimated vehicle position · Following vehicle · Follow vehicle · Arrived at %@ · Next stops

## `Sources/Views/WalkThereRow.swift`
- Views: `WalkThereRow`
- Sichtbare Texte: Walk there: %@ · %lld min walk · %@

## `Sources/Views/Wide/WideLayout.swift`
- Views: `WideMapCanvas`, `WideRoutesMap`

## `Sources/Views/WishesView.swift`
- Views: `WishesView`, `CommunityCard`, `CommunityTile`
- Sichtbare Texte: What should Publit do? · Details (optional) · Your e-mail (optional) · Send wish · Suggest a feature · Check the list first: if your idea is there, vote for it instead. · Your e-mail is not public: only Elija sees it, to ask what you mean. Deleted after 12 months at the latest. · Privacy policy · Most votes · Newest · Wishes not reachable · The wish list is not reachable right now. Please try again later. · Try again · No wishes yet · Be the first! · Wishes · No account and no tracking: a random ID on this device marks your votes. The wish list does not store addresses. · Also on publit.eu · Vote for %@ · Planned · In progress · Done · Thanks! Your wish is in. · Please describe the wish in at least 6 characters. · At most two links, please. · This e-mail address does not look right. Leave the field empty or check it, please. · This wish already exists – just vote for it. · Too many requests. Please wait a moment. · What's new in Publit · Continue · Publit is a community project · Vote for what comes next, or suggest your own idea. No account needed.

## `Sources/Views/YearReviewView.swift`
- Views: `YearReviewView`, `RollingFigure`, `YearDaysGrid`, `YearReviewPicture`
- Sichtbare Texte: Your %@ in review · Let's go · Done · Next · My %@ · Share · Year in review · Your %@ · Trip · Trips · Kilometres · Days with a trip · Distance · %@ times around the Earth · %@ of the way around the Earth · Longest trip · On board · on 1 day · on %lld days · Busiest month · %lld trips · Trips over time · Line of the year · 1 ride · %lld rides · By mode · %@ of your kilometres · When you travel · Countries · 1 country · %lld countries · 1 trip · Punctuality · of your arrivals on time · Lost to delays · CO₂ · CO₂ saved against the car · on public transport · Hours on board · Country · kg CO₂ saved

## `Watch/WatchDepartureTripView.swift`
- Views: `WatchDepartureTripView`
- Sichtbare Texte: Try again

## `Watch/WatchHomeView.swift`
- Views: `WatchHomeView`, `WatchLiveTile`
- Sichtbare Texte: Where to? · Nearby · Saved · Tickets · Live

## `Watch/WatchNearbyView.swift`
- Views: `WatchNearbyView`, `WatchDepartureRow`
- Sichtbare Texte: Nearby · Refresh · Updated %@ · Try again · now · min · Live

## `Watch/WatchPlanView.swift`
- Views: `WatchPlanView`, `WatchRouteRow`, `WatchPlaceChooser`, `WatchPlaceRow`
- Sichtbare Texte: Current location · Where to? · Plan · Refresh · Try again · Later connections · Search · No place found for “%@”. · Saved · From

## `Watch/WatchRoute.swift`
- Views: `WatchRouteView`, `WatchMessage`, `WatchCoverageNote`, `WatchCoverageMark`
- Sichtbare Texte: Not reliable here

## `Watch/WatchSavedView.swift`
- Views: `WatchSavedView`, `WatchSavedTripRow`, `WatchStopView`
- Sichtbare Texte: Upcoming trips · Stops · Places · Past trips · Saved · Live · Try again · Route here · Updated %@ · Save

## `Watch/WatchTicketsView.swift`
- Views: `WatchTicketsView`, `WatchTicketRow`, `WatchTicketView`, `WatchCodeView`, `WatchTicketDetails`
- Sichtbare Texte: Updated %@ · Tickets · Valid until %@ · Valid now · Valid from %@ · Expired · Ticket code · The code is on its way from your iPhone.

## `Watch/WatchTripMapView.swift`
- Views: `WatchTripMapView`
- Sichtbare Texte: Not reliable here · Trip overview · Map

## `Watch/WatchTripView.swift`
- Views: `WatchTripView`, `WatchTripOverview`, `WatchLegPage`
- Sichtbare Texte: Map · Tickets · Trip overview · End trip · Start trip · Remove · Save trip · Line %@: all stops and map · Cancelled · Live · Take exit %@ · +%lld min · Pl. %@ · Platform changed

## `Watch/WatchVehicleTripView.swift`
- Views: `WatchVehicleTripView`
- Sichtbare Texte: Try again · Stops · Map · Pl. %@ · Not departed yet · Arrived at %@ · At %@ · Between %@ and %@

## `Watch/WatchWhatsNew.swift`
- Views: `WatchWhatsNewRow`, `WatchWhatsNewList`
- Sichtbare Texte: What's new in Publit

## `Widgets/DeparturesWidget.swift`
- Views: `DeparturesWidgetView`
- App Intents: `DeparturesProvider`
- Widgets: `DeparturesWidget`
- Sichtbare Texte: Choose a stop · No departures soon

## `Widgets/PublitWidgets.swift`
- Views: `LineChip`, `PlatformChip`, `Countdown`, `StopsLeft`, `FamilyAdaptiveView`, `SmallActivityView`, `StepIcon`, `CueLabel`, `DelayText`, `TripProgressBar`, `VehicleRow`, `ActivityContent`, `LockScreenView`
- Widgets: `WatchTripLiveActivity`, `TripLiveActivity`
- Sichtbare Texte: Connection cancelled · Leave in · Departs in · Get off in · Arrive in · Show ticket · from %@

## `Widgets/ShortcutsWidget.swift`
- Views: `ShortcutsWidgetView`, `NearbyWidgetView`
- App Intents: `ShortcutsProvider`, `NearbyProvider`
- Widgets: `ShortcutsWidget`, `NearbyWidget`
- Sichtbare Texte: Route to %@ · Routes from here · Location needed · Departures nearby

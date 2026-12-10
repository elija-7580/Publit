# Funktions-Inventar (automatisch erzeugt)

> Nicht von Hand bearbeiten. Erzeugt von `scripts/feature_inventory.py` (CI: `features-doc.yml`).
> Die ausführliche Beschreibung steht in [FUNKTIONEN.md](FUNKTIONEN.md).

**358 Views, 11 App Intents, 5 Widgets in 133 Dateien.**

## `Sources/App/DesignSamples.swift`
- Views: `DesignSampleView`

## `Sources/App/PresentationSampleView.swift`
- Views: `PresentationSampleView`
- Sichtbare Texte: Departures · Alerts · Steps · Route · Trip · Active trip · Done

## `Sources/App/PublitApp.swift`
- Views: `RootView`, `AdaptiveTabs`
- Sichtbare Texte: Home tab · Map · Trips · Tickets · Profile · Done · Minimize · Choose a ticket · Choose a trip

## `Sources/Intents/PublitIntents.swift`
- Views: `DeparturesSnippet`, `StopsNearbySnippet`
- App Intents: `NextDeparturesIntent`, `StopsNearbyIntent`, `DeparturesNearbyIntent`, `GoHomeIntent`, `GoToWorkIntent`, `GoToPlaceIntent`, `ShowTicketIntent`
- Sichtbare Texte: Offline. Showing data from %@. · No departures from %@ in the next hour. · %@ to %@ · %@ is cancelled · %@ now · %@ in %lld min · At %@: %@. · Nearest stop: %@, %@ away. · No stops within %@.

## `Sources/Shared/DirectionLabel.swift`
- Views: `DirectionLabel`
- Sichtbare Texte: Towards · Circle line · Direction unavailable

## `Sources/Shared/OpenShortcutIntent.swift`
- App Intents: `OpenShortcutIntent`

## `Sources/Sherlane/SherlaneAccountScreen.swift`
- Views: `SherlaneAccountSettingsRow`, `SherlaneAccountScreen`, `SherlaneSyncStatusRow`, `SherlanePersonalInfoView`, `SherlaneSignInMethodsView`, `SherlaneChangePasswordView`, `SherlaneDeleteAccountView`
- Sichtbare Texte: Sherlane account · Signed in · trips, stops and tickets synced · Sign in or create an account (optional) · Synced with your account · Personal information · Google and Apple sign-in · Change password · Set password · Account · Sign out · Delete account · Syncing… · Couldn't sync just now · Synced %@ · Not synced yet · Try again · Sync now · Save · Linked · Not linked · At least 12 characters, with a capital letter, a digit and a symbol. · Cancel

## `Sources/Sherlane/SherlanePriceViews.swift`
- Views: `SherlanePriceSection`, `SherlaneTicketLineRow`
- Sichtbare Texte: Checking prices… · Try again · Prices · Prices from the operators' fare files and from staff, checked by Sherlane. Nothing is bought here. · No ticket is needed for this trip. · Price unknown · Total · This total is partial: some legs or tickets have no confirmed price. · There may be a cheaper set of tickets for this trip. · Prices as of %@ · Couldn't get the prices for this trip. · Free · Ticket · The price could not be checked just now. · Check this price: it has not been confirmed for a year. · Buy: %@

## `Sources/Sherlane/SherlaneRegisterView.swift`
- Views: `SherlaneRegisterView`
- Sichtbare Texte: First name · Last name · Email · Password · Your password needs: · Confirm password · The passwords do not match. · Create account · Account created · Continue · You can now log in. · Fill in every field. · Enter a valid email address. · At least 12 characters, with a capital letter, a digit and a symbol.

## `Sources/Sherlane/SherlaneShopView.swift`
- Views: `SherlaneShopView`
- Sichtbare Texte: From · Day · Where and when · Type a place and press return, then tap the place it means. · First name · Last name · Traveller · The name on the ticket. Needed before you order. · Search tickets · No tickets found for this trip. · Offers · Status · Booking · Problem · Check status again · Your order · This is a test order when the seller is a sandbox. · Shop · Order a test ticket · Enter your first and last name first.

## `Sources/Sherlane/SherlaneSignInView.swift`
- Views: `SherlaneAccountView`
- Sichtbare Texte: Sherlane account · Email · Password · Sign in · Create account · Continue with Google

## `Sources/Sherlane/SherlaneTicketViews.swift`
- Views: `SherlaneAiReadingSection`, `PassAccountSection`, `PassPasteTextView`
- Sichtbare Texte: Read tickets with AI · Reading tickets with AI is not offered right now. · Couldn't load this setting just now. · Tickets · On your Sherlane account · Not on your account yet · Read this ticket with AI · The file goes to your Sherlane account and is read by an AI service. You check what it read before it is saved. · Read pasted text with your account · Check what the AI read · Keep it as it is · The AI could not read this ticket. · Read again · Checked. It goes to your account with the next sync. · The AI is reading this ticket… · Stop waiting · This ticket's file is too large for your account. · The AI does not read this file. It stays as Publit read it. · Ticket text · Your Sherlane account reads the text. Nothing is saved until you check it, and the changes stay on this iPhone. · Read pasted text · Cancel · Read

## `Sources/Sherlane/SherlaneWalletViews.swift`
- Views: `SherlaneTicketsCard`, `SherlaneWalletScreen`, `SherlaneTicketView`
- Sichtbare Texte: Wallet and Sherlane tickets · Balance %@ · Shop · Search and order tickets from the sellers · Wallet · No wallet yet. It is made with your first top-up or purchase. · Balance · Held for orders · Available · No payments yet. · Payment history · The latest payments of your Sherlane wallet. · No tickets bought through Sherlane yet. · Bought tickets · Loading… · Try again · %1$@ – %2$@ · Valid until %@ · Valid from %@ · Ticket code · Reference · Status · Valid from · Valid until · Price · Sold by · Times are shown in this iPhone's time zone.

## `Sources/Sherlane/UsualRouteViews.swift`
- Views: `UsualRouteSaveSection`, `UsualRoutesSection`, `UsualRouteCard`, `UsualRoutesView`, `UsualRouteEditor`, `UsualDaysPicker`
- Sichtbare Texte: You can keep up to 10 usual routes. Delete one to save another. · Save as usual route · A route you ride again and again: Publit checks it before you leave and tells you what changed. · Edit usual routes · Usual routes · This route's time zone is not known, so it is not checked before you leave. · Checking… · The price could not be checked just now. · Try again · Checked %@ · No usual routes yet · Plan a route you ride often and choose Save as usual route at the end of it. · %1$lld of %2$lld. Kept on this iPhone; copied to your Sherlane account when you are signed in. · This usual route was deleted · New usual route · Usual route · Cancel · Save · Delete this usual route? · Delete · Repeat on a schedule · Leave at · Warn me about changes · Notifications are off for Publit. Turn them on in iOS Settings to be warned. · Schedule · The leave time is on the clock of %@. · Publit checks the route before you leave and at 20:00 the evening before, and tells you each change once. · On iPhone, checks run when iOS allows, usually near this time. · Delete usual route · Weekdays · Every day · Choose at least one day.

## `Sources/Tickets/PassSamples.swift`
- Views: `PassSampleView`

## `Sources/Tickets/Views/LogoPickerView.swift`
- Views: `LogoPickerView`
- Sichtbare Texte: Choose image · No logo · Logo · Cancel

## `Sources/Tickets/Views/PassArchiveView.swift`
- Views: `PassArchiveView`
- Sichtbare Texte: No archived tickets · Expired tickets move here a day after they end. They stay on this iPhone until you delete them. · Archive · Delete all archived tickets? · Delete archived tickets · Their copies and originals are removed from this iPhone. · More

## `Sources/Tickets/Views/PassCardView.swift`
- Views: `PassCardView`, `ValidityBadge`, `BarcodeView`
- Sichtbare Texte: From · Type · Via · Valid from · Valid until · Passenger · Class · Price · Shows the code full screen. · %@ code · No code found. Show the original instead. · No code · Valid now · From %@ · Expired

## `Sources/Tickets/Views/PassDetailView.swift`
- Views: `PassDetailView`, `FullScreenCodeView`
- Sichtbare Texte: Ticket deleted · Expired on %@ · Used on %@ · Times are in the ticket's time zone (%@). · Mark as used · Show original · Open the imported file · Plan around this ticket · Notes · Edit · Delete · More · Ticket image unavailable · Original ticket · Done · Delete this ticket? · Delete ticket · The copy and its original are removed from this iPhone. · Mark this ticket as used? · This can't be undone. On your Sherlane account the ticket is marked as used too. · %@ code

## `Sources/Tickets/Views/PassEditorView.swift`
- Views: `PassEditorView`
- Sichtbare Texte: Preview: %@ · Read on your iPhone. Check every detail before you save. · Assign fields on the ticket · Ticket · Title · Operator · Type · Route · From · Via · Validity · Valid from · Valid until · Details · Passenger · Class · None · Class %@ · Price · Ticket number · Look · Symbol · Notes · Check ticket · Edit ticket · Cancel · Save · Ticket could not be saved · Logo · Remove logo · Operator logo · Code · No code · Remove code · Use the %@ code · No code found on this page. Publit shows the original instead. · This code is shown exactly as on the original ticket. · Apple Wallet cannot show %@ codes. Publit can. · Only codes that stay the same work here. Codes that change every few seconds only work in the operator's app. · From ticket · The end date must not be before the start date. · Ticket already saved

## `Sources/Tickets/Views/PassImportView.swift`
- Views: `PassImportView`, `PagePicker`, `PDFPageChoice`
- Sichtbare Texte: Reading ticket… · This file could not be read. · Try another file · Cancel · The photo could not be loaded. · Photo or screenshot · PDF, image, Wallet pass, calendar or email file · Scan a paper ticket · Add ticket · Which page is the ticket? · Choose page · Page %lld

## `Sources/Tickets/Views/PassWalletView.swift`
- Views: `PassWalletView`, `PassCards`, `PassArchiveButton`
- Sichtbare Texte: Tickets · Add ticket · No current tickets · Archive · No tickets yet · Move back to tickets · Move to archive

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
- Sichtbare Texte: Waiting for your location… · No vehicles near you right now. · Pick the one you are sitting in. Positions are estimated, so yours may not be the nearest. · I'm already on board · Done · Next stop: %@ · %@ away · %lld min late · This vehicle's trip is not available right now. · This ride has ended.

## `Sources/Views/AppUpdateViews.swift`
- Views: `UpdateNeededView`
- Sichtbare Texte: Update available · Update · Not now · Publit %@ is ready to install. · A new version of Publit is ready to install. · Update needed · This version of Publit no longer works with our servers. Please update it to go on.

## `Sources/Views/AreaPlanViews.swift`
- Views: `AreaRadiusButton`, `AreaRadiusSheet`, `AreaMeetingRow`
- Sichtbare Texte: Within %lld km · Exact place · Start: %lld km · Destination: %lld km · Anywhere nearby · Destination · Start · Done

## `Sources/Views/BoardingViews.swift`
- Views: `BoardingLine`, `RouteFacts`, `RideDepartureTime`, `BoardingSteps`
- Sichtbare Texte: Walk to %@ · Board at %@ · Pl. %@ · → %@ · Get off at %@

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

## `Sources/Views/CompareRoutesMapView.swift`
- Views: `CompareRoutesMapView`
- Sichtbare Texte: Done · Show route

## `Sources/Views/Components/DepartureRow.swift`
- Views: `DepartureRow`
- Sichtbare Texte: Circle line · Direction unavailable · Cancelled · +%lld min · Pl. %@ · Next: %@ · Own timetable · Rail replacement bus · now · min · Towards %@ · at %@ · cancelled · live, %lld minutes late · live, on time · timetable time, no live data · platform %@

## `Sources/Views/Components/Design.swift`
- Views: `SignatureDot`, `InkProgress`, `Notice`, `NoticeBackground`, `InlineNotice`, `PlaceKeyRow`, `WhereToField`

## `Sources/Views/Components/DurationFigure.swift`
- Views: `DurationFigure`

## `Sources/Views/Components/HourBars.swift`
- Views: `HourBars`

## `Sources/Views/Components/LineBadge.swift`
- Views: `LineBadge`, `AttributionFooter`

## `Sources/Views/Components/LiveFreshnessLine.swift`
- Views: `LiveFreshnessLine`
- Sichtbare Texte: Tap to update now. · Live · updated just now · Live · updated %lld min ago · Timetable times · no live data · Not current · as of %@ · No connection · as of %@

## `Sources/Views/Components/LiveTripBar.swift`
- Views: `LiveTripBar`
- Sichtbare Texte: End trip · Start trip · Hide · Open trip · Live trip · min

## `Sources/Views/Components/LogoLoader.swift`
- Views: `LogoLoader`
- Sichtbare Texte: Loading…

## `Sources/Views/Components/MapHero.swift`
- Views: `MapHeroSpace`
- Sichtbare Texte: Map

## `Sources/Views/Components/ModeFilterBar.swift`
- Views: `ModeFilterBar`
- Sichtbare Texte: All · Filter by mode

## `Sources/Views/Components/NoticeViews.swift`
- Views: `StopNoticesSection`, `NoticeLoadFailedRow`, `NoticeGroupCard`, `AgencyNoticesLink`, `OperatorNameLabel`, `AgencyNoticesView`
- Sichtbare Texte: Alerts · Nearby · Try again · Opens this operator's notices · Done · No notices read · Publit doesn't read this agency's notices yet. · No notices · This agency's page was checked and has no notices from the last 60 days. · Only the newest notices are shown. · Couldn't load the notices

## `Sources/Views/Components/OfflineNote.swift`
- Views: `OfflineNote`

## `Sources/Views/Components/OfflinePackNote.swift`
- Views: `OfflinePackNote`, `DownloadProgress`
- Sichtbare Texte: Offline timetable from %@, no live data. · Try again · %@ of %@ · Cancel

## `Sources/Views/Components/OptionTiles.swift`
- Views: `OptionTile`

## `Sources/Views/Components/PlanOptionsTiles.swift`
- Views: `PlanOptionsRow`, `PlanOptionChip`, `PlanOptionTile`
- Sichtbare Texte: Filters

## `Sources/Views/Components/PlanQuickFilters.swift`
- Views: `PlanQuickFilterChips`
- Sichtbare Texte: Line %@ · Only routes with this line · Filters · Line, e.g. 4 or U3 · Show routes · Show all routes · Cancel · Plan lists only routes that ride this line. · Remove

## `Sources/Views/Components/RideBasisLine.swift`
- Views: `RideBasisLine`

## `Sources/Views/Components/RideFactsViews.swift`
- Views: `CrowdingRow`, `AiBadge`, `RideNoteRow`, `RideFactsBlock`, `RideFactsCompact`, `ReliabilitySection`
- Sichtbare Texte: As of %@ · From recorded live data

## `Sources/Views/Components/RouteStrip.swift`
- Views: `RouteStrip`, `RouteLineChips`, `RouteTimeStrip`, `RouteNoteLine`, `MoreRoutesButton`

## `Sources/Views/ConnectionGuideView.swift`
- Views: `ConnectionGuideView`, `ConnectionSymbols`, `ConnectionLegendRow`
- Sichtbare Texte: All rows use the same clock. Later departures start farther right. · The coloured blocks are rides. Thin grey sections are walking; dotted gaps are waiting between legs. · This is a comparison, not live progress. Check the departure times, line names and change warnings. · How to read connections · Ride · Walk · Wait · Time axis · Done

## `Sources/Views/DayOverviewView.swift`
- Views: `DayOverviewView`, `HourBars`, `DayRouteRow`
- Sichtbare Texte: No connections found for this day. · %lld connections · Could not load the connections. Try again in a moment. · Whole day · Done · Connections per hour · Live data

## `Sources/Views/DetectedRideView.swift`
- Views: `DetectedRideView`
- Sichtbare Texte: Riding now? · Not now · From %@ at %@ · Where do you get off? · Could not load this ride. Check your connection.

## `Sources/Views/ExitAdviceViews.swift`
- Views: `ExitAdviceRow`, `ExitAdviceLine`, `TrainPartGlyph`
- Sichtbare Texte: Your choice · Publit remembers this on this device. · Use Publit's suggestion · Not right?

## `Sources/Views/FareSection.swift`
- Views: `FareSection`, `RegionTicketRow`
- Sichtbare Texte: Fare estimate · Fare information · Fares and tickets: %@

## `Sources/Views/FavoritesView.swift`
- Views: `FavoritesView`, `PastTripsView`, `ShortcutSymbolMenu`, `SavedLineRow`, `SavedConnectionRow`
- Sichtbare Texte: Connections · Way back · Lines · Trips · Past trips · Upcoming trips · Save a route to see it here, add it to your calendar and get a reminder when to leave. · Plan again · Icon · At %@

## `Sources/Views/GoNowView.swift`
- Views: `GoNowView`
- Sichtbare Texte: From · Change · Later connections · From your location · from %@ · Route · Done

## `Sources/Views/HomeSavedViews.swift`
- Views: `SavedStopAlerts`, `SavedStopSections`, `UsualRoutesChangesSection`, `SavedPlacesSection`, `HiddenStopsView`, `ActiveTripSection`
- Sichtbare Texte: Couldn't load the notices for this stop. · Remove · No upcoming departures. · All departures · Usual routes · Change · Set %@ · Remove shortcut · Plans a route to %@ · Home · Work · Make a shortcut · Add shortcut · Saved places · Shortcuts are also on the Nearby screen, in widgets and in the Shortcuts app. · Last connection · No hidden stops. Hide one from its menu in Nearby (touch and hold the stop). · Show again · Hidden from Nearby only. Search, the map and routes still use them. · Hidden stops · Active trip

## `Sources/Views/ItineraryDetailView.swift`
- Views: `CompareMapView`, `ItineraryDetailView`, `RouteSummary`, `RouteMap`, `RouteMark`, `VehicleKindLine`, `LegRow`, `GetOffButton`, `StatusBanner`, `TimelineLegRow`, `TimelineEndRow`, `TimelineRail`, `LeaveHero`, `ViaPassageRow`
- Sichtbare Texte: Destination · Driving times are without traffic and parking. · Steps · Next one · Return trip · Routes back from the destination, leaving from the time you arrive. · Route · The connection could not be loaded. Check your connection and try again. · No later departure found. · Live · Cancelled · Rail replacement bus · Timetable · This trip is cancelled. · Pick up at %@ · Return at %@ · Rent in the provider's app · +%lld min · Platform %@ · Reminder set · Remind me to get off · We'll notify you at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · On time · Show on map · Line %@: all stops and map · Board at %@ · Get off at %@ · Service changes on this route · Go on another way · Take the next one · Change somewhere else · Arrive · Via %@

## `Sources/Views/LaunchSplash.swift`
- Views: `LaunchSplash`

## `Sources/Views/LegChangeView.swift`
- Views: `LegChangeView`, `LegChoiceRow`, `ShiftRouteSection`
- Sichtbare Texte: The ways to go on could not be loaded. Check your connection and try again. · Try again · No other way to go on from here. · Later · From %@, after %@ · The way up to here stays as it is. Only ways you can still reach are listed. · Go on another way · Cancel · Live data · Your route · On foot · Earlier · Same connection, another time · The same lines and changes, one departure earlier or later. · No earlier departure with the same lines found. · No later departure with the same lines found. · The connection could not be loaded. Check your connection and try again.

## `Sources/Views/LinesView.swift`
- Views: `LinesView`, `LineRefRow`, `LineDetailView`, `LineMap`, `LineStopRow`, `LineTimetableView`
- Sichtbare Texte: Saved lines · At %@ · Allow location access to see the lines around you, or search for a station. · No lines found nearby. · No lines for these modes. · No line nearby matches. Try a station below. · Stations · Lines · Line, destination or station · Direction · Towards %@ · %lld stops · Tap a stop for its timetable. · Vehicle positions are estimated from live departure times. · Done · Saved line · Save line · %@ to %@, next stop %@ · +%lld min · Day · No departures on this day. · %lld departures · Scheduled times. Live delays are on the departure board.

## `Sources/Views/LiveTripChanges.swift`
- Views: `NextChangeCard`, `LiveChangeRow`
- Sichtbare Texte: Pl. %@ · Stay on board · Safe change · Change should work · Risky change · Connection cancelled · Change at %@ no longer works · %@ to spare · Very tight change · Change at %@

## `Sources/Views/LiveTripView.swift`
- Views: `LiveTripView`, `GuideStopRow`, `ChangeDots`, `GuideMap`, `TurnCard`, `HeadingRow`, `PlatformChangeLabel`, `AlternativeRow`, `TilePager`
- Sichtbare Texte: Trip · No connections found. · You seem to be off the route. · Missed it? · Connection cancelled · Done · Faster · Trip overview · Route details · Board here · Show on map · Platform %@ · Walk faster to make it. · At the stop, Publit switches to the ride by itself. · In %@ · Directions · Get off at %@ · +%lld min · On time · Rail replacement bus · This trip is cancelled. · Next stop · in %@ · Line %@: all stops and map · You have arrived · Arrive at %@ · Destination in %@ · End trip · Show ticket · Map style · 3D terrain and buildings · More · Turn off spoken directions · Turn on spoken directions · Backup: %@ at %@ · Your change at %@ may not work. · Your change at %@ may not work (%lld %%). · Departs in %lld min · Departs now · Departed %@ · Board at %@ · Now at %@ · Next: %@ · Take %@ towards %@ · Take %@ · Get off here · Pl. %@ · Stop turning the map · Turn the map with you · Back to now · Follow my location · No compass: the arrow has north at the top. · Platform changed (was %@) · Your trip: arrive %@ · Looking for the next connection… · No other connection found right now. · Fewer connections · Other connections · New route from here · Walk · Arrive %@ · Switch · Switch to this connection · Change at %@ · now

## `Sources/Views/LostTimeSection.swift`
- Views: `LostTimeSection`
- Sichtbare Texte: This month · This year · All time · Your delays appear here once a trip with live times has arrived. · Late arrivals: %lld of %lld · Longest delay: %@ · %lld× late · Lost time · Reset lost time · Reset lost time? · Cancel

## `Sources/Views/Map/DisruptionMarks.swift`
- Views: `DisruptionSign`
- Sichtbare Texte: Disruption at %@: %@

## `Sources/Views/Map/VehicleIconArt.swift`
- Views: `VehicleIconStrip`

## `Sources/Views/Map/YouAreHere.swift`
- Views: `HeadingDot`

## `Sources/Views/MapPlannerLayer.swift`
- Views: `MapPlannerLayer`
- Sichtbare Texte: Close planner · Swap · Where to? · not set · Via · Remove via · Depart · Arrive · Last · When · Arrive by · Day · Depart at · Now · Add stop · Search routes · Last connection · No station found near “%@”.

## `Sources/Views/NearbyMap.swift`
- Views: `NearbyMap`

## `Sources/Views/NearbyStopSearch.swift`
- Views: `NearbyStopSearch`
- Sichtbare Texte: Remove · No matches. · Departures at a stop · No station found near “%@”.

## `Sources/Views/NearbyView.swift`
- Views: `NearbyView`, `StopGroupHeader`, `StopDeparturesView`, `LineAtStopRow`
- Sichtbare Texte: Home tab · Station map · Location is off · Allow location access in Settings to see departures near you. Trip planning works without it. · Open Settings · Departures unavailable · No departures for these modes · Show all modes · No departures nearby · No departures within 5 km. The station map shows stops further away. · Couldn't refresh. Times may be out of date. · %lld more stops: %@ · Show normally · Hidden stops (%lld) · Route here · Hide this stop · All departures · Show %@ less · Where to now? Route from your location · I'm already on board · Next trip: %@ · Next appointment: %@ · Here · %lld min · Departures · Lines · Platforms · Towards %@ · Route from here · Share departures · No upcoming departures. · Saved line · Save line · Edit in OpenStreetMap · Wrong platforms, stairs or entrances? Fix them with your own OpenStreetMap account. It helps every map, Publit too. · Done · Save · Couldn't load the notices for this stop. · Direction unavailable · Next: %@ · Platform %@ · now

## `Sources/Views/OfflineMapsView.swift`
- Views: `OfflineMapsView`, `OfflinePackRow`
- Sichtbare Texte: Space used: %@ · Offline maps are used only when your phone has no connection. They show the map and the timetable, never live times. · On iPhone, an offline map brings the country's timetable; the map itself needs a connection. · Couldn't load the offline maps · Try again · No offline maps yet · Offline maps are not available yet. · Offline maps · Delete the offline map of %@? · Delete · Cancel · The list of offline maps could not be loaded. · Timetable %@ · Built %@ · Download · Update · Downloaded · Not available yet

## `Sources/Views/OnboardingView.swift`
- Views: `OnboardingView`
- Sichtbare Texte: Page %lld of %lld · Welcome to Publit · Skip · Continue · Show me around · Public transport, without the noise. · Departures near you, routes wherever you go and a guide until you get off. No ads, no account, no tracking. · Tour · A quick tour · One minute, right in the app: Publit points at the important places and you try them out. Skip it any time.

## `Sources/Views/OnBoardPlanView.swift`
- Views: `OnBoardPlanView`
- Sichtbare Texte: Where to? · Routes start with this ride: stay on, or change at a stop still ahead. Idea: BudapestGO (BKK Budapest). · Plan from this vehicle · Done · On board %@ · Now at %@ · Next stop: %@, in %lld min · This ride has ended. · No connections found.

## `Sources/Views/OwnTimetablesView.swift`
- Views: `OwnTimetablesView`, `OwnFeedRow`
- Sichtbare Texte: Reading timetable… · Own timetables · Import a .zip file · Add a timetable · A GTFS timetable as a .zip file of up to 50 MB, from Files. Publit reads it on this iPhone; it is not sent anywhere. · No own timetables yet. · Delete · Your timetables · Stops: %lld · Lines: %lld · Trips: %lld · Valid %@ – %@ · This timetable has run out.

## `Sources/Views/PlaceSearchView.swift`
- Views: `PlaceSearchView`, `PlaceHitRow`, `PlaceLabel`, `CategoryIcon`
- Sichtbare Texte: Cancel · Current location · Choose on map · From your calendar · Saved · No matches. · from %@ · Remove · Clear history · Recently searched · Save · Show on map

## `Sources/Views/PlanStartSections.swift`
- Views: `PlanStartSections`, `PlanModeTiles`
- Sichtbare Texte: Change · Remove · Home and Work · Way back · Connections · Transit

## `Sources/Views/PlanView.swift`
- Views: `PlanView`, `DayChip`, `JourneyRail`, `ItineraryRow`, `TimelineBar`
- Sichtbare Texte: Swap · Depart · Arrive · Last · When · Arrive by · Day · Depart at · Now · The latest you can leave and still get there tonight. · Search routes · Last connection: %@ · Recommended: %@ · Whole day · Map · Routes · Plan · Via · Remove via · Stay · Move up · Move down · Add stop · Plan in sections · Plan each part separately · No station found near “%@”. · Where to? · not set · Earlier connections · Before %@ · Later connections were searched too. Try another time, or show all routes. · Show all routes · Couldn't check the prices of these routes. · Try again · Later connections · After %@ · Updated %@ · Walk all the way · Cancelled · Change at %@ may be tight · Change at %@: %lld %% chance · Service changes on this route · Departed · Live data · Fare estimate: %@

## `Sources/Views/ProblemReportView.swift`
- Views: `ProblemReportView`
- Sichtbare Texte: Send crash report? · Send · Don't send · Message sent · Thank you. We read every message. · Done · Report a problem · Cancel · What went wrong? · Tell us what went wrong. Publit adds its version; no email or account is sent. · Try again · On GitHub (account needed) · Your message wasn't sent. Please try again.

## `Sources/Views/ProfileTabView.swift`
- Views: `ProfileTabView`
- Sichtbare Texte: Profile · Sign in or create an account · Optional. Everything here works without an account. · An account adds a wallet and keeps your saved trips, stops, usual routes and tickets on every phone you sign in on. · Saved stops · Saved trips · Tickets · Offline maps · On this iPhone · Saved on this iPhone only, unless you sign in. · Synced with your account · Wallet · Personal information · Account · Sign out · Delete account · Report a problem · Version · About

## `Sources/Views/PublitLogo.swift`
- Views: `PublitLogo`, `PublitAppIcon`

## `Sources/Views/RecentSearchesSection.swift`
- Views: `RecentSearchesSection`
- Sichtbare Texte: from %@ · Remove · Clear history · Recently searched · Cancel

## `Sources/Views/ReleaseStoryDemos.swift`
- Views: `StoryLineBadge`, `LiveTilesDemo`, `RouteTilesDemo`, `CityBusesDemo`, `LineColoursDemo`
- Sichtbare Texte: Ride · Get off at %@ · Change at %@ · Platform %@ · %lld min · Train · Tram · Bus · Fewer changes · Less walking · Metro · No timetable data

## `Sources/Views/ReleaseStoryView.swift`
- Views: `ReleaseStoryView`, `StoryChip`, `StoryStat`, `StoryDemo`, `TypingDemo`, `BeforeAfterDemo`, `NearbyMapDemo`, `CompassDemo`, `TicketsDemo`, `FlowChips`, `GetOffDemo`, `SectionsDemo`, `EuropeDemo`, `LiveGlanceDemo`, `DaysDemo`, `TilesDemo`, `RadiusDemo`, `LiveRadiusDemo`, `BoardingDemo`, `CyclingSpeedDemo`, `LastConnectionDemo`, `PlacesDemo`
- Sichtbare Texte: Page %lld of %lld · What's new in %@ · Close · Back · Try it · Continue · Let's go · Next · new things · bugs fixed · asked by you · Also new · %lld bugs fixed · Also fixed · And many smaller ones. Thanks to everyone who reported them. · Publit is a community project · What should come next? · You asked · Testers asked · New · Your address, found. · Search where your thumb is. · Now · Before · Search routes · Direction · Left · Ahead · Right · Next stop: %@. Get ready to get off. · Overnight · Stop in between · Be there by · Add a stop in between · Live · updated just now · Platform %@ · Route options · All modes · Anywhere nearby · Destination: %lld km · Exact place · Plan in sections · Get off at %@ · %@ from %@ · Live around you · Get off at %@ · %@ from here · Board at the back · Board at the front · Your choice · Closest to your next train · Not right? · Your cycling speed · From Apple Health · %lld min · Last connection · Nearby · Search · Live trip

## `Sources/Views/RideCheckRow.swift`
- Views: `RideCheckRow`
- Sichtbare Texte: I'm on this vehicle · Plan from this vehicle · The vehicle's trip could not be loaded. · Dismiss

## `Sources/Views/RideDetectionSettings.swift`
- Views: `RideDetectionSettingsSection`
- Sichtbare Texte: Detect rides automatically · Location is not set to “Always”: Publit checks only when you open it. · To find the ride, Publit asks the timetable server for departures near a rounded position (about 100 m), as for Nearby.

## `Sources/Views/RideGlanceCard.swift`
- Views: `RideGlanceCard`
- Sichtbare Texte: Next stop · Board at %@ · Now at %@ · Next: %@

## `Sources/Views/RouteMapFocus.swift`
- Views: `ChangePointMark`, `RouteMapScreen`, `RouteStepCard`
- Sichtbare Texte: Board at %@ · Trip overview · Done · Step %lld of %lld · Whole route · Get off at %@ · From %@ · Start

## `Sources/Views/RouteOptionsView.swift`
- Views: `RouteOptionsView`, `RouteOptionsButton`, `StreetComparisonSection`, `FirstMilePicker`, `OwnTicketsView`
- Sichtbare Texte: Without long-distance trains · Without long-distance buses · Transport modes · To the first stop · Park & Ride searches take longer. · Changes · Walk to and from stops · %lld min · Step-free · Bike on board · Shared bikes and e-scooters · Compare with walking, cycling and driving · None · My tickets · Smart routing · Your %@ is saved in Tickets. · Route options · Reset · Done · All modes · Other ways · Driving times are without traffic and parking. · About as fast · %@ faster · %@ slower · %@ · %@ · Saved in Tickets

## `Sources/Views/RunSwitchRow.swift`
- Views: `RunSwitchRow`
- Sichtbare Texte: Back to the planned connection

## `Sources/Views/SavedDockViews.swift`
- Views: `SavedDockSections`, `SavedDockCard`, `DockStarButton`
- Sichtbare Texte: Remove saved dock · This dock is no longer on the map. · Remove · Couldn't load this dock. · Try again · Now · Couldn't save this dock. Try again. · You can save up to %lld docks. Remove one first.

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
- Sichtbare Texte: Depart at · Now · Depart · Add a stop in between · Each section starts when the one before has arrived, plus the time you stay. · Hold a place and drag it to change the order. · Plan in sections · Reverse journey · Your section plans · %lld days · Fare estimate: %@ · %@ at stops · Choose a place for each stop. · Section %lld: the kept connection can no longer be reached. · Section %lld has no way yet. · Too late at %@ · Show route

## `Sources/Views/ServiceAlertsView.swift`
- Views: `ServiceAlertRow`, `ServiceAlertsView`
- Sichtbare Texte: Show fewer alerts · Show all alerts (%lld)

## `Sources/Views/SettingsView.swift`
- Views: `SettingsView`, `SettingsButton`
- Sichtbare Texte: What's new in Publit · Take the tour · Report a problem · Community · No settings match your search. · Search settings · Settings · Done · Map · Home · Home tab · Start screen · A saved stop · Stop · General · Save a stop with the star on its departures first. · Publit opens with this stop's departures; Done goes on to Nearby. · Tickets tab · Tab bar · Without the tab, your tickets are in Settings → Tickets. · Usual routes · Get-off alert · Wrong vehicle and missed stop · Estimate the position underground · Started trips · Get-off alert: a notification with sound before your stop, so you know when to get off. · Travel preferences · Show connection timelines · How to read connections · Nearby · Map style · Points of interest · Lines · Vehicles · Vehicles as icons · Lines when zoomed out · Vehicles when zoomed out · Bikes and scooters · Open directions in · Platform map · Departures by platform · Change guide · Stations · Show less in Nearby · Stops served only by these move below the others, folded into one row. Routes still use them. · No hidden stops. Hide one from its menu in Nearby (touch and hold the stop). · Show again · Hidden stops · Hidden from Nearby only. Search, the map and routes still use them. · Tickets · My tickets · Ticket apps per operator · Tickets on Apple Watch · Apple Watch · Disruptions on saved lines · Notifications · Sync with iCloud · A ticket's original (PDF or photo) stays on the device you added it on; its details and code come along. · Own timetables · Offline maps · Export my data · Data · Times marked live come from the operator's real-time feed; all others are timetable times. · Send crash reports · Freezes · Failed requests · Crashes and unexpected exits · No problems recorded · Share diagnostics · Delete diagnostics · Diagnostics · Public transport, without the noise. · Version · About · Publit is open source (MIT). No account, no ads, no tracking. Saved places, trips and tickets stay on this device. · Publit is open source (MIT). No account, no ads, no tracking. Saved places and trips stay on this device.

## `Sources/Views/SharedRouteView.swift`
- Views: `SharedRouteView`
- Sichtbare Texte: This route could not be loaded. · It may be too old or no longer in the timetable. You can search for it again. · Search this route

## `Sources/Views/SmartRoutingViews.swift`
- Views: `RouteTagLine`, `SmartChangesSection`, `ChangeChanceRow`, `SmartRoutingSettingsSection`
- Sichtbare Texte: Last connection · Recommended · No change: nothing to miss · Smart routing · Changes · Feels like %@: waiting, walking and changes count more than riding. · Based on %lld past trips · At least, from recorded runs · Estimate · Same vehicle continues · Stay on board · Safe change · Change should work · Risky change · %@ to spare · Very tight change · Change at %@ · Traffic on the road: the bus may be up to %lld min late (estimate) · Arrive %@ · still makes the next change · If missed: %@ at %@ · No backup found if you miss it. · Faster · Fewer changes · A change counts like %lld extra minutes. · Extra time for changes · None · +%lld min · Use my walking speed · From Apple Health · Your walking speed · From the step counter · Not enough walking measured yet. · Use my cycling speed · From your bike rides in Apple Health · Your cycling speed · No bike rides found in Apple Health yet. · Avoid steep walks · Road traffic for buses · Learn from my choices · Learn from my trips · Learned from %lld changes. Stays on this iPhone. · How long your changes take, from your started trips. Stays on this iPhone. · Change alerts · Reset learned preferences

## `Sources/Views/StationMapView.swift`
- Views: `StationMapView`, `MapLayersSheet`, `MapPlaceView`, `NoticeEffectView`, `MapSelectionView`, `RentalDetailView`, `VehicleTripView`
- Sichtbare Texte: Stations could not be loaded. · Live layer unavailable. Stations still work. · Notices could not be loaded. · My location · Where to? · Departures nearby · Updating live layer… · Stations · Search places, sights and stops · Done · Close · Search this area · Zoom in to see stations · Zoom in to see lines and vehicles · Not all notices are shown. Zoom in to see more. · Map layers · Find nearby · All %@ in this area · No places found · 3D terrain and buildings · Places of interest · Traffic · Map · Vehicles · Vehicles as icons · Bikes and scooters · Notices · On the map · Satellite maps load more data. In 3D, tilt the map with two fingers. · Distance · On foot · %lld min · Route here · Route from here · Departures · Provider · Available now · Open in the provider's app · Renting needs the provider's app and an account there. · Towards %@ · Live position · Position from the timetable · %lld min late · Plan from this vehicle · Next stops · Line %@: route and timetable · This vehicle's trip is not available right now.

## `Sources/Views/StationViews.swift`
- Views: `StopMap`, `PlatformChipsSection`, `PlatformMapSection`, `PlatformPin`, `PlatformSummaryRow`, `FlowLines`, `PlatformHeaderRow`, `ChangeGuideCard`
- Sichtbare Texte: All · Platforms · Next: %@ · Get off here · Board here · Same platform · %@ walk · Step-free · With stairs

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
- Sichtbare Texte: Change at %@ · Connection cancelled · Change at %@ no longer works · %@ to spare · Very tight change · Platform %@ · %@ walk · Live · Platform changed (was %@)

## `Sources/Views/TripActions.swift`
- Views: `TripActionsSection`, `TripActionBar`, `TripTicketSections`, `TicketSection`, `UnknownTicketShopRow`, `RideTicketButton`, `TicketCardButton`
- Sichtbare Texte: End trip · Saved · Save trip · Add to Calendar · The calendar entry links back to this trip with its live status. · Share arrival · Share trip · Reminder on · Leave reminder · Trip ended · Allow notifications for Publit in Settings. · This trip starts now. · We'll remind you at %@. · Follow it on the lock screen. · Live updates on the lock screen start 8 hours before. · Turn on Live Activities for Publit in Settings to follow it on the lock screen. · Tickets · Ticket links open the official shop of each operator or network. · Add ticket for this trip · My tickets · Publit does not know the ticket shop for %@ yet. · Search the web for %@ tickets · Tickets for this ride

## `Sources/Views/TripLineDiagram.swift`
- Views: `TripLineDiagram`
- Sichtbare Texte: Hide stops · Show stops · Pl. %@

## `Sources/Views/TripView.swift`
- Views: `TripView`, `TripMap`, `StopTimeRow`, `LineDeparturesView`
- Sichtbare Texte: Track vehicle · Plan from this vehicle · Stops · From %@ to here · Route here · Route from here · Reminder set · Remind me to get off here · Departures · Show on map · Line %@: route and timetable · Done · Saved line · Save line · Reminder removed · We'll remind you at %@ to get off at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · Not departed yet · Arrived at %@ · At %@ · Between %@ and %@ · No live data for this trip. Position estimated from the timetable. · Position estimated from live stop times. · Estimated vehicle position · Pl. %@

## `Sources/Views/VehicleTrackingView.swift`
- Views: `VehicleTrackingView`
- Sichtbare Texte: Estimated vehicle position · Following vehicle · Follow vehicle · Arrived at %@ · Next stops

## `Sources/Views/WalkThereRow.swift`
- Views: `WalkThereRow`
- Sichtbare Texte: Walk there: %@ · %lld min walk · %@

## `Sources/Views/Wide/WideLayout.swift`
- Views: `WideMapCanvas`, `WideRoutesMap`

## `Sources/Views/WishesView.swift`
- Views: `CommunityCard`, `CommunityTile`
- Sichtbare Texte: Done · What's new in Publit · Continue · Publit is a community project · Vote for what comes next, or suggest your own idea. No account needed.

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
- Views: `WatchRouteView`, `WatchMessage`

## `Watch/WatchSavedView.swift`
- Views: `WatchSavedView`, `WatchSavedTripRow`, `WatchStopView`
- Sichtbare Texte: Upcoming trips · Stops · Places · Past trips · Saved · Live · Try again · Route here · Updated %@ · Save

## `Watch/WatchTicketsView.swift`
- Views: `WatchTicketsView`, `WatchTicketRow`, `WatchTicketView`, `WatchCodeView`, `WatchTicketDetails`
- Sichtbare Texte: Updated %@ · Tickets · Valid until %@ · Valid now · Valid from %@ · Expired · Ticket code · The code is on its way from your iPhone.

## `Watch/WatchTripMapView.swift`
- Views: `WatchTripMapView`, `StopSymbol`
- Sichtbare Texte: Trip overview · Map

## `Watch/WatchTripView.swift`
- Views: `WatchTripView`, `WatchTripOverview`, `WatchLegPage`
- Sichtbare Texte: Map · Tickets · Trip overview · End trip · Start trip · Remove · Save trip · Line %@: all stops and map · Cancelled · Live · +%lld min · Pl. %@ · Platform changed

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
- Views: `LineChip`, `PlatformChip`, `Countdown`, `FamilyAdaptiveView`, `SmallActivityView`, `StepIcon`, `CueLabel`, `DelayText`, `TripProgressBar`, `VehicleRow`, `ActivityContent`, `LockScreenView`
- Widgets: `WatchTripLiveActivity`, `TripLiveActivity`
- Sichtbare Texte: Leave in · Departs in · Get off in · Arrive in · Show ticket · from %@

## `Widgets/ShortcutsWidget.swift`
- Views: `ShortcutsWidgetView`, `NearbyWidgetView`
- App Intents: `ShortcutsProvider`, `NearbyProvider`
- Widgets: `ShortcutsWidget`, `NearbyWidget`
- Sichtbare Texte: Route to %@ · Routes from here · Location needed · Departures nearby

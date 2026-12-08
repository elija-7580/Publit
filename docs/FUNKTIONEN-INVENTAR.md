# Funktions-Inventar (automatisch erzeugt)

> Nicht von Hand bearbeiten. Erzeugt von `scripts/feature_inventory.py` (CI: `features-doc.yml`).
> Die ausführliche Beschreibung steht in [FUNKTIONEN.md](FUNKTIONEN.md).

**327 Views, 11 App Intents, 5 Widgets in 134 Dateien.**

## `ios/Sources/Account/AccountViews.swift`
- Views: `SherlaneAccountView`
- Sichtbare Texte: Sherlane account · Sign in · Create account · Email · Name · Password · Your tickets and saved places stay with your account on every phone you sign in on. · Continue with Google · Something went wrong. Please try again. · Could not reach the server. · An account with this address already exists. Sign in another way. · That address is not verified with the sign-in provider.

## `ios/Sources/App/DesignSamples.swift`
- Views: `DesignSampleView`

## `ios/Sources/App/PresentationSampleView.swift`
- Views: `PresentationSampleView`
- Sichtbare Texte: Departures · Alerts · Steps · Route · Trip · Active trip · Done

## `ios/Sources/App/PublitApp.swift`
- Views: `RootView`, `AdaptiveTabs`, `PlanCover`
- Sichtbare Texte: This version of Publit is no longer supported. Update to keep using it. · A new version of Publit is available. · Home · Trips · Map · Tickets · Profile · Done · Minimize · Choose a stop or trip · Choose a trip · Choose a ticket · Choose a setting

## `ios/Sources/Intents/PublitIntents.swift`
- Views: `DeparturesSnippet`, `StopsNearbySnippet`
- App Intents: `NextDeparturesIntent`, `StopsNearbyIntent`, `DeparturesNearbyIntent`, `GoHomeIntent`, `GoToWorkIntent`, `GoToPlaceIntent`, `ShowTicketIntent`
- Sichtbare Texte: Offline. Showing data from %@. · No departures from %@ in the next hour. · %@ to %@ · %@ is cancelled · %@ now · %@ in %lld min · At %@: %@. · Nearest stop: %@, %@ away. · No stops within %@.

## `ios/Sources/Shared/DirectionLabel.swift`
- Views: `DirectionLabel`
- Sichtbare Texte: Towards · Circle line · Direction unavailable

## `ios/Sources/Shared/OpenShortcutIntent.swift`
- App Intents: `OpenShortcutIntent`

## `ios/Sources/Sherlane/SherlaneFeedbackSheet.swift`
- Views: `SherlaneFeedbackSheet`
- Sichtbare Texte: Station · What is wrong? · Send · Feedback · Cancel · Thank you. Your feedback was sent. · Couldn't send your feedback. Try again.

## `ios/Sources/Sherlane/SherlaneImportView.swift`
- Views: `SherlaneImportView`
- Sichtbare Texte: Choose a photo · Choose a PDF · The file goes to Publit's server to be read. Nothing becomes a ticket until you save it. · Import a ticket · Close · Couldn't open that file. · Let AI read your tickets? · Allow · Not now · Publit sends this file to an AI reader once, to fill in the fields. You check them before anything is saved. · Uploading… · An AI is reading your ticket. This can take a minute. · Ticket · Route · From · No details could be read from this file. · What was read · Check these. Nothing is saved until you tap Save ticket. · Save ticket · Saving… · Ticket saved. Open Tickets to see it. · Couldn't save your answer. Try again. · We could not read this ticket. Try a clearer photo. · The reading is still running. Open Import again in a few minutes.

## `ios/Sources/Sherlane/SherlaneShopView.swift`
- Views: `SherlaneShopView`
- Sichtbare Texte: From · Day · Where and when · Type a place and press return, then tap the place it means. · First name · Last name · Traveller · The name on the ticket. Needed before you order. · Search tickets · No tickets found for this trip. · Offers · Status · Booking · Problem · Check status again · Your order · This is a test order when the seller is a sandbox. · Shop · Order a test ticket · Enter your first and last name first.

## `ios/Sources/Sherlane/SherlaneTripPricesView.swift`
- Views: `SherlaneTripPricesView`
- Sichtbare Texte: Couldn't get the prices for this trip. · Try again · Tickets and prices · Tickets · No ticket is needed for this trip. · Total · Prices as of %@ · Free · Price unknown · Price unknown: the price could not be checked just now. · Check this price: it has not been confirmed for a year. · Buy: %@ · This total is partial: some legs or tickets have no confirmed price.

## `ios/Sources/Sherlane/SherlaneUsualCreateView.swift`
- Views: `SherlaneUsualCreateView`
- Sichtbare Texte: Sign in to make a usual route. · Runs on · Hour · Minute · Usually leave at · Times are in %@, where the trip starts. · Check before leaving · %lld minutes · Notify me of changes · Publit checks the route before you leave and the evening before, and tells you of a change. · Usual route · Cancel · Save · Check the days and the time.

## `ios/Sources/Sherlane/SherlaneUsualRoutesView.swift`
- Views: `SherlaneUsualRoutesView`, `SherlaneUsualRouteEditor`
- Sichtbare Texte: No usual routes yet. · Usual routes · Couldn't load your usual routes. · Couldn't delete this usual route. · %@ · %@ · checked %lld min before · Days · Leave at · Check before leaving · %lld min · Notify me about changes · Save · Choose at least one day. · Couldn't save this usual route.

## `ios/Sources/Tickets/PassSamples.swift`
- Views: `PassSampleView`

## `ios/Sources/Tickets/Views/LogoPickerView.swift`
- Views: `LogoPickerView`
- Sichtbare Texte: Choose image · No logo · Choose an image from Photos. Only the image stays on your iPhone; without one, the ticket shows the operator's symbol. · Logo · Cancel

## `ios/Sources/Tickets/Views/PassArchiveView.swift`
- Views: `PassArchiveView`
- Sichtbare Texte: No archived tickets · Expired tickets move here a day after they end. They stay on this iPhone until you delete them. · Archive · Delete all archived tickets? · Delete archived tickets · Their copies and originals are removed from this iPhone. · More

## `ios/Sources/Tickets/Views/PassCardView.swift`
- Views: `PassCardView`, `ValidityBadge`, `BarcodeView`
- Sichtbare Texte: From · Type · Via · Valid from · Valid until · Passenger · Class · Price · Shows the code full screen. · %@ code · No code found. Show the original instead. · No code · Valid now · From %@ · Expired

## `ios/Sources/Tickets/Views/PassDetailView.swift`
- Views: `PassDetailView`, `FullScreenCodeView`
- Sichtbare Texte: Ticket deleted · Expired on %@ · Updated %@ · Updates automatically · Show original · Plan around this ticket · Notes · Edit · Delete · More · Ticket image unavailable · Original ticket · Done · Delete this ticket? · Delete ticket · The copy and its original are removed from this iPhone. · %@ code

## `ios/Sources/Tickets/Views/PassEditorView.swift`
- Views: `PassEditorView`
- Sichtbare Texte: Preview: %@ · Read on your iPhone. Check every detail before you save. · Assign fields on the ticket · Ticket · Title · Operator · Type · Route · From · Via · Validity · Valid from · Valid until · Details · Passenger · Class · None · Class %@ · Price · Ticket number · Look · Symbol · Notes · Check ticket · Edit ticket · Cancel · Save · Ticket could not be saved · Logo · Remove logo · Operator logo · Code · No code · Remove code · Use the %@ code · No code found on this page. Publit shows the original instead. · This code is shown exactly as on the original ticket. · Apple Wallet cannot show %@ codes. Publit can. · Only codes that stay the same work here. Codes that change every few seconds only work in the operator's app. · From ticket · The end date must not be before the start date. · Ticket already saved

## `ios/Sources/Tickets/Views/PassImportView.swift`
- Views: `PassImportView`, `PagePicker`, `PDFPageChoice`
- Sichtbare Texte: Reading ticket… · This file could not be read. · Try another file · Cancel · The photo could not be loaded. · Photo or screenshot · PDF, image or Wallet pass · Scan a paper ticket · Add ticket · Which page is the ticket? · Choose page · Page %lld

## `ios/Sources/Tickets/Views/PassWalletView.swift`
- Views: `PassWalletView`, `WalletFilterSheet`, `PassCards`, `PassArchiveButton`
- Sichtbare Texte: My tickets · Add ticket · Import a ticket · No tickets match · No current tickets · Archive · Filter · No tickets yet · Kind · All · Sort · Valid from · Date added · Name · Reset · Done · Move back to tickets · Move to archive

## `ios/Sources/Tickets/Views/TicketFieldMapper.swift`
- Views: `TicketFieldMapper`, `TicketFieldAssignSheet`
- Sichtbare Texte: Tap a text on the ticket and choose what it is. · Reading ticket… · No text found on this page. · This file could not be read. · Assign fields on the ticket · Done · Text · Ticket · Cancel · No date found in this text.

## `ios/Sources/Tickets/Views/TicketReadingCards.swift`
- Views: `TicketReadingCards`
- Sichtbare Texte: Your ticket is ready to check · Read by AI, check it before you travel · We couldn't read your ticket · Couldn't start the reading again. · Read again · Dismiss

## `ios/Sources/Tickets/Views/TicketRoutePlanView.swift`
- Views: `TicketRoutePlanView`
- Sichtbare Texte: Stations not found · Publit could not find the stations of this ticket. Check From and To on the ticket, or plan in sections yourself. · Finding the stations… · Plan around this ticket

## `ios/Sources/Tickets/Views/TicketsTabView.swift`
- Views: `TicketsTabView`
- Sichtbare Texte: Tickets or Shop · My tickets · Shop

## `ios/Sources/Tickets/Views/TripPassesView.swift`
- Views: `TripPassesView`, `TripPassSection`
- Sichtbare Texte: No ticket for this trip · Add ticket · Tickets · Show ticket · Done · Default ticket · All tickets · Add ticket for this trip

## `ios/Sources/Tickets/Views/ZoomableDocumentView.swift`
- Views: `ZoomableDocumentView`
- Sichtbare Texte: Original ticket

## `ios/Sources/Util/PendingCrashReport.swift`
- Views: `PendingCrashReportSheet`
- Sichtbare Texte: Send a crash report so we can fix it? You can read it first. · Publit closed unexpectedly · Don't send · Send · Couldn't send the report. We'll ask again next time.

## `ios/Sources/Views/AboardView.swift`
- Views: `AboardView`
- Sichtbare Texte: Waiting for your location… · Couldn't load live vehicles · Try again · No live vehicles here right now · Pick the one you are sitting in. Positions are estimated, so yours may not be the nearest. · I'm already on board · Done · Next stop: %@ · %@ away · %lld min late · The map did not say which vehicle this is, so its ride cannot be opened. · This ride has ended.

## `ios/Sources/Views/AboutPublitView.swift`
- Views: `AboutSections`, `AboutPublitView`
- Sichtbare Texte: Public transport, without the noise. · Version · About · Publit is open source (MIT). No account, no ads, no tracking. Saved places, trips and tickets stay on this device. · Publit is open source (MIT). No account, no ads, no tracking. Saved places and trips stay on this device. · Data sources · About and data sources

## `ios/Sources/Views/AreaPlanViews.swift`
- Views: `AreaRadiusButton`, `AreaRadiusSheet`, `AreaMeetingRow`
- Sichtbare Texte: Within %lld km · Exact place · Start: %lld km · Destination: %lld km · Anywhere nearby · Destination · Start · Done

## `ios/Sources/Views/BoardingViews.swift`
- Views: `BoardingLine`, `RouteFacts`, `RideDepartureTime`, `BoardingSteps`
- Sichtbare Texte: Walk to %@ · Board at %@ · Pl. %@ · → %@ · Get off at %@

## `ios/Sources/Views/CalendarSuggestionViews.swift`
- Views: `CalendarAppointmentRow`, `CalendarPlanSection`, `AppointmentBanner`, `CalendarSettingsSection`
- Sichtbare Texte: No place found for “%@”. · Today · Shows routes that get you there on time · From your calendar · Your appointments as destinations · Turn on · Not now · Leave by %@ to arrive %lld min early · No connection arrives before %@ · Suggest appointments as destinations · Open Settings · Calendar · Calendar access is off for Publit. Turn it on in the Settings app.

## `ios/Sources/Views/CatchEarlierRow.swift`
- Views: `CatchEarlierRow`
- Sichtbare Texte: Still catch %@ · Leave %@ earlier, at %@ · Leave at %@ · %@ at %@

## `ios/Sources/Views/ChangePointView.swift`
- Views: `ChangePointView`, `ChangePointChoicesView`
- Sichtbare Texte: Planned · %@: get off at · The way up to the ride stays as it is. From the new stop, Publit looks for the way on. · Another place, by search or on the map · Change somewhere else · Cancel · Try again · From %@, after %@ · The ride does not stop there in time, so another way there is shown.

## `ios/Sources/Views/ChooseOnMapView.swift`
- Views: `ChooseOnMapView`, `CenterPin`
- Sichtbare Texte: Choose on map · Finding the address… · Move the map to place the pin · Confirm location · Dropped pin

## `ios/Sources/Views/CompareRoutesMapView.swift`
- Views: `CompareRoutesMapView`
- Sichtbare Texte: Done · Show route

## `ios/Sources/Views/Components/DepartureRow.swift`
- Views: `DepartureRow`
- Sichtbare Texte: Circle line · Direction unavailable · Cancelled · +%lld min · Pl. %@ · Next: %@ · Own timetable · Rail replacement bus · now · min · Towards %@ · at %@ · cancelled · live, %lld minutes late · live, on time · timetable time, no live data · platform %@

## `ios/Sources/Views/Components/Design.swift`
- Views: `SignatureDot`, `InkProgress`, `Notice`, `NoticeBackground`, `InlineNotice`, `PlaceKeyRow`, `WhereToField`, `FloatingAddLabel`, `TabSearchField`
- Sichtbare Texte: Clear

## `ios/Sources/Views/Components/DurationFigure.swift`
- Views: `DurationFigure`

## `ios/Sources/Views/Components/LineBadge.swift`
- Views: `LineBadge`, `AttributionFooter`

## `ios/Sources/Views/Components/LiveFreshnessLine.swift`
- Views: `LiveFreshnessLine`
- Sichtbare Texte: Tap to update now. · Live · updated just now · Live · updated %lld min ago · Timetable times · no live data · Not current · as of %@ · No connection · as of %@

## `ios/Sources/Views/Components/LiveTripBar.swift`
- Views: `LiveTripBar`
- Sichtbare Texte: End trip · Start trip · Hide · Open trip · Live trip · min

## `ios/Sources/Views/Components/LogoLoader.swift`
- Views: `LogoLoader`
- Sichtbare Texte: Loading…

## `ios/Sources/Views/Components/MapHero.swift`
- Views: `MapHeroSpace`
- Sichtbare Texte: Map

## `ios/Sources/Views/Components/ModeFilterBar.swift`
- Views: `ModeFilterBar`
- Sichtbare Texte: All · Filter by mode

## `ios/Sources/Views/Components/OfflineNote.swift`
- Views: `OfflineNote`

## `ios/Sources/Views/Components/OptionTiles.swift`
- Views: `OptionTile`

## `ios/Sources/Views/Components/PlanOptionsTiles.swift`
- Views: `PlanOptionsRow`, `PlanOptionChip`, `PlanOptionTile`
- Sichtbare Texte: Filters

## `ios/Sources/Views/Components/PlanQuickFilters.swift`
- Views: `PlanQuickFilterChips`
- Sichtbare Texte: Line %@ · Only routes with this line · Filters · Line, e.g. 4 or U3 · Show routes · Show all routes · Cancel · Plan lists only routes that ride this line. · Remove

## `ios/Sources/Views/Components/RideBasisLine.swift`
- Views: `RideBasisLine`

## `ios/Sources/Views/Components/RouteStrip.swift`
- Views: `RouteStrip`, `RouteLineChips`, `ModeChip`, `RouteTimeStrip`, `RouteNoteLine`, `MoreRoutesButton`

## `ios/Sources/Views/ConnectionGuideView.swift`
- Views: `ConnectionGuideView`, `ConnectionSymbols`, `ConnectionLegendRow`
- Sichtbare Texte: All rows use the same clock. Later departures start farther right. · The coloured blocks are rides. Thin grey sections are walking; dotted gaps are waiting between legs. · This is a comparison, not live progress. Check the departure times, line names and change warnings. · How to read connections · Ride · Walk · Wait · Time axis · Done

## `ios/Sources/Views/DayOverviewView.swift`
- Views: `DayOverviewView`, `HourBars`, `DayRouteRow`
- Sichtbare Texte: No connections found for this day. · %lld connections · Could not load the connections. Try again in a moment. · Whole day · Done · Connections per hour · Live data

## `ios/Sources/Views/DetectedRideView.swift`
- Views: `DetectedRideView`
- Sichtbare Texte: Riding now? · Not now · From %@ at %@ · Where do you get off? · Could not load this ride. Check your connection.

## `ios/Sources/Views/ExitAdviceViews.swift`
- Views: `ExitAdviceRow`, `ExitAdviceLine`, `TrainPartGlyph`
- Sichtbare Texte: Your choice · Publit remembers this here and sends it anonymously, so the hint gets better. · Use Publit's suggestion · Not right?

## `ios/Sources/Views/FareSection.swift`
- Views: `FareSection`, `RegionTicketRow`
- Sichtbare Texte: Fare estimate · Fare information · Fares and tickets: %@

## `ios/Sources/Views/FavoritesView.swift`
- Views: `ShortcutSymbolMenu`, `SavedLineRow`, `SavedConnectionRow`
- Sichtbare Texte: Icon · At %@

## `ios/Sources/Views/GoNowView.swift`
- Views: `GoNowView`
- Sichtbare Texte: From · Change · Later connections · From your location · from %@ · Route · Done

## `ios/Sources/Views/Home/HomeCards.swift`
- Views: `StopNoticeRow`
- Sichtbare Texte: Read by AI. It may be wrong. · From this notice

## `ios/Sources/Views/Home/HomeView.swift`
- Views: `HomeView`, `HomeStopBoard`, `HomeNearbyRow`
- Sichtbare Texte: Nothing saved yet · Flag a stop on the map to see its departures here. · Open Map · Home · Alerts · Saved stops · Turn on location to see stops near you. · All nearby departures · Nearby · Couldn't load nearby stops. · Couldn't load departures · Try again · No departures soon

## `ios/Sources/Views/ItineraryDetailView.swift`
- Views: `CompareMapView`, `ItineraryDetailView`, `RouteSummary`, `RouteMap`, `RouteMark`, `VehicleKindLine`, `LegRow`, `GetOffButton`, `StatusBanner`, `TimelineLegRow`, `TimelineEndRow`, `TimelineRail`, `LeaveHero`, `DelayFactNote`, `ViaPassageRow`
- Sichtbare Texte: Destination · Driving times are without traffic and parking. · Steps · Next one · Return trip · Routes back from the destination, leaving from the time you arrive. · Route · The connection could not be loaded. Check your connection and try again. · No later departure found. · Live · Cancelled · Rail replacement bus · Timetable · This trip is cancelled. · Pick up at %@ · Return at %@ · Rent in the provider's app · +%lld min · Platform %@ · Reminder set · Remind me to get off · We'll notify you at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · On time · Show on map · Line %@: all stops and map · Board at %@ · Get off at %@ · Service changes on this route · Go on another way · Take the next one · Change somewhere else · Arrive · Via %@

## `ios/Sources/Views/LaunchSplash.swift`
- Views: `LaunchSplash`

## `ios/Sources/Views/LegChangeView.swift`
- Views: `LegChangeView`, `LegChoiceRow`, `ShiftRouteSection`
- Sichtbare Texte: The ways to go on could not be loaded. Check your connection and try again. · Try again · No other way to go on from here. · Later · From %@, after %@ · The way up to here stays as it is. Only ways you can still reach are listed. · Go on another way · Cancel · Live data · Your route · On foot · Earlier · Same connection, another time · The same lines and changes, one departure earlier or later. · No earlier departure with the same lines found. · No later departure with the same lines found. · The connection could not be loaded. Check your connection and try again.

## `ios/Sources/Views/LinesView.swift`
- Views: `LinesView`, `LineRefRow`, `LineDetailView`, `LineMap`, `LineStopRow`, `LineTimetableView`
- Sichtbare Texte: Saved lines · At %@ · Allow location access to see the lines around you, or search for a station. · No lines found nearby. · No lines for these modes. · No line nearby matches. Try a station below. · Stations · Lines · Line, destination or station · Direction · Towards %@ · %lld stops · Tap a stop for its timetable. · Vehicle positions are estimated from live departure times. · Done · Saved line · Save line · %@ to %@, next stop %@ · +%lld min · Day · No departures on this day. · %lld departures · Scheduled times. Live delays are on the departure board.

## `ios/Sources/Views/LiveTripChanges.swift`
- Views: `NextChangeCard`, `LiveChangeRow`
- Sichtbare Texte: Pl. %@ · Change at %@

## `ios/Sources/Views/LiveTripView.swift`
- Views: `LiveTripView`, `GuideStopRow`, `ChangeDots`, `ExitMark`, `GuideMap`, `TurnCard`, `HeadingRow`, `PlatformChangeLabel`, `AlternativeRow`, `TilePager`
- Sichtbare Texte: Trip · No connections found. · You seem to be off the route. · Missed it? · Connection cancelled · Done · Faster · Trip overview · Route details · Board here · Show on map · Platform %@ · Walk faster to make it. · At the stop, Publit switches to the ride by itself. · In %@ · Directions · Get off at %@ · +%lld min · On time · Rail replacement bus · This trip is cancelled. · Next stop · in %@ · Line %@: all stops and map · You have arrived · Arrive at %@ · Destination in %@ · End trip · Show ticket · Map style · 3D terrain and buildings · More · Turn off spoken directions · Turn on spoken directions · Backup: %@ at %@ · Departs in %lld min · Departs now · Departed %@ · Board at %@ · Now at %@ · Next: %@ · Take %@ towards %@ · Take %@ · Get off here · Pl. %@ · Stop turning the map · Turn the map with you · Back to now · Follow my location · Take exit %@ · No compass: the arrow has north at the top. · Platform changed (was %@) · Your trip: arrive %@ · Looking for the next connection… · No other connection found right now. · Fewer connections · Other connections · New route from here · Walk · Arrive %@ · Switch · Switch to this connection · Change at %@ · now

## `ios/Sources/Views/LostTimeSection.swift`
- Views: `LostTimeSection`
- Sichtbare Texte: This month · This year · All time · Your delays appear here once a trip with live times has arrived. · Late arrivals: %lld of %lld · Longest delay: %@ · %lld× late · Lost time · Reset lost time · Reset lost time? · Cancel

## `ios/Sources/Views/Map/DisruptionMarks.swift`
- Views: `DisruptionSign`
- Sichtbare Texte: Disruption at %@: %@

## `ios/Sources/Views/Map/OurMapView.swift`
- Views: `OurMapView`, `OurMapScreen`, `OurMapErrorView`
- Sichtbare Texte: No offline schedule in this app · Location is off · Open Settings · Not now · Turn on location for Publit in Settings to see the map around you. · Done · Try again

## `ios/Sources/Views/Map/YouAreHere.swift`
- Views: `HeadingDot`

## `ios/Sources/Views/NearbyMap.swift`
- Views: `NearbyMap`

## `ios/Sources/Views/NearbyStopSearch.swift`
- Views: `NearbyStopSearch`
- Sichtbare Texte: Remove · No matches. · Departures at a stop · No station found near “%@”.

## `ios/Sources/Views/NearbyView.swift`
- Views: `NearbyView`, `StopGroupHeader`, `StopDeparturesView`, `LineAtStopRow`
- Sichtbare Texte: Nearby · Station map · Location is off · Allow location access in Settings to see departures near you. Trip planning works without it. · Open Settings · Departures unavailable · No departures for these modes · Show all modes · No departures nearby · No departures within 5 km. The station map shows stops further away. · Couldn't refresh. Times may be out of date. · %lld more stops: %@ · Show normally · Route here · All departures · Show %@ less · Hide this stop · Active trip · Where to now? Route from your location · I'm already on board · Next trip: %@ · Next appointment: %@ · Here · %lld min · Departures · Lines · Platforms · Alerts · Towards %@ · Route from here · Share departures · No upcoming departures. · Saved line · Save line · Done · Save · Direction unavailable · Next: %@ · Platform %@ · now

## `ios/Sources/Views/OnboardingView.swift`
- Views: `OnboardingView`
- Sichtbare Texte: Page %lld of %lld · Welcome to Publit · Skip · Continue · Show me around · Public transport, without the noise. · Departures near you, routes wherever you go and a guide until you get off. No ads, no account, no tracking. · Tour · A quick tour · One minute, right in the app: Publit points at the important places and you try them out. Skip it any time.

## `ios/Sources/Views/OnBoardPlanView.swift`
- Views: `OnBoardPlanView`
- Sichtbare Texte: Where to? · Routes start with this ride: stay on, or change at a stop still ahead. Idea: BudapestGO (BKK Budapest). · Plan from this vehicle · Done · On board %@ · Now at %@ · Next stop: %@, in %lld min · This ride has ended. · No connections found.

## `ios/Sources/Views/OwnTimetablesView.swift`
- Views: `OwnTimetablesView`, `OwnFeedRow`
- Sichtbare Texte: Reading timetable… · Own timetables · Add from address · Import a .zip file · Add a timetable · No own timetables yet. · Delete · Your timetables · Stops: %lld · Lines: %lld · Trips: %lld · Valid %@ – %@ · This timetable has run out.

## `ios/Sources/Views/PlaceSearchView.swift`
- Views: `PlaceSearchView`, `PlaceHitRow`, `PlaceLabel`, `CategoryIcon`
- Sichtbare Texte: Cancel · Current location · Choose on map · From your calendar · Saved · No matches. · from %@ · Remove · Clear history · Recently searched · Save

## `ios/Sources/Views/PlanStartSections.swift`
- Views: `PlanStartSections`, `PlanModeTiles`
- Sichtbare Texte: Change · Remove · Home and Work · Way back · Connections · Transit

## `ios/Sources/Views/PlanView.swift`
- Views: `PlanView`, `DayChip`, `JourneyRail`, `ItineraryRow`, `TimelineBar`
- Sichtbare Texte: Swap · Depart · Arrive · Last · When · Arrive by · Day · Depart at · Now · The latest you can leave and still get there tonight. · Search routes · Last connection: %@ · Recommended: %@ · Whole day · Map · Routes · Plan · Via · Remove via · Stay · Move up · Move down · Add stop · Plan in sections · Plan each part separately · No station found near “%@”. · Where to? · not set · Earlier connections · Before %@ · Later connections were searched too. Try another time, or show all routes. · Show all routes · Later connections · After %@ · Updated %@ · Walk all the way · Cancelled · Change at %@: %lld min to change · Service changes on this route · Departed · Live data · Fare estimate: %@

## `ios/Sources/Views/Profile/ChangePasswordView.swift`
- Views: `ChangePasswordView`
- Sichtbare Texte: Change password · Set password · At least 12 characters.

## `ios/Sources/Views/Profile/DeleteAccountView.swift`
- Views: `DeleteAccountView`
- Sichtbare Texte: Delete account · Cancel

## `ios/Sources/Views/Profile/PersonalInfoView.swift`
- Views: `PersonalInfoView`
- Sichtbare Texte: Save · Personal information

## `ios/Sources/Views/Profile/ProfileView.swift`
- Views: `ProfileView`
- Sichtbare Texte: Profile · Sign in · Personal information · Google and Apple sign-in · Change password · Set password · Saved travellers · Account · Language · Appearance · Travel settings · Notifications · Settings · Send feedback · Rate Publit · About and data sources · Privacy policy · Terms of use · What's new in Publit · Take the tour · Support and more · Sign out · Delete account

## `ios/Sources/Views/Profile/SavedTravellersView.swift`
- Views: `SavedTravellersView`
- Sichtbare Texte: Up to 9 travellers · Saved travellers · Add traveller · Delete · Cancel

## `ios/Sources/Views/Profile/SignInMethodsView.swift`
- Views: `SignInMethodsView`
- Sichtbare Texte: Google and Apple sign-in · Linked · Not linked

## `ios/Sources/Views/Profile/TicketReadingConsentRow.swift`
- Views: `TicketReadingConsentRow`
- Sichtbare Texte: Let AI read my tickets

## `ios/Sources/Views/Profile/TravellerFormView.swift`
- Views: `TravellerFormView`
- Sichtbare Texte: Type · Born on · Save · Add traveller · Saved travellers · Given name must be 1 to 100 characters. · Family name must be 1 to 100 characters. · The birth date cannot be in the future. · A child or an infant needs a birth date.

## `ios/Sources/Views/PublitLogo.swift`
- Views: `PublitLogo`, `PublitAppIcon`

## `ios/Sources/Views/RecentSearchesSection.swift`
- Views: `RecentSearchesSection`
- Sichtbare Texte: from %@ · Remove · Clear history · Recently searched · Cancel

## `ios/Sources/Views/ReleaseStoryDemos.swift`
- Views: `StoryLineBadge`, `LiveTilesDemo`, `RouteTilesDemo`, `CityBusesDemo`, `LineColoursDemo`
- Sichtbare Texte: Ride · Get off at %@ · Change at %@ · Platform %@ · %lld min · Train · Tram · Bus · Fewer changes · Less walking · Metro · No timetable data

## `ios/Sources/Views/ReleaseStoryView.swift`
- Views: `ReleaseStoryView`, `StoryChip`, `StoryStat`, `StoryDemo`, `TypingDemo`, `BeforeAfterDemo`, `NearbyMapDemo`, `CompassDemo`, `TicketsDemo`, `FlowChips`, `GetOffDemo`, `SectionsDemo`, `EuropeDemo`, `LiveGlanceDemo`, `DaysDemo`, `TilesDemo`, `RadiusDemo`, `LiveRadiusDemo`, `BoardingDemo`, `CyclingSpeedDemo`, `LastConnectionDemo`, `PlacesDemo`
- Sichtbare Texte: Page %lld of %lld · What's new in %@ · Close · Back · Try it · Continue · Let's go · Next · new things · bugs fixed · asked by you · Also new · %lld bugs fixed · Also fixed · And many smaller ones. Thanks to everyone who reported them. · You asked · Testers asked · New · Your address, found. · Search where your thumb is. · Now · Before · Search routes · Direction · Left · Ahead · Right · Next stop: %@. Get ready to get off. · Overnight · Stop in between · Be there by · Add a stop in between · Live · updated just now · Platform %@ · Route options · All modes · Anywhere nearby · Destination: %lld km · Exact place · Plan in sections · Get off at %@ · %@ from %@ · Live around you · Get off at %@ · %@ from here · Board at the back · Board at the front · Your choice · Closest to your next train · Not right? · Your cycling speed · From Apple Health · %lld min · Last connection · Nearby · Search · Live trip

## `ios/Sources/Views/RideCheckRow.swift`
- Views: `RideCheckRow`
- Sichtbare Texte: I'm on this vehicle · Plan from this vehicle · The vehicle's trip could not be loaded. · Dismiss

## `ios/Sources/Views/RideDetectionSettings.swift`
- Views: `RideDetectionSettingsSection`
- Sichtbare Texte: Detect rides automatically · Location is not set to “Always”: Publit checks only when you open it. · To find the ride, Publit asks the timetable server for departures near a rounded position (about 100 m), as for Nearby.

## `ios/Sources/Views/RideGlanceCard.swift`
- Views: `RideGlanceCard`
- Sichtbare Texte: Next stop · Board at %@ · Now at %@ · Next: %@

## `ios/Sources/Views/RouteMapFocus.swift`
- Views: `ChangePointMark`, `RouteMapScreen`, `RouteStepCard`
- Sichtbare Texte: Board at %@ · Trip overview · Done · Step %lld of %lld · Whole route · Get off at %@ · From %@ · Start

## `ios/Sources/Views/RouteOptionsView.swift`
- Views: `RouteOptionsView`, `RouteOptionsButton`, `StreetComparisonSection`, `FirstMilePicker`, `OwnTicketsView`
- Sichtbare Texte: Without long-distance trains · Without long-distance buses · Transport modes · To the first stop · Park & Ride searches take longer. · Changes · Walk to and from stops · %lld min · Step-free · Bike on board · Shared bikes and e-scooters · Compare with walking, cycling and driving · None · My tickets · Smart routing · Your %@ is saved in Tickets. · Route options · Reset · Done · All modes · Other ways · Driving times are without traffic and parking. · About as fast · %@ faster · %@ slower · %@ · %@ · Saved in Tickets

## `ios/Sources/Views/RunSwitchRow.swift`
- Views: `RunSwitchRow`
- Sichtbare Texte: Back to the planned connection

## `ios/Sources/Views/SavedTripView.swift`
- Views: `SavedTripView`, `SavedTripRow`
- Sichtbare Texte: See on map · Make this a usual route · Trip not found · It was removed from this device. · Live status unavailable. Showing saved times. · from %@

## `ios/Sources/Views/SectionPlanSectionViews.swift`
- Views: `SectionRow`, `SectionOptionsMenu`, `SectionSummary`, `SectionLines`, `SectionChoiceView`
- Sichtbare Texte: Add a stop here · Choose a place for each stop. · Waiting for the section before. · This section could not be loaded. · Try again · No way found for this section. Try another way to travel or another time. · Choose another departure · This connection can no longer be reached. · Plan again · The ride on your ticket · Connection kept · Keep this connection · Change at… · Without long-distance trains · Without long-distance buses · Changes · Step-free · Bike on board · Reset · Options for this section · Selected · The sections after this one are planned again from when you arrive. · Choose a departure · Cancel · Earlier · Later

## `ios/Sources/Views/SectionPlanStopViews.swift`
- Views: `SectionStopRow`, `SectionStopSheet`, `SectionStopDetails`, `SectionDayHeader`, `SectionChip`, `SectionClearButton`
- Sichtbare Texte: Be there by · Arrive %@ · Leave at %@ · Overnight · No stay · Stay overnight · Stay: %@ · Stay · Set a departure time · Depart at · Remove stop · Stop in between · Done · Stay after arriving · Remove arrival time · Arrives %@, %@ too late · Not possible in time from here. Start earlier or stay shorter. · Leave %@ at %@ · Only %@ to change · %@ to change · %@ here

## `ios/Sources/Views/SectionPlanView.swift`
- Views: `SectionPlanView`
- Sichtbare Texte: Depart at · Now · Depart · Add a stop in between · Each section starts when the one before has arrived, plus the time you stay. · Hold a place and drag it to change the order. · Plan in sections · Reverse journey · Your section plans · %lld days · Fare estimate: %@ · %@ at stops · Choose a place for each stop. · Section %lld: the kept connection can no longer be reached. · Section %lld has no way yet. · Too late at %@ · Show route

## `ios/Sources/Views/ServiceAlertsView.swift`
- Views: `ServiceAlertRow`, `ServiceAlertsView`

## `ios/Sources/Views/SettingsView.swift`
- Views: `SettingsView`, `SettingsButton`
- Sichtbare Texte: Support Publit · What's new in Publit · Take the tour · Report a problem · By email · On GitHub (account needed) · Tell us what went wrong. Version and device are filled in for you. · Publit · No settings match your search. · Search settings · Settings · Done · Get-off alert · Wrong vehicle and missed stop · Estimate the position underground · Started trips · Get-off alert: a notification with sound before your stop, so you know when to get off. · Travel preferences · Show connection timelines · How to read connections · Map · Nearby · Map style · Points of interest · Open directions in · Platform map · Departures by platform · Change guide · Stations · Show less in Nearby · Stops served only by these move below the others, folded into one row. Routes still use them. · No hidden stops. Hide one from its menu in Nearby (touch and hold the stop). · Show again · Hidden stops · Hidden from Nearby only. Search, the map and routes still use them. · Tickets · My tickets · Ticket apps per operator · Tickets on Apple Watch · Apple Watch · Disruptions on saved lines · Notifications · Sync with iCloud · A ticket's original (PDF or photo) stays on the device you added it on; its details and code come along. · Own timetables · Export my data · Data · Times marked live come from the operator's real-time feed; all others are timetable times. · Freezes · Failed requests · Crashes and unexpected exits · No problems recorded · Share diagnostics · Delete diagnostics · Diagnostics

## `ios/Sources/Views/SharedRouteView.swift`
- Views: `SharedRouteView`
- Sichtbare Texte: This route could not be loaded. · It may be too old or no longer in the timetable. You can search for it again. · Search this route

## `ios/Sources/Views/SmartRoutingViews.swift`
- Views: `RouteTagLine`, `SmartChangesSection`, `ChangeFactsRow`, `SmartRoutingSettingsSection`
- Sichtbare Texte: Last connection · Recommended · No change: nothing to miss · Smart routing · Changes · Feels like %@: waiting, walking and changes count more than riding. · Change at %@ · You made this change %lld of %lld times · Arrive %@ · still makes the next change · If missed: %@ at %@ · No backup found if you miss it. · Faster · Fewer changes · A change counts like %lld extra minutes. · Extra time for changes · None · +%lld min · Use my walking speed · From Apple Health · Your walking speed · From the step counter · Not enough walking measured yet. · Use my cycling speed · From your bike rides in Apple Health · Your cycling speed · No bike rides found in Apple Health yet. · Avoid steep walks · Learn from my choices · Learn from my trips · Learned from %lld changes. Stays on this iPhone. · How long your changes take, from your started trips. Stays on this iPhone. · Change alerts · Reset learned preferences

## `ios/Sources/Views/StationViews.swift`
- Views: `StopMap`, `PlatformChipsSection`, `PlatformMapSection`, `PlatformPin`, `PlatformSummaryRow`, `FlowLines`, `PlatformHeaderRow`, `ChangeGuideCard`
- Sichtbare Texte: All · Platforms · Next: %@ · Get off here · Board here · Same platform · %@ walk · Step-free · With stairs

## `ios/Sources/Views/SupportView.swift`
- Views: `SupportView`
- Sichtbare Texte: Support Publit · Publit has no ads and no tracking. Your support pays for servers and keeps development going. · Thank you! You support Publit with %@ a month. · Thank you for supporting Publit! · Manage subscription · Support is not available right now. · Try again · Monthly · Monthly support renews every month until you cancel it. Cancel it any time in your App Store account. · One-time · Restore purchases · Support unlocks nothing: every feature stays free for everyone. · Active · per month · %@ per month

## `ios/Sources/Views/TicketAttachmentView.swift`
- Views: `TicketAttachmentView`
- Sichtbare Texte: Ticket image unavailable

## `ios/Sources/Views/TicketCard.swift`
- Views: `TicketSummaryCard`
- Sichtbare Texte: Pass · Single trip · Valid until %@ · Expired · Stored copy · Open ticket app

## `ios/Sources/Views/TicketsView.swift`
- Views: `TicketsView`, `AddTicketView`, `TicketDisplayView`, `LinkedTicketAppsView`, `ShowTicketButton`
- Sichtbare Texte: No tickets yet · Passes · Single trips · My tickets · Add ticket · Type · Choose screenshot · Replace screenshot · Screenshot · This is not a valid link. · Open app · A web address (many ticket apps open from their website link) or the app's own link, e.g. appname://. · Expires · Valid until · Done · Cancel · Save · Couldn't save ticket. Please try again. · No ticket · Add tickets in Settings → My tickets. · Tickets · Stored copy · Ticket %@ · Show original · Open ticket app · This ticket has no screenshot or link. · A stored screenshot may not be accepted. Use the operator's live ticket when required. · Add · Link · Suggestions · Ticket apps · Show ticket

## `ios/Sources/Views/Tour/TourOverlay.swift`
- Views: `TourOverlay`, `Spotlight`
- Sichtbare Texte: End tour · Step %lld of %lld · Back · Continue · Start exploring · Next · Tour

## `ios/Sources/Views/TransferCard.swift`
- Views: `TransferCard`, `TrainDivisionNotice`
- Sichtbare Texte: Change at %@ · Connection cancelled · Change at %@ no longer works · %@ to spare · Very tight change · Platform %@ · %@ walk · Live · Platform changed (was %@)

## `ios/Sources/Views/TripActions.swift`
- Views: `TripActionsSection`, `TripActionBar`, `TripTicketSections`, `TicketSection`, `UnknownTicketShopRow`, `RideTicketButton`, `TicketCardButton`
- Sichtbare Texte: End trip · Saved · Save trip · Add to Calendar · The calendar entry links back to this trip with its live status. · Share arrival · Share trip · Reminder on · Leave reminder · Trip ended · Allow notifications for Publit in Settings. · This trip starts now. · We'll remind you at %@. · Follow it on the lock screen. · Live updates on the lock screen start 8 hours before. · Turn on Live Activities for Publit in Settings to follow it on the lock screen. · Tickets · Ticket links open the official shop of each operator or network. · Add ticket for this trip · My tickets · Publit does not know the ticket shop for %@ yet. · Search the web for %@ tickets · Tickets for this ride

## `ios/Sources/Views/TripLineDiagram.swift`
- Views: `TripLineDiagram`
- Sichtbare Texte: Hide stops · Show stops · Pl. %@

## `ios/Sources/Views/Trips/TripsView.swift`
- Views: `TripsView`
- Sichtbare Texte: Couldn't load your journeys · Try again · Usual routes · Trips · Upcoming · Past · Plan a trip · From tickets · Add · Show ticket · Next trip · Plan again · Remove · Couldn't load your trips · No trips yet · No past trips · Save a route to see it here, add it to your calendar and get a reminder when to leave. · No trips match

## `ios/Sources/Views/TripView.swift`
- Views: `TripView`, `TripMap`, `StopTimeRow`, `LineDeparturesView`
- Sichtbare Texte: Track vehicle · Plan from this vehicle · Stops · From %@ to here · Route here · Route from here · Reminder set · Remind me to get off here · Departures · Line %@: route and timetable · Done · Saved line · Save line · Reminder removed · We'll remind you at %@ to get off at %@. · This stop is less than two minutes away. · Allow notifications for Publit in Settings. · Not departed yet · Arrived at %@ · At %@ · Between %@ and %@ · No live data for this trip. Position estimated from the timetable. · Position estimated from live stop times. · Estimated vehicle position · Pl. %@

## `ios/Sources/Views/VehicleTrackingView.swift`
- Views: `VehicleTrackingView`
- Sichtbare Texte: Estimated vehicle position · Following vehicle · Follow vehicle · Arrived at %@ · Next stops

## `ios/Sources/Views/WalkThereRow.swift`
- Views: `WalkThereRow`
- Sichtbare Texte: Walk there: %@ · %lld min walk · %@

## `ios/Sources/Views/Wide/WideLayout.swift`
- Views: `WideMapCanvas`, `WideRoutesMap`

## `ios/Watch/WatchDepartureTripView.swift`
- Views: `WatchDepartureTripView`
- Sichtbare Texte: Try again

## `ios/Watch/WatchHomeView.swift`
- Views: `WatchHomeView`, `WatchLiveTile`
- Sichtbare Texte: Where to? · Nearby · Saved · Tickets · Live

## `ios/Watch/WatchNearbyView.swift`
- Views: `WatchNearbyView`, `WatchDepartureRow`
- Sichtbare Texte: Nearby · Refresh · Updated %@ · Try again · now · min · Live

## `ios/Watch/WatchPlanView.swift`
- Views: `WatchPlanView`, `WatchRouteRow`, `WatchPlaceChooser`, `WatchPlaceRow`
- Sichtbare Texte: Current location · Where to? · Plan · Refresh · Try again · Later connections · Search · No place found for “%@”. · Saved · From

## `ios/Watch/WatchRoute.swift`
- Views: `WatchRouteView`, `WatchMessage`

## `ios/Watch/WatchSavedView.swift`
- Views: `WatchSavedView`, `WatchSavedTripRow`, `WatchStopView`
- Sichtbare Texte: Upcoming trips · Stops · Places · Past trips · Saved · Live · Try again · Route here · Updated %@ · Save

## `ios/Watch/WatchTicketsView.swift`
- Views: `WatchTicketsView`, `WatchTicketRow`, `WatchTicketView`, `WatchCodeView`, `WatchTicketDetails`
- Sichtbare Texte: Updated %@ · Tickets · Valid until %@ · Valid now · Valid from %@ · Expired · Ticket code · The code is on its way from your iPhone.

## `ios/Watch/WatchTripMapView.swift`
- Views: `WatchTripMapView`
- Sichtbare Texte: Trip overview · Map

## `ios/Watch/WatchTripView.swift`
- Views: `WatchTripView`, `WatchTripOverview`, `WatchLegPage`
- Sichtbare Texte: Map · Tickets · Trip overview · End trip · Start trip · Remove · Save trip · Line %@: all stops and map · Cancelled · Live · Take exit %@ · +%lld min · Pl. %@ · Platform changed

## `ios/Watch/WatchVehicleTripView.swift`
- Views: `WatchVehicleTripView`
- Sichtbare Texte: Try again · Stops · Map · Pl. %@ · Not departed yet · Arrived at %@ · At %@ · Between %@ and %@

## `ios/Watch/WatchWhatsNew.swift`
- Views: `WatchWhatsNewRow`, `WatchWhatsNewList`
- Sichtbare Texte: What's new in Publit

## `ios/Widgets/DeparturesWidget.swift`
- Views: `DeparturesWidgetView`
- App Intents: `DeparturesProvider`
- Widgets: `DeparturesWidget`
- Sichtbare Texte: Choose a stop · No departures soon

## `ios/Widgets/PublitWidgets.swift`
- Views: `LineChip`, `PlatformChip`, `Countdown`, `FamilyAdaptiveView`, `SmallActivityView`, `StepIcon`, `CueLabel`, `DelayText`, `TripProgressBar`, `VehicleRow`, `ActivityContent`, `LockScreenView`
- Widgets: `WatchTripLiveActivity`, `TripLiveActivity`
- Sichtbare Texte: Leave in · Departs in · Get off in · Arrive in · Show ticket · from %@

## `ios/Widgets/ShortcutsWidget.swift`
- Views: `ShortcutsWidgetView`, `NearbyWidgetView`
- App Intents: `ShortcutsProvider`, `NearbyProvider`
- Widgets: `ShortcutsWidget`, `NearbyWidget`
- Sichtbare Texte: Route to %@ · Routes from here · Location needed · Departures nearby

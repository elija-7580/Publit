import SwiftUI
import UserNotifications

@main
struct PublitApp: App {
    @State private var app = AppState()
    @State private var location = LocationManager()
    @State private var favorites = FavoritesStore()
    @State private var trips = TripStore()
    @State private var tickets = TicketStore()
    @State private var passes = PassStore()
    @State private var history = SearchHistoryStore.shared
    /// The optional Publit account (same as on tickets.publit.eu).
    @State private var account = AccountStore.shared

    init() {
        #if DEBUG
        // #471 starts at Nearby with a Work address but no trip. Never reuse trips
        // or rewrite bookmarks from a previous test (including repeat runs).
        if ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_471"] == "1",
           let defaults = UserDefaults(suiteName: "layout-471-" + UUID().uuidString) {
            let places = FavoritesStore(defaults: defaults)
            places.set(SavedPlace(id: "layout-work", name: "Flughafen München", subtitle: nil,
                                  lat: 48.3537, lon: 11.7861, stopId: nil), as: .work)
            _favorites = State(initialValue: places)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            _trips = State(initialValue: TripStore(directory: directory))
        }
        #endif
        #if DEBUG
        if LayoutAudit.enabled {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let store = TripStore(directory: directory)
            if ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_LIVE"] == "1" {
                let sample = store.save(DesignSamples.itinerary, from: "Zuhause", to: "Flughafen München")
                _ = store.start(sample.id)
            }
            _trips = State(initialValue: store)
        }
        #endif
        // #427: the change walk counts the way to the platform of the track (app only, not widgets/watch).
        TransferWalk.platformLookup = { StationPlatforms.shared.extraMeters(incoming: $0, walks: $1, outgoing: $2) }
        // #289: front, middle and back of the train are measured on the platform, not from the feed's stop point.
        ExitAdvice.platformLookup = { StationPlatforms.shared.outlines(at: $0) }
        Task.detached(priority: .utility) { StationPlatforms.shared.warm() }
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        HangLog.shared.start()
        CrashReports.shared.start()
        // Renewals of monthly support and purchases from other devices are finished here.
        Task { @MainActor in SupportStore.shared.start() }
        // Opt-in ride detection (#239): iOS relaunches Publit in the background for a visit without
        // showing a window, so the location delegate must be there before any view appears.
        Task { @MainActor in AutoRideDetector.shared.resume() }
        // Offline copies older than a week are no use for departures or routes.
        DispatchQueue.global(qos: .utility).async { TransitousClient.shared.cache.prune(olderThan: 7 * 24 * 3600) }
        // The coverage atlas (Nearby's "no timetable here" note) took ~17 ms on the main thread in the first frame
        // (Time Profiler, 10.12.2026): read it in the background meanwhile.
        DispatchQueue.global(qos: .userInitiated).async { _ = CoverageAtlasStore.shared.atlas }
    }

    @ViewBuilder
    private var appContent: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PUBLIT_UI_SAMPLE"] != nil { PresentationSampleView() }
        else if #available(iOS 18, *), LayoutAudit.enabled {
            // Keep the real tabs, navigation and map. Only constrain the split-window case.
            if LayoutAudit.split {
                RootView()
                    .environment(\.horizontalSizeClass, .compact)
                    .frame(width: 507)
                    .background { LayoutMarker(name: "root") }
                    .clipped()
                    .modifier(AuditRendering())
            } else {
                RootView().background { LayoutMarker(name: "root") }.modifier(AuditRendering())
            }
        } else { RootView() }
        #else
        RootView()
        #endif
    }

    /// Screenshot runs force light or dark (`PUBLIT_UI_DARK`); otherwise the system decides.
    private static var forcedScheme: ColorScheme? {
        switch ProcessInfo.processInfo.environment["PUBLIT_UI_DARK"] {
        case "1": .dark
        case "0": .light
        default: nil
        }
    }

    var body: some Scene {
        WindowGroup {
            appContent
                .environment(app)
                .environment(location)
                .environment(favorites)
                .environment(trips)
                .environment(tickets)
                .environment(passes)
                .environment(history)
                .environment(account)
                .tint(Color.ink)
                .toggleStyle(InkSwitchStyle())
                .preferredColorScheme(Self.forcedScheme)
                .onOpenURL { app.open($0) }
                .onAppear {
                    app.applyDemo(ProcessInfo.processInfo.environment["PUBLIT_DEMO"])
                    if ProcessInfo.processInfo.environment["PUBLIT_TAB"] == nil,
                       UserDefaults.standard.string(forKey: StartTab.defaultsKey) == StartTab.plan.rawValue {
                        app.tab = .plan
                    }
                    // Start screen "a saved stop": its departures over Nearby, every launch.
                    if ProcessInfo.processInfo.environment["PUBLIT_TAB"] == nil, app.deepLink == nil,
                       let stop = StartTab.startStop(in: favorites), let id = stop.stopId {
                        app.tab = .nearby
                        app.deepLink = .stop(id: id, name: stop.name, lat: stop.lat, lon: stop.lon)
                    }
                    if let tab = ProcessInfo.processInfo.environment["PUBLIT_TAB"] {
                        app.tab = tab == "plan" ? .plan : tab == "saved" ? .favorites : tab == "lines" ? .favorites
                            : tab == "tickets" ? .tickets : .nearby
                    }
                    #if DEBUG
                    if LayoutAudit.enabled, LayoutAudit.screen == "live", let trip = trips.activeTrip {
                        app.deepLink = .trip(trip.id)
                    }
                    if let sample = ProcessInfo.processInfo.environment["PUBLIT_IMPORT_SAMPLE"],
                       let url = try? SharedTicketSamples.file(sample) { app.open(url) }
                    #endif
                    // First launch: the onboarding asks for the location with a reason first.
                    if !OnboardingView.needed { location.start() }
                    // Tickets of the first ticket version become passes (once per ticket).
                    // A deleted pass takes its first-version ticket with it, so it is not imported again.
                    passes.onRemoveLegacy = { [tickets] id in tickets.remove(id) }
                    passes.importLegacy(tickets.tickets, imageDirectory: tickets.imageDirectory)
                    app.nearHere = { [location] in await location.freshCoordinate(maxAge: 600, wait: 3) }
                    NotificationRouter.shared.open = { [app] url in app.open(url) }
                    IntentBridge.connect { [app] url in app.open(url) }
                    PublitShortcuts.updateAppShortcutParameters()
                    // The paired Apple Watch shows saved trips, stops and tickets from here.
                    WatchSyncHub.shared.attach(trips: trips, favorites: favorites, passes: passes)
                    // On board without GPS (underground): stops counted with the motion sensors (#237).
                    RideEstimator.shared.attach(trips: trips)
                    // Opt-in ride detection (#239): off unless turned on in Settings → Travel preferences.
                    AutoRideDetector.shared.attach(trips: trips)
                    // Signed in: tickets again; with sync switched on, saved places and routes to the account.
                    account.attach(favorites: favorites, trips: trips)
                    // Opt-in "Sync with iCloud" (#59): saved places, settings, tickets and upcoming trips (#498) in the
                    // person's own iCloud.
                    ICloudSync.shared.attach(favorites: favorites, passes: passes, trips: trips) { [trips] changes in
                        Task { await TripSession.follow(cloud: changes, in: trips) }
                    }
                }
                .onChange(of: favorites.items) { account.syncSoon(); ICloudSync.shared.syncSoon() }
                .onChange(of: favorites.connections) { account.syncSoon(); ICloudSync.shared.syncSoon() }
                .onChange(of: favorites.lines) { ICloudSync.shared.syncSoon() }
                .onChange(of: passes.passes) { ICloudSync.shared.syncSoon() }
                .onChange(of: trips.trips.map(\.id)) {
                    account.syncSoon()
                    // A deleted trip takes its delay messages along (#509).
                    DelayNotifier.tidy(trips)
                }
                // By content, not by live times: a refresh is no reason to write to iCloud.
                .onChange(of: ICloudSync.shared.isActive ? CloudTrips.watched(trips.trips) : []) { ICloudSync.shared.syncSoon() }
                .onChange(of: favorites.stops.count) { PublitShortcuts.updateAppShortcutParameters() }
                .onChange(of: favorites.items.count) { PublitShortcuts.updateAppShortcutParameters() }
                // Calendar events at "Work", "Zuhause" or a saved place's name route to that place.
                .onChange(of: favorites.items, initial: true) { _, items in CalendarSuggestions.shared.useSavedPlaces(items) }
        }
        // Saved lines checked for disruptions while the app is closed (iOS decides when).
        .backgroundTask(.appRefresh(LineAlertMonitor.taskId)) {
            LineAlertMonitor.scheduleBackgroundCheck()
            await LineAlertMonitor.check(minInterval: 10 * 60)
            // Smart Commute (#444): today's connection, and whether it is late.
            await CommuteMonitor.check()
            // Started or remembered trips: live data again and the change alerts (iOS decides when this runs).
            await followTripsInBackground()
        }
    }

    /// In a background refresh: the started trip and trips with a running Live Activity get live data
    /// again and their changes checked; saved trips that begin soon get it for their delay messages (#509).
    /// iOS decides when (and whether) this runs.
    @MainActor
    private func followTripsInBackground() async {
        let now = Date()
        let followed = trips.upcoming(now: now.addingTimeInterval(-15 * 60)).filter {
            trips.activeTripId == $0.id || LiveTripActivity.isRunning($0.id)
        }
        let allowed = await DelayNotifier.isAllowed()
        // Asked for before the requests: one failed refresh (a tunnel) must not end the checks for a trip.
        LineAlertMonitor.scheduleBackgroundCheck(forTrips: !followed.isEmpty, tripsAt: allowed ? DelayNotifier.nextCheck(trips, now: now) : nil)
        for trip in followed {
            guard let fresh = try? await TripRefreshCoordinator.shared.refresh(route: trip.itinerary),
                  trips.update(trip, with: fresh) else { continue }
            if let updated = trips.trip(trip.id) {
                // The reminders and change alerts move with the new times here too: once stored, the next
                // refresh in the app sees no difference any more and would never move them.
                await TripSession.follow(trip, to: updated)
                await ChangeRiskNotifier.follow(updated)
                await DelayNotifier.follow(updated, in: trips)
            }
        }
        let due = await DelayNotifier.dueTrips(trips, now: now).subtracting(followed.map(\.id))
        for trip in trips.upcoming(now: now) where due.contains(trip.id) {
            await SavedTripView.refresh(trip, in: trips)
        }
        DelayNotifier.tidy(trips)
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips
    @Environment(PassStore.self) private var passes
    @Environment(FavoritesStore.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(LocationManager.self) private var location
    /// The launch animation, while the first departures load underneath.
    @State private var splash = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Width of the window: the iPad layout needs room for the panel and the map.
    @State private var rootWidth: CGFloat = 0
    /// Set in onAppear, not at init: an iPad app on a Mac (Designed for iPad) presented the cover in the
    /// very first render pass without the injected LocationManager and crashed at launch (build 67, macOS 27.2).
    @State private var onboarding = false
    /// A fresh install gets the onboarding, not the "What's new" note.
    @State private var freshInstall = OnboardingView.needed
    @AppStorage(OnboardingView.doneKey) private var onboardingDone = false
    /// "Show me around" in the onboarding: the guided tour starts once the cover is gone.
    @State private var tourAfterOnboarding = false

    var body: some View {
        tabs
            // The guided tour (onboarding, or again from Settings) over the tabs, under the splash.
            .overlay { TourOverlay() }
            .overlay {
                if splash && !skipSplash {
                    LaunchSplash()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .onAppear {
                TourGuide.shared.showTab = { [app] tab in app.tab = tab }
                if OnboardingView.needed && !onboardingDone { onboarding = true }
            }
            .task(id: skipSplash || app.firstBoardReady) {
                guard splash else { return }
                if !skipSplash && !app.firstBoardReady {
                    // A change of task ID cancels the timeout as soon as the board is ready.
                    do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                withAnimation(skipSplash ? nil : .easeOut(duration: 0.12)) { splash = false }
            }
            .fullScreenCover(isPresented: $onboarding, onDismiss: {
                guard tourAfterOnboarding else { return }
                tourAfterOnboarding = false
                TourGuide.shared.start()
            }) {
                // Passed on explicitly: presentations don't always inherit the scene's @Observable objects.
                OnboardingView(onTour: { tourAfterOnboarding = true })
                    .environment(location)
                    .environment(favorites)
            }
            .onChange(of: onboardingDone) { _, done in if done { onboarding = false } }
            // The tour ended (also before its location step): the location runs as on every start.
            .onChange(of: TourGuide.shared.isActive) { _, active in if !active { location.start() } }
            // After each update: what's new and the wish list (after onboarding, never over it).
            .whatsNew(freshInstall: freshInstall, ready: onboardingDone && !onboarding && !splash)
    }

    /// Only cover an ordinary Nearby launch while waiting for the first board.
    private var skipSplash: Bool {
        reduceMotion || onboarding || app.tab != .nearby || app.showGoNow
            || app.deepLink != nil || app.sharedTicketFile != nil
    }

    @AppStorage(TabBar.ticketsKey) private var showsTicketsTab = true

    @ViewBuilder
    private var tabs: some View {
        @Bindable var app = app
        let wide = WideLayout.isWide(width: rootWidth, sizeClass: sizeClass)
        Group {
            if #available(iOS 18, *) {
                AdaptiveTabs(tab: $app.tab, wide: wide)
            } else {
                TabView(selection: $app.tab) {
                    RootTab.content(.nearby, wide: wide)
                        .tabItem { Label("Nearby", systemImage: "location.circle") }
                        .tag(AppTab.nearby)
                    RootTab.content(.plan, wide: wide)
                        .tabItem { Label("Plan", systemImage: "calendar") }
                        .tag(AppTab.plan)
                    // Wish #44: the Tickets tab can be hidden (Settings → General); a ticket opened
                    // from outside still shows it.
                    if showsTicketsTab || app.tab == .tickets {
                        RootTab.content(.tickets, wide: wide)
                            .tabItem { Label("Tickets", systemImage: "ticket") }
                            .tag(AppTab.tickets)
                    }
                    RootTab.content(.favorites, wide: wide)
                        .tabItem { Label("Saved", systemImage: "star") }
                        .tag(AppTab.favorites)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rootWidth = $0 }
        .sheet(item: $app.sharedTicketFile) { file in
            PassImportView(sharedURL: file.url)
        }
        // Optional automatic ride detection (#239): "On the U3 to …?" with the likely rides.
        .sheet(item: detectedRide) { DetectedRideView(suggestion: $0) }
        .sheet(item: $app.sharedTimetableFile) { file in
            NavigationStack {
                OwnTimetablesView(sharedFile: file.url)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { app.sharedTimetableFile = nil }
                        }
                    }
            }
        }
        // Full screen, not a sheet: a sheet could still be swiped away while pulling the trip panel
        // down ("the live view is suddenly gone"). It closes with Minimize or Done only.
        .fullScreenCover(item: tripLink) { id in
            NavigationStack {
                SavedTripView(tripId: id.value)
                    .toolbar {
                        // A started trip keeps running when the screen closes: it moves down into the live bar.
                        if trips.activeTrip?.id == id.value {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { app.deepLink = nil } label: {
                                    Label(L10n.t("Minimize"), systemImage: "chevron.down")
                                }
                                .accessibilityIdentifier("minimizeTrip")
                            }
                        } else {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { app.deepLink = nil } }
                        }
                    }
            }
            #if DEBUG
            .modifier(GuideAudit())
            #endif
            // Swiping the trip panel all the way down closed the whole screen ("the live trip
            // disappears"); a started trip closes with Minimize only.
            .interactiveDismissDisabled(trips.activeTrip?.id == id.value)
        }
        .sheet(item: ticketLink) { link in
            NavigationStack {
                Group {
                    switch link {
                    case .ticket(let id?):
                        if let pass = passes.pass(linkedTo: id) { PassDetailView(passId: pass.id) } else { TripPassesView() }
                    case .tripTickets(let tripId):
                        TripPassesView(tripId: tripId, at: trips.trip(tripId)?.startTime ?? .now)
                    default:
                        TripPassesView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { app.deepLink = nil } }
                }
            }
            .dynamicTypeSize(dynamicTypeSize)
        }
        .sheet(item: routeLink) { ref in
            NavigationStack {
                SharedRouteView(route: ref.route)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { app.deepLink = nil } }
                    }
            }
        }
        .sheet(item: stopLink) { stop in
            NavigationStack {
                StopDeparturesView(stopId: stop.id, name: stop.name, coordinate: stop.coordinate)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { app.deepLink = nil } }
                    }
            }
        }
        .onChange(of: app.deepLink) { _, link in
            guard case .go(let role) = link else { return }
            app.deepLink = nil
            if let place = favorites.place(for: role) {
                app.goNow(to: place, source: .favorite)
            } else {
                app.tab = .favorites // Home/Work not set yet: that is where it is set.
            }
        }
        .onChange(of: app.tab) { _, tab in HangLog.shared.note("tab \(tab)") }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            TransitousClient.shared.releaseMemory(background: false)
        }
        .task(id: scenePhase) {
            switch scenePhase {
            case .active:
                HangLog.shared.note("app active"); HangLog.shared.scene(active: true)
                // Saved places and routes from other phones (Publit account, only with sync on).
                Task { await AccountStore.shared.syncIfDue() }
                // Tickets from Wallet passes that update themselves (#325), each at most every 6 hours.
                Task { await WalletPassRefresher.refresh(passes) }
                // Newer editions of downloaded timetables (only on Wi-Fi, only when theirs is two weeks old).
                Task { await OfflineAreaStore.shared.updateIfDue() }
                // And from iCloud (only with "Sync with iCloud" on).
                ICloudSync.shared.refresh()
            case .inactive: HangLog.shared.note("app inactive")
            case .background:
                HangLog.shared.note("app background"); HangLog.shared.scene(active: false)
                trips.flushPendingSave()
                TransitousClient.shared.releaseMemory(background: true)
            @unknown default: break
            }
            if scenePhase == .background {
                LineAlertMonitor.scheduleBackgroundCheck(forTrips: trips.activeTrip != nil || !trips.upcoming(now: .now).filter {
                    $0.startTime.timeIntervalSinceNow < LiveTripActivity.maxLead && LiveTripActivity.isRunning($0.id) }.isEmpty,
                    tripsAt: DelayNotifier.nextCheck(trips))
                // On board with the location-based get-off alert: the location keeps running.
                location.setTripTracking(GetOffAlerts.wantsTracking(trips.activeTrip) || TripLearningSession.wantsTracking(trips.activeTrip))
                location.pause()
                // Nothing updates a Live Activity without the app: it goes by itself after the arrival.
                // Except for the started trip the location goes on following: the app keeps running for
                // it, so its activity stays live (Dynamic Island, delays, next stop).
                let followed = location.tripTracking ? trips.activeTripId : nil
                await LiveTripActivity.handOver({ trips.trip($0) }, keeping: followed)
                if let followed, let trip = trips.trip(followed) {
                    // No fix may come at the end (underground, phone lying still): the activity is ended
                    // after the arrival all the same, so a finished trip never stays on the lock screen.
                    let wait = max(5, trip.endTime.addingTimeInterval(LiveTripActivity.afterArrival + 5).timeIntervalSinceNow)
                    Task { @MainActor [trips] in
                        try? await Task.sleep(for: .seconds(wait))
                        guard UIApplication.shared.applicationState != .active else { return }
                        await LiveTripActivity.handOver { trips.trip($0) }
                    }
                }
            }
            // Keep running Live Activities current while the app is open.
            guard scenePhase == .active else { return }
            // On a first start the onboarding or the tour asks for the location, with the reason first.
            if onboardingDone, TourGuide.shared.step?.kind != .location { location.start() }
            Task.detached(priority: .utility) { await PartnerLinks.refresh() }
            // Opt-in ride detection (#239): opening Publit in a vehicle is a good moment to ask.
            if RideDetection.isEnabled {
                Task { await AutoRideDetector.shared.check { await location.freshCoordinate(maxAge: 120, wait: 4) } }
            }
            // Each fix on board: the get-off alert by location (#69); off again after the ride.
            location.onFix = { [trips, location] fix in
                // The following ends (trip over or ended): in the background its Live Activity is handed over now.
                let trip = trips.activeTrip
                let getOff = GetOffAlerts.wantsTracking(trip), learn = TripLearningSession.wantsTracking(trip)
                guard let trip, getOff || learn else {
                    let was = location.tripTracking
                    location.setTripTracking(false)
                    guard was, UIApplication.shared.applicationState != .active else { return }
                    location.pause()
                    Task { await LiveTripActivity.handOver { trips.trip($0) } }
                    return
                }
                if getOff {
                    Task { await GetOffAlerts.handle(fix, trip: trip) }
                    // Wrong vehicle or past the stop (#235, #236): from the same fixes, on the device only.
                    Task { await RideWatch.shared.handle(fix, trip: trip) }
                    // Caught an earlier or later run of the same line: the trip follows it.
                    Task { await RunSwitchWatch.shared.handle(fix, trip: trip, trips: trips) }
                }
                // With the screen locked nothing else refreshes the trip (learning does it itself below).
                if getOff, !learn, UIApplication.shared.applicationState != .active {
                    Task { await TripSession.refreshIfDue(trip, in: trips) }
                }
                // Learn from my trips and change alerts on foot (on the device only).
                if learn { Task { await TripLearningSession.handle(fix, trip: trip, trips: trips) } }
            }
            // Where open timetable data is missing changes every week; get the newest map of it.
            Task.detached(priority: .utility) { await CoverageAtlasStore.shared.refreshIfNeeded() }
            // Notices from Publit to everyone (one small public file, at most every three hours).
            Task { await PublitNoticeStore.shared.refreshIfNeeded() }
            for trip in await LiveTripActivity.resume({ trips.trip($0) }) {
                LiveTripActivity.start(trip, hasTicket: !passes.passes(forTrip: trip.id, at: trip.startTime).isEmpty)
            }
            await LineAlertMonitor.check()
            await CommuteMonitor.check()
            while !Task.isCancelled {
                let wait = await refreshLiveTrips()
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    private struct ID: Identifiable { let value: String; var id: String { value } }

    /// Shown only while the app is in front and no trip is running (a sheet over the trip would be in the way).
    private var detectedRide: Binding<AutoRideDetector.Suggestion?> {
        Binding(get: {
            guard scenePhase == .active, trips.activeTrip == nil,
                  let s = AutoRideDetector.shared.suggestion, s.isCurrent(at: .now) else { return nil }
            return s
        }, set: { if $0 == nil, AutoRideDetector.shared.suggestion != nil { AutoRideDetector.shared.dismiss() } })
    }

    private struct StopRef: Identifiable {
        let id: String, name: String, coordinate: LatLon
    }

    private var stopLink: Binding<StopRef?> {
        Binding(get: {
            if case .stop(let id, let name, let lat, let lon) = app.deepLink {
                return StopRef(id: id, name: name, coordinate: LatLon(lat: lat, lon: lon))
            }
            return nil
        }, set: { if $0 == nil { app.deepLink = nil } })
    }

    private struct RouteRef: Identifiable { let route: SharedRoute; var id: String { route.query } }

    private var routeLink: Binding<RouteRef?> {
        Binding(get: {
            if case .route(let r) = app.deepLink { return RouteRef(route: r) }
            return nil
        }, set: { if $0 == nil { app.deepLink = nil } })
    }

    private var tripLink: Binding<ID?> {
        Binding(get: {
            if case .trip(let id) = app.deepLink { return ID(value: id) }
            return nil
        }, set: { if $0 == nil { app.deepLink = nil } })
    }

    private var ticketLink: Binding<DeepLink?> {
        Binding(get: {
            switch app.deepLink {
            case .ticket, .tripTickets: return Features.passes ? app.deepLink : nil
            default: return nil
            }
        }, set: { if $0 == nil { app.deepLink = nil } })
    }

    /// Refreshes the trips with a running Live Activity; returns the seconds until the next refresh.
    private func refreshLiveTrips() async -> TimeInterval {
        let now = Date()
        for trip in trips.upcoming(now: now.addingTimeInterval(-15 * 60)) where LiveTripActivity.isRunning(trip.id) || trips.activeTripId == trip.id {
            if let fresh = try? await TripRefreshCoordinator.shared.refresh(route: trip.itinerary),
               trips.update(trip, with: fresh) {
                if let updated = trips.trip(trip.id) {
                    await LeaveReminder.follow(trip, to: updated)
                    await GetOffReminder.follow(from: trip.itinerary, to: updated.itinerary)
                    await TripChangeAlert.follow(trip.id, from: trip.itinerary, to: updated.itinerary)
                    await ArrivalUpdates.follow(updated)
                    // Changes recomputed with the new live data; warns when one becomes unlikely.
                    await ChangeRiskNotifier.follow(updated, here: trips.activeTripId == trip.id ? location.location.map {
                        LatLon(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) } : nil)
                    await DelayNotifier.follow(updated, in: trips)
                }
            }
            if let t = trips.trip(trip.id) { await LiveTripActivity.update(t) }
        }
        DelayNotifier.tidy(trips)
        // Trips with a leave reminder that start within 8 hours get their Live Activity now.
        for trip in trips.upcoming(now: now) where !LiveTripActivity.isRunning(trip.id) {
            if trips.wantsLiveActivity(trip.id), trip.startTime.timeIntervalSince(now) < LiveTripActivity.maxLead {
                LiveTripActivity.start(trip, hasTicket: !passes.passes(forTrip: trip.id, at: trip.startTime).isEmpty)
            }
        }
        location.setTripTracking(GetOffAlerts.wantsTracking(trips.activeTrip) || TripLearningSession.wantsTracking(trips.activeTrip))
        let live = trips.upcoming(now: Date().addingTimeInterval(-15 * 60)).filter { LiveTripActivity.isRunning($0.id) || trips.activeTripId == $0.id }
        return LiveRefresh.interval(live.map(\.itinerary))
    }
}

/// The four tabs: on iPhone in the tab bar, on iPad in the tab bar at the top that turns into a sidebar.
@available(iOS 18, *)
private struct AdaptiveTabs: View {
    @Binding var tab: AppTab
    let wide: Bool
    /// Wish #44: the Tickets tab can be hidden (Settings → General); a ticket opened from outside still shows it.
    @AppStorage(TabBar.ticketsKey) private var showsTickets = true

    var body: some View {
        TabView(selection: $tab) {
            Tab("Nearby", systemImage: "location.circle", value: AppTab.nearby) { RootTab.content(.nearby, wide: wide).tint(Color.ink) }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) { RootTab.content(.plan, wide: wide).tint(Color.ink) }
            if showsTickets || tab == .tickets {
                Tab("Tickets", systemImage: "ticket", value: AppTab.tickets) { RootTab.content(.tickets, wide: wide).tint(Color.ink) }
            }
            Tab("Saved", systemImage: "star", value: AppTab.favorites) { RootTab.content(.favorites, wide: wide).tint(Color.ink) }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Only the tab bar / sidebar itself: on a wide screen iPadOS fills the focused row with the
        // accent and writes white on it, which light ink made unreadable in dark mode (#367). The
        // screens inside keep ink, so buttons and links stay readable.
        .tint(wide ? Color.wideTint : Color.ink)
    }
}

/// What a tab shows: the iPhone screens in a navigation stack, or on a wide screen (iPad, iPhone Duo
/// unfolded) the map with a floating panel (Nearby, Plan) or a list with details beside it (Tickets, Saved).
enum RootTab {
    @MainActor @ViewBuilder
    static func content(_ tab: AppTab, wide: Bool) -> some View {
        switch tab {
        case .nearby:
            if wide { WideMapScreen { NearbyView() } } else { NavigationStack { NearbyView() }.liveTripBar() }
        case .plan:
            if wide { WideMapScreen { PlanView() } } else { NavigationStack { PlanView() }.liveTripBar() }
        case .tickets:
            if wide {
                WideSplitScreen(list: { PassWalletView() }, placeholder: L10n.t("Choose a ticket"), symbol: "ticket")
            } else {
                NavigationStack { PassWalletView() }.liveTripBar()
            }
        case .favorites:
            if wide {
                WideSplitScreen(list: { FavoritesView() }, placeholder: L10n.t("Choose a trip or place"), symbol: "star")
            } else {
                NavigationStack { FavoritesView() }.liveTripBar()
            }
        }
    }
}

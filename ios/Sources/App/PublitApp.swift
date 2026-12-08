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
    /// Profile → Appearance: the phone's choice, or light or dark (`AppearanceChoice`).
    @AppStorage(AppearanceChoice.defaultsKey) private var appearance = AppearanceChoice.system.rawValue
    @State private var showTransitousNotice = false
    @State private var updateNotice: SherlaneUpdateNotice?
    @State private var showCrashReport = false
    @Environment(\.scenePhase) private var scenePhase
    // Publit-core removed (Sherlane merge): the Publit account store is gone; the Sherlane account is SherlaneAuth.

    init() {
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
    }

    /// Pushes the device's saved trips to the account when signed in (`SherlaneJourneySyncRunner`). Local deletions are not yet
    /// passed on: `TripStore` keeps no record of them.
    private func syncSherlaneJourneys() async {
        await SherlaneJourneySyncRunner.sync(trips: trips.trips, deletedLocally: [])
    }

    @ViewBuilder
    private var appContent: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PUBLIT_UI_SAMPLE"] != nil { PresentationSampleView() }
        else { RootView() }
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
                // Publit-core removed (Sherlane merge): .environment(account)
                .tint(Color.ink)
                .toggleStyle(InkSwitchStyle())
                // The screenshot override first; otherwise Profile → Appearance (nil follows the phone).
                .preferredColorScheme(Self.forcedScheme ?? AppearanceChoice.stored(appearance).colorScheme)
                .onAppear {
                    // P8 (Sherlane merge): Transitous ids are dropped once, here, and the notice says so when something went.
                    if SherlaneTransitousMigration.runOnce(favorites: favorites, trips: trips) { showTransitousNotice = true }
                    if PendingCrashReport.hasReport { showCrashReport = true }
                }
                .alert(SherlaneTransitousMigration.noticeText, isPresented: $showTransitousNotice) {
                    Button("OK") {}
                }
                .sheet(isPresented: $showCrashReport) { PendingCrashReportSheet() }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let updateNotice {
                        Text(updateNotice == .required
                             ? L10n.t("This version of Publit is no longer supported. Update to keep using it.")
                             : L10n.t("A new version of Publit is available."))
                            .font(.footnote)
                            .padding(8)
                            .frame(maxWidth: .infinity)
                            .background(Color.secondary.opacity(0.15))
                    }
                }
                .task { updateNotice = await SherlaneAppVersion.check() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await syncSherlaneJourneys() } }
                    if phase == .active, PendingCrashReport.hasReport { showCrashReport = true }
                }
                .onReceive(SherlaneAuth.shared.$isSignedIn) { signedIn in
                    if signedIn { Task { await syncSherlaneJourneys() } }
                }
                .onOpenURL { app.open($0) }
                .onAppear {
                    app.applyDemo(ProcessInfo.processInfo.environment["PUBLIT_DEMO"])
                    if let tab = ProcessInfo.processInfo.environment["PUBLIT_TAB"] {
                        app.tab = tab == "trips" || tab == "saved" || tab == "lines" ? .trips : tab == "map" ? .map
                            : tab == "tickets" ? .tickets : tab == "profile" ? .profile : .home
                        app.showPlan = tab == "plan"
                    }
                    #if DEBUG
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
                    // Publit-core removed (Sherlane merge): account.attach(favorites:trips:)
                    // Opt-in "Sync with iCloud" (#59): saved places, settings and tickets in the person's own iCloud.
                    ICloudSync.shared.attach(favorites: favorites, passes: passes)
                }
                .onChange(of: favorites.items) { ICloudSync.shared.syncSoon() }
                .onChange(of: favorites.connections) { ICloudSync.shared.syncSoon() }
                .onChange(of: favorites.lines) { ICloudSync.shared.syncSoon() }
                .onChange(of: passes.passes) { ICloudSync.shared.syncSoon() }
                // Publit-core removed (Sherlane merge): account.syncSoon() on trip changes.
                .onChange(of: favorites.stops.count) { PublitShortcuts.updateAppShortcutParameters() }
                .onChange(of: favorites.items.count) { PublitShortcuts.updateAppShortcutParameters() }
                // Calendar events at "Work", "Zuhause" or a saved place's name route to that place.
                .onChange(of: favorites.items, initial: true) { _, items in CalendarSuggestions.shared.useSavedPlaces(items) }
        }
        // Saved lines checked for disruptions while the app is closed (iOS decides when).
        .backgroundTask(.appRefresh(LineAlertMonitor.taskId)) {
            LineAlertMonitor.scheduleBackgroundCheck()
            await LineAlertMonitor.check(minInterval: 10 * 60)
            // Started or remembered trips: live data again and the change alerts (iOS decides when this runs).
            await followTripsInBackground()
        }
    }

    /// In a background refresh: the started trip and trips with a running Live Activity get live data
    /// again and their changes checked. iOS decides when (and whether) this runs.
    @MainActor
    private func followTripsInBackground() async {
        let now = Date()
        for trip in trips.upcoming(now: now.addingTimeInterval(-15 * 60)) where trips.activeTripId == trip.id || LiveTripActivity.isRunning(trip.id) {
            // Asked for before the request: one failed refresh (a tunnel) must not end the checks for this trip.
            LineAlertMonitor.scheduleBackgroundCheck(forTrips: true)
            guard let fresh = try? await TripRefreshCoordinator.shared.refresh(route: trip.itinerary),
                  trips.update(trip.id, with: fresh, replacing: trip.itinerary) else { continue }
            if let updated = trips.trip(trip.id) {
                // The reminders and change alerts move with the new times here too: once stored, the next
                // refresh in the app sees no difference any more and would never move them.
                await TripSession.follow(trip, to: updated)
                await ChangeRiskNotifier.follow(updated)
            }
        }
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
                if splash {
                    LaunchSplash()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .onAppear {
                TourGuide.shared.showTab = { [app] tab in app.tab = tab }
                if OnboardingView.needed && !onboardingDone { onboarding = true }
            }
            .task { await endSplash() }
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

    /// At least 0.7 s (the animation), at most 2 s, ended earlier by the first board. Opened for a
    /// task (Siri "Route home", a control, a widget or a link) it steps aside at once.
    private func endSplash() async {
        let start = Date()
        while Date().timeIntervalSince(start) < 0.7, !openedForTask {
            try? await Task.sleep(for: .milliseconds(50))
        }
        while !openedForTask, !app.firstBoardReady, app.tab == .home, Date().timeIntervalSince(start) < 2 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        withAnimation(.easeOut(duration: openedForTask ? 0.15 : 0.3)) { splash = false }
    }

    /// Routes, a stop board, a trip or a ticket asked for from outside the app.
    private var openedForTask: Bool {
        app.showGoNow || app.deepLink != nil || app.sharedTicketFile != nil
    }

    @ViewBuilder
    private var tabs: some View {
        @Bindable var app = app
        let wide = WideLayout.isWide(width: rootWidth, sizeClass: sizeClass)
        Group {
            if #available(iOS 18, *) {
                AdaptiveTabs(tab: $app.tab, wide: wide)
            } else {
                TabView(selection: $app.tab) {
                    RootTab.content(.home, wide: wide)
                        .tabItem { Label("Home", systemImage: "house") }
                        .tag(AppTab.home)
                    RootTab.content(.trips, wide: wide)
                        .tabItem { Label("Trips", systemImage: "list.bullet.rectangle") }
                        .tag(AppTab.trips)
                    RootTab.content(.map, wide: wide)
                        .tabItem { Label("Map", systemImage: "map") }
                        .tag(AppTab.map)
                    RootTab.content(.tickets, wide: wide)
                        .tabItem { Label("Tickets", systemImage: "ticket") }
                        .tag(AppTab.tickets)
                    RootTab.content(.profile, wide: wide)
                        .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                        .tag(AppTab.profile)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rootWidth = $0 }
        // Plan is not a tab: it opens over the tabs from Home, Trips and links.
        .fullScreenCover(isPresented: $app.showPlan) { PlanCover() }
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
                app.tab = .home // Home/Work not set yet: that is where it is set (on Home).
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
                // Tickets from Wallet passes that update themselves (#325), each at most every 6 hours.
                Task { await WalletPassRefresher.refresh(passes) }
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
                    $0.startTime.timeIntervalSinceNow < LiveTripActivity.maxLead && LiveTripActivity.isRunning($0.id) }.isEmpty)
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
            // Publit-core removed (Sherlane merge): PartnerLinks.refresh() asked Publit's /v1/partners.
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
            for trip in await LiveTripActivity.resume({ trips.trip($0) }) {
                LiveTripActivity.start(trip, hasTicket: !passes.passes(forTrip: trip.id, at: trip.startTime).isEmpty)
            }
            await LineAlertMonitor.check()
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
               trips.update(trip.id, with: fresh, replacing: trip.itinerary) {
                if let updated = trips.trip(trip.id) {
                    await LeaveReminder.follow(trip, to: updated)
                    await GetOffReminder.follow(from: trip.itinerary, to: updated.itinerary)
                    await TripChangeAlert.follow(trip.id, from: trip.itinerary, to: updated.itinerary)
                    await ArrivalUpdates.follow(updated)
                    // Changes recomputed with the new live data; warns when one is missed or tight.
                    await ChangeRiskNotifier.follow(updated, here: trips.activeTripId == trip.id ? location.location.map {
                        LatLon(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) } : nil)
                }
            }
            if let t = trips.trip(trip.id) { await LiveTripActivity.update(t) }
        }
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

/// The five tabs: on iPhone in the tab bar, on iPad in the tab bar at the top that turns into a sidebar.
@available(iOS 18, *)
private struct AdaptiveTabs: View {
    @Binding var tab: AppTab
    let wide: Bool

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) { RootTab.content(.home, wide: wide) }
            Tab("Trips", systemImage: "list.bullet.rectangle", value: AppTab.trips) { RootTab.content(.trips, wide: wide) }
            Tab("Map", systemImage: "map", value: AppTab.map) { RootTab.content(.map, wide: wide) }
            Tab("Tickets", systemImage: "ticket", value: AppTab.tickets) { RootTab.content(.tickets, wide: wide) }
            Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) { RootTab.content(.profile, wide: wide) }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// The native Plan screen over the tabs, closed with Done.
private struct PlanCover: View {
    @Environment(AppState.self) private var app

    var body: some View {
        NavigationStack {
            PlanView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { app.showPlan = false } }
                }
        }
        .liveTripBar()
    }
}

/// What a tab shows: the iPhone screens in a navigation stack, or on a wide screen (iPad, iPhone Duo
/// unfolded) a list with details beside it, and the map full width (Map).
enum RootTab {
    @MainActor @ViewBuilder
    static func content(_ tab: AppTab, wide: Bool) -> some View {
        switch tab {
        case .home:
            if wide {
                WideSplitScreen(list: { HomeView() }, placeholder: L10n.t("Choose a stop or trip"), symbol: "house")
            } else {
                NavigationStack { HomeView() }.liveTripBar()
            }
        case .trips:
            if wide {
                WideSplitScreen(list: { TripsView() }, placeholder: L10n.t("Choose a trip"), symbol: "list.bullet.rectangle")
            } else {
                NavigationStack { TripsView() }.liveTripBar()
            }
        case .map:
            OurMapScreen(showsDone: false).tourTarget(.stationMap)
        case .tickets:
            if wide {
                WideSplitScreen(list: { TicketsTabView() }, placeholder: L10n.t("Choose a ticket"), symbol: "ticket")
            } else {
                NavigationStack { TicketsTabView() }.liveTripBar()
            }
        case .profile:
            if wide {
                WideSplitScreen(list: { ProfileView() }, placeholder: L10n.t("Choose a setting"), symbol: "person.crop.circle")
            } else {
                NavigationStack { ProfileView() }.liveTripBar()
            }
        }
    }
}

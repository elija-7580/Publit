import SwiftUI

/// Settings and credits, behind the gear in the top-left corner of every tab.
/// Credits for the data sources live here once instead of under every list.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TicketStore.self) private var tickets
    @AppStorage("mapLines") private var mapLines = true
    @AppStorage(GetOffAlert.defaultsKey) private var getOffAlert = GetOffAlert.default.rawValue
    @AppStorage(LiveActivityStops.defaultsKey) private var liveActivityStops = false
    @AppStorage(RideWatch.enabledKey) private var rideCheck = true
    @AppStorage(RideEstimator.defaultsKey) private var estimateUnderground = true
    @AppStorage("mapVehicles") private var mapVehicles = true
    @AppStorage("mapOverviewLines") private var mapOverviewLines = true
    @AppStorage("mapOverviewVehiclesOn") private var mapOverviewVehicles = false
    @AppStorage(VehicleIconKind.defaultsKey) private var mapVehicleIcons = false
    @AppStorage("mapSharing") private var mapSharing = false
    @AppStorage("routeTimelines") private var routeTimelines = true
    @AppStorage(InkDot2.key) private var inkDot2 = false
    @AppStorage(LineAlertMonitor.enabledKey) private var lineAlerts = false
    @AppStorage(LiveOverlay.defaultsKey) private var extraLive = true
    @AppStorage(StationExits.enabledKey) private var exitNumbers = true
    @AppStorage("mapBase") private var mapBase = MapBase.defaultValue
    @AppStorage("mapPOI") private var mapPOI = false
    @AppStorage(DirectionsApp.defaultsKey) private var directionsApp = DirectionsApp.apple.rawValue
    @AppStorage(SearchProvider.defaultsKey) private var searchProvider = SearchProvider.transitous.rawValue
    @AppStorage(GooglePlaces.keyDefaultsKey) private var googleKey = ""
    @AppStorage(MapProvider.defaultsKey) private var mapProvider = MapProvider.apple.rawValue
    @AppStorage(StartTab.defaultsKey) private var startTab = StartTab.nearby.rawValue
    @AppStorage(StartTab.stopKey) private var startStop = ""
    @AppStorage(TabBar.ticketsKey) private var ticketsTab = true
    @AppStorage(TicketPrompts.key) private var showTicketPrompts = true
    @AppStorage(NearbyPrefs.hiddenKey) private var nearbyHidden = ""
    @AppStorage(NearbyPrefs.lessKey) private var nearbyLess = ""
    @AppStorage(NearbyPrefs.hiddenLinesKey) private var nearbyHiddenLines = ""
    @Environment(FavoritesStore.self) private var favorites
    @State private var icloud = ICloudSync.shared
    @AppStorage(WatchSettings.ticketsKey) private var watchTickets = true
    @AppStorage(StationViews.platformMapKey) private var platformMap = true
    @AppStorage(StationViews.byPlatformKey) private var byPlatform = false
    @AppStorage(StationViews.changeGuideKey) private var changeGuide = true
    @AppStorage(StopPhotos.enabledKey) private var stationPhotos = true
    @AppStorage(NearbyMap.defaultsKey) private var nearbyMap = true
    @AppStorage(MapAtTop.defaultsKey) private var mapAtTop = MapAtTop.defaultValue
    @State private var exportURL: URL?
    @State private var summary: HangLog.Summary?
    @State private var reportURL: URL?
    @State private var showWishes = false
    @State private var showSupport = false
    /// "Report a problem" from the start page: by email or on GitHub.
    @State private var showReport = false
    @Environment(\.openURL) private var openURL
    /// The latest "What's new" story, again on request.
    @State private var showStory = false
    /// Text in the settings search.
    @State private var query = ""

    /// Version, device and what Publit recorded, under every report (email or GitHub).
    private var reportFooter: String {
        let s = summary ?? HangLog.Summary()
        return """
        Publit \(AppInfo.version) (\(AppInfo.build)) · \(HangLog.device) · iOS \(UIDevice.current.systemVersion)
        Recorded: \(s.freezes) freezes, \(s.errors) failed requests, \(s.crashes) crashes, \(s.exits) unexpected exits
        """
    }

    /// A new GitHub issue with version, device and counts filled in; the diagnostics file is attached by hand.
    private var issueURL: URL {
        let body = """
        **What happened?**


        **What did you expect?**


        ---
        \(reportFooter)
        If you can, attach the file from Settings → Diagnostics → Share diagnostics.
        """
        var c = URLComponents(url: AppInfo.repositoryURL.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "body", value: body)]
        return c?.url ?? AppInfo.repositoryURL
    }

    /// An email to support with version and device filled in: no GitHub account needed
    /// (tester feedback 2 Dec 2026: "where can I report minor bugs?").
    private var mailURL: URL? {
        let body = """
        What happened?


        What did you expect?


        ---
        \(reportFooter)
        """
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = AppInfo.supportEmail
        c.queryItems = [URLQueryItem(name: "subject", value: "Publit \(AppInfo.version) (\(AppInfo.build)): problem"),
                        URLQueryItem(name: "body", value: body)]
        return c.url
    }

    /// Saved stops for the start screen (Home and Work too, when they are stops).
    private var savedStops: [SavedPlace] { favorites.items.filter(\.isStop) }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    // Publit is a community project: what comes next is voted on, so this comes first.
                    Section {
                        // A normal row: card and "What's new" share one rounded group.
                        CommunityCard(open: { showWishes = true }, support: { showSupport = true }, boxed: false)
                            .padding(.vertical, 6)
                        if ReleaseStory.all.first != nil {
                            Button { showStory = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "sparkles")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.signature)
                                        .frame(width: 28, height: 28)
                                        .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .accessibilityHidden(true)
                                    Text(L10n.t("What's new in Publit")).foregroundStyle(Color.ink)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                            .accessibilityIdentifier("settingsWhatsNew")
                        }
                        // The guided tour of the first start, again: Settings closes and the tour begins.
                        Button {
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(450))
                                TourGuide.shared.start()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "hand.tap")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.signature)
                                    .frame(width: 28, height: 28)
                                    .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .accessibilityHidden(true)
                                Text(L10n.t("Take the tour")).foregroundStyle(Color.ink)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .accessibilityIdentifier("settingsTour")
                        // Found at once, not only under Diagnostics: by email (no account) or on GitHub.
                        Button { showReport = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "exclamationmark.bubble")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.signature)
                                    .frame(width: 28, height: 28)
                                    .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .accessibilityHidden(true)
                                Text(L10n.t("Report a problem")).foregroundStyle(Color.ink)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .accessibilityIdentifier("settingsReport")
                        .confirmationDialog(L10n.t("Report a problem"), isPresented: $showReport, titleVisibility: .visible) {
                            Button(L10n.t("By email")) {
                                // No mail app set up: GitHub instead, so the tap still leads somewhere.
                                if let mailURL {
                                    openURL(mailURL) { opened in if !opened { openURL(issueURL) } }
                                } else {
                                    openURL(issueURL)
                                }
                            }
                            Button(L10n.t("On GitHub (account needed)")) { openURL(issueURL) }
                        } message: {
                            Text(L10n.t("Tell us what went wrong. Version and device are filled in for you."))
                        }
                    } header: {
                        Text(L10n.t("Community"))
                    }
                    // The optional Publit account: sign in, tickets, saved places and routes online.
                    Section {
                        AccountSettingsRow()
                    }
                    Section {
                        ForEach(SettingsCategory.allCases.filter(\.isShown)) { c in categoryLink(c) }
                    }
                } else {
                    // Every single setting can be found: a match opens the page it is on.
                    let hits = SettingsCategory.search(query)
                    Section {
                        if hits.isEmpty {
                            Text("No settings match your search.").foregroundStyle(.secondary)
                        }
                        ForEach(hits, id: \.title) { hit in
                            NavigationLink { page(hit.category) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: hit.title).foregroundStyle(Color.ink)
                                    Text(verbatim: hit.category.title).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .readableWidth()
            .inkList()
            #if DEBUG
            .background { if LayoutAudit.enabled { LayoutMarker(name: "settings") } }
            #endif
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search settings"))
            // Once per opening, on the list: on the section it ran again each time the section scrolled
            // back in, and rows appearing and disappearing made the screen jump back and forth.
            .task {
                guard summary == nil else { return }
                let loaded = await Task.detached(priority: .utility) {
                    (HangLog.shared.summary, HangLog.shared.writeReport(), DataExport.write())
                }.value
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    summary = loaded.0
                    reportURL = loaded.1
                    exportURL = loaded.2
                }
            }
            .navigationDestination(isPresented: $showWishes) { WishesView() }
            .navigationDestination(isPresented: $showSupport) { SupportView() }
            .fullScreenCover(isPresented: $showStory) {
                if let story = ReleaseStory.all.first {
                    ReleaseStoryView(story: story, onClose: { showStory = false })
                }
            }
            .navigationTitle("Settings")
            .screenTrail("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
    /// One category on the start page: a symbol in a soft tile, the name, and its current value where there is one.
    private func categoryLink(_ c: SettingsCategory) -> some View {
        NavigationLink { page(c) } label: {
            HStack(spacing: 12) {
                Image(systemName: c.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 28, height: 28)
                    .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: c.title).foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                if let value = value(of: c) {
                    Text(verbatim: value).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityIdentifier("settings-\(c.rawValue)")
    }

    /// The value next to a category: what is set without opening it.
    private func value(of c: SettingsCategory) -> String? {
        switch c {
        case .general:
            switch startTab {
            case StartTab.plan.rawValue: return L10n.t("Plan")
            case StartTab.stop.rawValue: return savedStops.first { $0.id == startStop }?.name ?? L10n.t("Nearby")
            default: return L10n.t("Nearby")
            }
        case .search: return SearchProvider(rawValue: searchProvider)?.title
        case .about: return AppInfo.version
        default: return nil
        }
    }

    /// The page of one category: its sections as before, in one short list; offline timetables are a screen of their own.
    @ViewBuilder
    private func page(_ c: SettingsCategory) -> some View {
        if c == .offline { OfflineTimetablesView() } else { sections(c) }
    }

    private func sections(_ c: SettingsCategory) -> some View {
        List {
            switch c {
            case .offline: EmptyView()
            case .general: generalSections
            case .travel: travelSections
            case .map: mapSections
            case .stations: stationSections
            case .search: searchSections
            case .tickets: ticketSections
            case .notifications: notificationSections
            case .data: dataSections
            case .diagnostics: diagnosticSections
            case .about: aboutSections
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle(Text(verbatim: c.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var generalSections: some View {
        Section {
            Picker(L10n.t("Start screen"), systemImage: "house", selection: $startTab) {
                Text("Nearby").tag(StartTab.nearby.rawValue)
                Text("Plan").tag(StartTab.plan.rawValue)
                Text("A saved stop").tag(StartTab.stop.rawValue)
            }
            .accessibilityIdentifier("startTab")
            if startTab == StartTab.stop.rawValue, !savedStops.isEmpty {
                Picker(L10n.t("Stop"), systemImage: "mappin.and.ellipse", selection: $startStop) {
                    ForEach(savedStops) { Text(verbatim: $0.name).tag($0.id) }
                }
                .accessibilityIdentifier("startStop")
            }
        } footer: {
            if startTab == StartTab.stop.rawValue {
                if savedStops.isEmpty {
                    Text("Save a stop with the star on its departures first.")
                }
            }
        }
        .onChange(of: startTab) { _, tab in
            // Picking "A saved stop" chooses the first one; the picker above changes it.
            if tab == StartTab.stop.rawValue, !savedStops.contains(where: { $0.id == startStop }) {
                startStop = savedStops.first?.id ?? ""
            }
        }
        // Wish #44: people without tickets in Publit leave the Tickets tab out.
        if Features.passes || Features.tickets {
            Section {
                Toggle(L10n.t("Tickets tab"), systemImage: "ticket", isOn: $ticketsTab)
                    .accessibilityIdentifier("ticketsTabToggle")
            } header: {
                Text(L10n.t("Tab bar"))
            } footer: {
                Text(L10n.t("Without the tab, your tickets are in Settings → Tickets."))
            }
        }
        Section {
            Toggle(L10n.t("Single ticket"), systemImage: "ticket", isOn: $showTicketPrompts)
                .accessibilityIdentifier("ticketPromptsToggle")
        } header: {
            Text(L10n.t("Suggestions"))
        } footer: {
            Text(verbatim: L10n.f("%@ · %@", L10n.t("Fare information"),
                                  L10n.f("%@ · %@", L10n.t("Buy tickets"), L10n.t("Add ticket for this trip"))))
        }
    }

    @ViewBuilder
    private var travelSections: some View {
        Section {
            Picker(L10n.t("Get-off alert"), systemImage: "bell.badge", selection: $getOffAlert) {
                ForEach(GetOffAlert.allCases) { a in Text(verbatim: a.title).tag(a.rawValue) }
            }
            .accessibilityIdentifier("settingGetOffAlert")
            Toggle(L10n.t("Wrong vehicle and missed stop"), systemImage: "exclamationmark.triangle", isOn: $rideCheck)
                .disabled(getOffAlert == GetOffAlert.timeOnly.rawValue)
                .accessibilityIdentifier("settingRideCheck")
            Toggle(L10n.t("Estimate the position underground"), systemImage: "location.slash", isOn: $estimateUnderground)
                .disabled(getOffAlert == GetOffAlert.timeOnly.rawValue)
                .accessibilityIdentifier("settingEstimateUnderground")
            Toggle(L10n.t("Live Activity: stops instead of time"), systemImage: "list.number", isOn: $liveActivityStops)
                .disabled(getOffAlert == GetOffAlert.timeOnly.rawValue)
                .accessibilityIdentifier("settingLiveActivityStops")
        } header: {
            Text(L10n.t("Started trips"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                // #300: what the get-off alert does, in one line, first (easy to find with VoiceOver).
                Text(L10n.t("Get-off alert: a notification with sound before your stop, so you know when to get off."))
                Text(L10n.t("Uses your location during the ride, also with the screen locked, so the alert comes on time even when the vehicle is early or late. Without a reliable location it comes about two minutes before the arrival. The location stays on your iPhone."))
            }
        }
        RideDetectionSettingsSection()
        Section(L10n.t("Travel preferences")) {
            RouteOptionsButton()
            Toggle(L10n.t("Show connection timelines"), systemImage: "chart.bar.xaxis", isOn: $routeTimelines)
            NavigationLink { ConnectionGuideView() } label: { Label(L10n.t("How to read connections"), systemImage: "questionmark.circle") }
        }
        SmartRoutingSettingsSection()
        CalendarSettingsSection()
        Section {
            Toggle(L10n.t("Ink & Dot 2.0"), systemImage: "circle.dotted.circle", isOn: $inkDot2)
                .accessibilityIdentifier("settingInkDot2")
        } header: {
            Text(L10n.t("Experiments"))
        } footer: {
            Text(L10n.t("A calmer design for the live trip and changes."))
        }
    }

    @ViewBuilder
    private var mapSections: some View {
        // #510: the same choice as the hide key on the map itself.
        Section {
            Toggle(L10n.t("Map at the top"), systemImage: "rectangle.topthird.inset.filled", isOn: $mapAtTop)
                .accessibilityIdentifier("settingMapAtTop")
        } footer: {
            Text(L10n.t("The map above the list on Nearby, stops, routes, trips and lines. While it is hidden, it is not loaded and the list has the room. “Show map” brings it back."))
        }
        Section {
            Toggle(L10n.t("Map"), systemImage: "map", isOn: $nearbyMap)
                .disabled(!mapAtTop)
                .accessibilityIdentifier("settingNearbyMap")
        } header: {
            Text(L10n.t("Nearby"))
        }
        Section {
            Picker(L10n.t("Map provider"), systemImage: "globe", selection: $mapProvider) {
                ForEach(MapProvider.available) { Text($0.title).tag($0.rawValue) }
            }
            .accessibilityIdentifier("mapProvider")
            Picker(L10n.t("Map style"), systemImage: "paintbrush", selection: $mapBase) {
                ForEach(MapBase.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Toggle(L10n.t("Points of interest"), systemImage: "mappin", isOn: $mapPOI)
            Toggle(L10n.t("Lines"), systemImage: "point.topleft.down.to.point.bottomright.curvepath", isOn: $mapLines)
            Toggle(L10n.t("Vehicles"), systemImage: "tram", isOn: $mapVehicles)
            Toggle(L10n.t("Vehicles as icons"), systemImage: "bus", isOn: $mapVehicleIcons)
                .disabled(!mapVehicles)
                .accessibilityIdentifier("settingVehicleIcons")
            Toggle(L10n.t("Lines when zoomed out"), systemImage: "arrow.up.left.and.arrow.down.right", isOn: $mapOverviewLines)
                .disabled(!mapLines)
                .accessibilityIdentifier("settingOverviewLines")
            Toggle(L10n.t("Vehicles when zoomed out"), systemImage: "arrow.down.right.and.arrow.up.left", isOn: $mapOverviewVehicles)
                .disabled(!mapVehicles)
                .accessibilityIdentifier("settingOverviewVehicles")
            Toggle(L10n.t("Bikes and scooters"), systemImage: "bicycle", isOn: $mapSharing)
            Picker(L10n.t("Open directions in"), systemImage: "arrow.triangle.turn.up.right.diamond", selection: $directionsApp) {
                ForEach(DirectionsApp.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .accessibilityIdentifier("directionsApp")
        } header: {
            Text(L10n.t("Map"))
        } footer: {
            if mapProvider == MapProvider.google.rawValue {
                Text(L10n.t("Google Maps uses the Google API key under Search, with “Maps SDK for iOS” enabled. Without a key, Apple Maps is shown."))
            } else if MapProvider.usesOpenStreetMap(mapProvider) {
                Text(L10n.t("OpenStreetMap draws the station map with its lines and vehicles; route and trip maps stay on Apple Maps. The map pictures come from openstreetmap.org, which sees your IP address and the area you look at."))
            }
        }
    }

    @ViewBuilder
    private var stationSections: some View {
        Section {
            Toggle(isOn: $platformMap) { Label(L10n.t("Platform map"), systemImage: "square.grid.3x2") }
                .accessibilityIdentifier("settingPlatformMap")
            Toggle(isOn: $byPlatform) { Label(L10n.t("Departures by platform"), systemImage: "list.bullet.indent") }
                .accessibilityIdentifier("settingByPlatform")
            Toggle(isOn: $changeGuide) { Label(L10n.t("Change guide"), systemImage: "figure.walk.motion") }
                .accessibilityIdentifier("settingChangeGuide")
        }
        Section {
            Toggle(isOn: $stationPhotos) {
                Label(L10n.t("Station photos"), systemImage: "photo.on.rectangle")
            }
            .accessibilityIdentifier("settingStationPhotos")
        } footer: {
            Text(L10n.t("Freely licensed photos of the stop from Wikimedia Commons, with author and licence, at the end of the stop board. Wikimedia sees your IP address and the stop you open. Turn off to save data; in Low Data Mode no photos are loaded."))
        }
        // Wishes #38 and #39: what Nearby folds away or leaves out. Routes still use everything.
        Section {
            ForEach(ModeGroup.allCases.filter { $0 != .other }) { kind in
                Toggle(isOn: Binding(get: { NearbyPrefs.less(nearbyLess).contains(kind) }, set: { on in
                    var set = NearbyPrefs.less(nearbyLess)
                    if on { set.insert(kind) } else { set.remove(kind) }
                    nearbyLess = NearbyPrefs.encode(set)
                })) {
                    Label(kind.title, systemImage: kind.symbol)
                }
                .accessibilityIdentifier("nearbyLess-\(kind.rawValue)")
            }
        } header: {
            Text(L10n.t("Show less in Nearby"))
        } footer: {
            Text(L10n.t("Stops served only by these move below the others, folded into one row. Routes still use them."))
        }
        let hidden = NearbyPrefs.hidden(nearbyHidden)
        Section {
            if hidden.isEmpty {
                Text(L10n.t("No hidden stops. Hide one from its menu in Nearby (touch and hold the stop)."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(hidden) { stop in
                HStack {
                    Text(verbatim: stop.name)
                    Spacer()
                    Button(L10n.t("Show again")) { nearbyHidden = NearbyPrefs.removing(stop.id, from: nearbyHidden) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("showStopAgain")
                }
            }
        } header: {
            Text(L10n.t("Hidden stops"))
        } footer: {
            if !hidden.isEmpty {
                Text(L10n.t("Hidden from Nearby only. Search, the map and routes still use them."))
            }
        }
        let hiddenLines = NearbyPrefs.hiddenLines(nearbyHiddenLines)
        Section {
            if hiddenLines.isEmpty {
                Text(L10n.t("No hidden lines. Hide a line from the menu in Nearby (touch and hold)."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(hiddenLines) { line in
                HStack {
                    Text(verbatim: line.name)
                    Spacer()
                    Button(L10n.t("Show again")) { nearbyHiddenLines = NearbyPrefs.removingLine(line, from: nearbyHiddenLines) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("showLineAgain")
                }
            }
        } header: {
            Text(L10n.t("Hidden lines"))
        } footer: {
            if !hiddenLines.isEmpty {
                Text(L10n.t("Hidden from Nearby only. Stop boards and routes still use them."))
            }
        }
    }

    @ViewBuilder
    private var searchSections: some View {
        Section {
            Picker(L10n.t("Place search"), systemImage: "magnifyingglass", selection: $searchProvider) {
                ForEach(SearchProvider.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .accessibilityIdentifier("searchProvider")
            if searchProvider == SearchProvider.google.rawValue || mapProvider == MapProvider.google.rawValue {
                SecureField(L10n.t("Google API key"), text: $googleKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } footer: {
            Text(L10n.t(searchProvider == SearchProvider.google.rawValue
                        ? "Shops, restaurants and sights come from Google; stops still come from Transitous. What you type and your approximate location go to Google."
                        : "Stops from Transitous. Addresses and places from OpenStreetMap and Apple Maps, so house numbers are found too. What you type and the area around you go to Apple, as for the map."))
        }
    }

    @ViewBuilder
    private var ticketSections: some View {
        if Features.passes, !ticketsTab {
            // The Tickets tab is hidden (wish #44): the wallet is here instead.
            Section {
                NavigationLink {
                    PassWalletView()
                } label: {
                    Label(L10n.t("Tickets"), systemImage: "wallet.pass")
                }
                .accessibilityIdentifier("ticketsWalletLink")
            }
        }
        if Features.tickets {
            Section("Tickets") {
                NavigationLink {
                    TicketsView()
                } label: {
                    LabeledContent {
                        Text("\(tickets.tickets.count)")
                    } label: {
                        Label("My tickets", systemImage: "ticket")
                    }
                }
                NavigationLink {
                    LinkedTicketAppsView()
                } label: {
                    LabeledContent {
                        Text("\(tickets.linkedApps.count)")
                    } label: {
                        Label("Ticket apps per operator", systemImage: "arrow.up.forward.app")
                    }
                }
            }
        }
        if Features.passes {
            Section {
                Toggle(L10n.t("Tickets on Apple Watch"), systemImage: "applewatch", isOn: $watchTickets)
                    .accessibilityIdentifier("watchTicketsToggle")
                    .onChange(of: watchTickets) { WatchSyncHub.shared.settingsChanged() }
            } header: {
                if Features.tickets || !ticketsTab { Text(L10n.t("Apple Watch")) }
            }
        }
    }

    @ViewBuilder
    private var notificationSections: some View {
        Section {
            Toggle(isOn: Binding(get: { lineAlerts }, set: { on in
                lineAlerts = on
                if on { Task { if !(await LineAlertMonitor.requestPermission()) { lineAlerts = false } } }
            })) {
                Label("Disruptions on saved lines", systemImage: "exclamationmark.bubble")
            }
            .accessibilityIdentifier("lineAlertsToggle")
        }
        DelayAlertSettingsSection()
    }

    @ViewBuilder
    private var dataSections: some View {
        // Wish #59: only in builds signed with iCloud (scripts/ci-sign.py); off until turned on.
        if ICloudSync.isAvailable {
            Section {
                Toggle(isOn: Binding(get: { icloud.isOn }, set: { icloud.setOn($0) })) {
                    Label(L10n.t("Sync with iCloud"), systemImage: "icloud")
                }
                .accessibilityIdentifier("icloudSyncToggle")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("Saved places, lines and connections, upcoming trips, your settings and your tickets on every iPhone and iPad with your Apple Account. It goes through your own iCloud, not through Publit."))
                    Text(L10n.t("A ticket's original (PDF or photo) stays on the device you added it on; its details and code come along."))
                    Text(L10n.t("Reminders and the trip you have started stay on their device. Past trips are not synced."))
                }
            }
        }
        Section {
            // Every row of a group with its symbol, so the texts line up (UI audit Dec 2026).
            Link(destination: AppInfo.sourcesURL) { Label("Routing and timetables: Transitous and its data sources", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
            Link(destination: AppInfo.osmCopyrightURL) { Label("Map data © OpenStreetMap contributors", systemImage: "map") }
            Toggle(isOn: $extraLive) {
                Label("Live data from more operators", systemImage: "dot.radiowaves.left.and.right")
            }
            .accessibilityIdentifier("extraLiveToggle")
            Toggle(isOn: $exitNumbers) {
                Label("Exit numbers from OpenStreetMap", systemImage: "door.right.hand.open")
            }
            .accessibilityIdentifier("exitNumbersToggle")
            NavigationLink { LiveSourcesView() } label: {
                Label("Live data sources", systemImage: "antenna.radiowaves.left.and.right")
            }
            .accessibilityIdentifier("liveSources")
            NavigationLink { OwnTimetablesView() } label: {
                Label("Own timetables", systemImage: "calendar.badge.plus")
            }
            .accessibilityIdentifier("ownTimetables")
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export my data", systemImage: "square.and.arrow.up.on.square")
                }
                .accessibilityIdentifier("exportData")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where Transitous has no live times, Publit also asks ÖBB, Wiener Linien, search.ch (Switzerland), regional networks in Germany (VRR, VBB, RMV, VBN, NAH.SH, VRN, NVBW, Bahnland Bayern), ACTV (Venice), SL (Stockholm) and TfL (London, Powered by TfL Open Data) about delays, cancellations and disruptions. They only get the stop, line and time of a ride.")
                Text("For walks out of a station, Publit asks OpenStreetMap (Overpass) for the number of the exit. It only gets the exit's location.")
                Text("All information without guarantee. Times, platforms and prices come from the operators' open data and can change at short notice.")
                    .accessibilityIdentifier("noGuaranteeSettings")
            }
        }
    }

    @ViewBuilder
    private var diagnosticSections: some View {
        Section {
            if let summary, summary.total > 0 {
                if summary.freezes > 0 { LabeledContent(L10n.t("Freezes"), value: "\(summary.freezes)") }
                if summary.errors > 0 { LabeledContent(L10n.t("Failed requests"), value: "\(summary.errors)") }
                if summary.crashes + summary.exits > 0 {
                    LabeledContent(L10n.t("Crashes and unexpected exits"), value: "\(summary.crashes + summary.exits)")
                }
            } else if summary != nil {
                Text("No problems recorded").foregroundStyle(.secondary)
            }
            if let reportURL {
                ShareLink(item: reportURL) {
                    Label("Share diagnostics", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("shareFreezeLog")
            }
            Link(destination: issueURL) {
                Label("Report a problem", systemImage: "exclamationmark.bubble")
            }
            if summary?.total ?? 0 > 0 {
                Button(role: .destructive) {
                    HangLog.shared.clear()
                    summary = HangLog.Summary()
                } label: {
                    Label("Delete diagnostics", systemImage: "trash")
                }
            }
        } footer: {
            Text("Publit notes freezes of 2 seconds or more, crashes, unexpected exits and failed requests (only their kind), each with the screens opened just before. Places, stops and tickets are not recorded, and nothing leaves this device unless you share it.")
        }
    }

    @ViewBuilder
    private var aboutSections: some View {
        Section {
            HStack(spacing: 14) {
                PublitAppIcon(size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Publit").font(.title2.bold())
                    Text("Public transport, without the noise.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
        Section {
            Link(destination: AppInfo.repositoryURL) { Label("Source code and feedback", systemImage: "chevron.left.forwardslash.chevron.right") }
            Link(destination: AppInfo.privacyURL) { Label("Privacy policy", systemImage: "hand.raised") }
            LabeledContent { Text(verbatim: "\(AppInfo.version) (\(AppInfo.build))") } label: { Label("Version", systemImage: "info.circle") }.accessibilityIdentifier("installedBuild")
        } footer: {
            // Licence changed from MIT to AGPL-3.0 (see LICENSING.md). The catalog key keeps the
            // old wording so all translations stay; only the licence name is swapped at runtime.
            if Features.tickets {
                Text(verbatim: L10n.t("Publit is open source (MIT). No account, no ads, no tracking. Saved places, trips and tickets stay on this device.").replacingOccurrences(of: "MIT", with: "AGPL-3.0"))
            } else {
                Text(verbatim: L10n.t("Publit is open source (MIT). No account, no ads, no tracking. Saved places and trips stay on this device unless you turn on sync.").replacingOccurrences(of: "MIT", with: "AGPL-3.0"))
            }
        }
    }
}

/// Gear button for the navigation bar of each tab.
struct SettingsButton: View {
    @Environment(AppState.self) private var app
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { Label("Settings", systemImage: "gearshape") }
            #if DEBUG
            .task {
                guard LayoutAudit.enabled, LayoutAudit.screen == "settings" else { return }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                showing = true
            }
            #endif
            .sheet(isPresented: $showing) { SettingsView().environment(\.liveBarInset, 0) }
            .onChange(of: app.dismissToken) { showing = false }
    }
}

extension View {
    func withSettingsButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) { SettingsButton() }
        }
    }
}

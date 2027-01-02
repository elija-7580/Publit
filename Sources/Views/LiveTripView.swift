import SwiftUI
import MapKit
import StoreKit

/// A started trip, stage by stage, as the trip screen: walk (with directions), wait for the
/// vehicle, ride (where you are, stops left), arrive. It follows the live times and, while it is
/// open, the phone's position. A stage can be tapped to look ahead; "Now" goes back.
struct LiveTripView: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    private var lineAndDirection: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    let trip: SavedTrip
    @Environment(TripStore.self) private var trips
    @Environment(LocationManager.self) private var location
    @Environment(AppState.self) private var app
    @Environment(PassStore.self) private var passes
    @AppStorage(StationViews.changeGuideKey) private var changeGuide = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @AppStorage("guideVoice") private var voice = false
    @AppStorage("mapBase") private var mapBase = MapBase.defaultValue
    @AppStorage("map3D") private var map3D = false
    /// Ink & Dot 2.0 (experiment): the phase tiles instead of the standard ones.
    @AppStorage(InkDot2.key) private var inkDot2 = false
    /// "See alternatives" on a tile: the connections from there, at the top of the panel.
    @State private var asked: PhaseAlternatives?
    @State private var panelRaiseRequests = 0
    @State private var now = Date()
    /// Cues already given (each turn, platform change, "get off next" once).
    @State private var announced: Set<String> = []
    @State private var feedback = 0
    @State private var feedbackKind: GuideCue.Kind = .stage
    /// A stage picked by hand; nil follows the trip.
    @State private var picked: String?
    /// The whole trip on the map instead of one stage (first card of the pager).
    @State private var overview = false
    /// The way on foot from where you are, when you are away from the planned walk.
    @State private var detour = WalkDetour()
    /// A tap on the walk's "450 m · 6 min" (#322): the panel goes down and the map follows you, turned your way.
    @State private var walkMapRequests = 0
    @State private var panelLowerRequests = 0
    /// The panel is pulled up: the ride and change cards leave the header, the change then shows in the
    /// list of stops where it happens (Dec 2026).
    @State private var panelUp = false
    /// Routes from where you are, looked up once per walk to a ride, to offer a clearly faster one (#110).
    @State private var faster = FasterWay()
    /// Loads the live times while this screen is open (every 30 s) and says when that fails.
    @State private var refresher = LiveTripRefresher()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var screenWidth: CGFloat = 0

    /// A recent fix only: an old one would put you at the wrong stop.
    private var fix: LatLon? {
        guard let l = location.location, Date().timeIntervalSince(l.timestamp) < 120, l.horizontalAccuracy >= 0,
              l.horizontalAccuracy < 200 else { return nil }
        return LatLon(lat: l.coordinate.latitude, lon: l.coordinate.longitude)
    }

    var body: some View {
        // A saved trip without legs (an old or damaged save) has nothing to guide: show that instead of crashing.
        if trip.itinerary.legs.isEmpty || TripGuide.steps(trip.itinerary).isEmpty {
            EmptyState(title: L10n.t("Trip"), systemImage: "tram", message: L10n.t("No connections found."))
        } else {
            tripBody
        }
    }

    @ViewBuilder private var tripBody: some View {
        let it = trip.itinerary
        let steps = TripGuide.steps(it)
        // Reading the fix here redraws on every fix: wanted on this screen (every few metres while walking).
        let here = fix
        // #431: a ride you said you are still in stays the stage (no fix needed).
        let live = TripGuide.current(steps, it, at: now, location: here, heldLeg: AboardHold.leg(for: trip.id))
        let index = picked.flatMap { id in steps.firstIndex { $0.id == id } } ?? live
        let step = steps[index]
        let leg = it.legs[step.legIndex]
        let walk = step.kind == .walk ? WalkRoute(leg: leg) : nil
        // Your position counts only on the walk you are on and near its path. A walk picked in the
        // strip (a later change, the last metres) or one starting somewhere else shows its own length,
        // not the way from where you stand.
        let walkPos = walk?.livePosition(of: here, isActive: index == live)
        let ride = step.kind == .ride || step.kind == .wait ? Self.ride(leg, at: now, location: here) : nil
        let check = index == live ? TripGuide.check(step, it, at: now, location: here, accuracy: location.accuracy, walk: walk) : .fine
        let cue = index == live ? GuideCues.current(step, it, at: now, walk: walk, position: walkPos, progress: ride?.progress) : nil
        let needed = index == live && TripAlternative.needed(check, it, at: now)
        // Smart routing: a change ahead that is unlikely to work is a reason to look for another way now.
        let risk = index == live && !needed && SmartRouting.isEnabled ? SmartRouting.changeAtRisk(it, at: now) : nil
        // Wrong vehicle or past the stop (#235, #236), from the fixes on board: replaces the general notice.
        let rideNotice = index == live ? RideWatch.shared.notice(for: trip.id) : nil
        // #446: another way from the stops ahead, found while the rest of the trip goes wrong.
        let reroute = index == live && rideNotice == nil ? RerouteStore.shared.current(for: trip.id, now: now) : nil
        let wrong = rideNotice == nil && (needed || risk != nil)
        let riskMessage: String? = risk.map { r -> String in Self.riskMessage(r) }
        let wrongMessage: String = check == .offRoute ? L10n.t("You seem to be off the route.")
            : check == .missed ? L10n.t("Missed it?")
            : riskMessage ?? L10n.t("Connection cancelled")
        // Searched from the stop of the shaky change at the time you get there, not from where you are now.
        let searchFrom: (point: LatLon, time: Date)? = risk.map { ($0.incoming.to.coordinate, $0.incoming.endTime) }
        let riskKey = risk.map { "\($0.stopName)|\($0.outgoing.tripId ?? $0.outgoing.lineName)" } ?? ""
        // Nothing wrong and walking to a ride: one quiet look from here whether another stop or an
        // earlier vehicle arrives clearly sooner. Shown only when one does.
        let fasterKey = index == live && !wrong && here != nil && TripAlternative.worthLooking(step, it, at: now)
            ? "\(trip.id)|\(step.id)" : ""
        let fasterWays = !fasterKey.isEmpty && faster.key == fasterKey ? TripAlternative.faster(faster.options, than: it, at: now) : []
        // On board (your fix lies on the line): your own dot is the vehicle. A second, estimated
        // marker beside it (straight between stops, or from the timetable) only looks like another bus.
        let vehicle = step.kind == .ride && ride?.basis.isConfirmed != true
            ? ride.flatMap { TripProgress.position($0.progress, stops: leg.allStops, path: leg.overviewPath) } : nil
        // Away from the planned walk (it started where the trip was planned): walk from where you are now.
        let detourTarget: LatLon? = index == live && step.kind == .walk && walkPos == nil && here != nil ? leg.to.coordinate : nil
        let detourRoute = detourTarget.flatMap { t in detour.route?.to == t ? detour.route : nil }
        let detourKey = detourTarget.flatMap { t in here.map { h in
            "\(t.lat),\(t.lon)|\((h.lat * 2000).rounded())|\((h.lon * 2000).rounded())" } } ?? ""
        let finished = steps[live].kind == .arrive && TripGuide.isFinished(it, at: now, location: here)
        // The whole trip or where you are now: a round key in the map's own column at the top left.
        let away = overview || picked != nil
        // The next turn of the walk you are on, over the map: what to do and in how many metres.
        let nextTurn: GuideMap.Turn? = walkPos.flatMap { p in
            guard let walk, let next = walk.maneuvers[safe: p.index + 1] else { return nil }
            return GuideMap.Turn(symbol: next.symbol, text: next.instruction(destination: ItineraryDetailView.placeName(leg.to)),
                                 meters: p.toNext)
        }
        let map = GuideMap(itinerary: it, step: step,
             vehicle: vehicle,
             nextTurn: nextTurn,
             voice: $voice,
             focus: walkPos.flatMap { p in walk?.maneuvers[safe: p.index + 1]?.coordinate },
             trace: TripTrace.Progress(legIndex: steps[live].legIndex, kind: steps[live].kind,
                                       point: index == live && step.kind == .ride ? (vehicle ?? here) : here),
             detour: detourRoute.map { (legIndex: step.legIndex, points: $0.points) },
             exit: walk?.exitDoor,
             isLive: index == live,
             // Walking navigation only on the walk you are on and near its path. Every other stage
             // (a change, a ride, a walk you are not on yet) starts on its own place, not on you.
             followsYou: index == live && step.kind == .walk && walkPos != nil,
             followRequests: walkMapRequests,
             overview: $overview,
             away: away,
             toggleOverview: {
                 withAnimation(.snappy) {
                     if away { picked = nil; overview = false } else { overview = true }
                 }
             })
        // Tiles (Dec 2026, feedback on build 145): one tile per thing to do, swiped through: get to the first
        // vehicle, each ride, each change, arrive. The ride tile carries the ride at a glance (where you are,
        // the next stops, where to get off), the change tile the whole change; nothing is said twice, and with
        // the panel down only the tile and the map are in view.
        let tiles = TripTile.tiles(steps)
        let liveRide: TripProgress? = steps[live].kind == .ride
            ? (index == live ? ride?.progress : nil) ?? Self.ride(it.legs[steps[live].legIndex], at: now, location: here).progress
            : nil
        // How current the times are, always in view over the tiles (a tap loads them again).
        let freshness: LiveGlance.Freshness? = it.transitLegs.isEmpty ? nil
            : LiveGlance.freshness(refreshedAt: trip.refreshedAt, savedAt: trip.savedAt, failedAt: refresher.failedAt,
                                   hasLiveTimes: LiveGlance.hasLiveTimes(it), now: now)
        // Ink & Dot 2.0: what is wrong right now goes on the tile you are on, with the way out.
        let problem: PhaseProblem? = {
            guard index == live else { return nil }
            if let rideNotice {
                return PhaseProblem(tone: .broken, text: rideNotice.title,
                                    alternatives: PhaseAlternatives(point: here, time: nil, message: rideNotice.message))
            }
            guard wrong else { return nil }
            return PhaseProblem(tone: needed ? .broken : .atRisk, text: wrongMessage,
                                alternatives: PhaseAlternatives(point: searchFrom?.point ?? here, time: searchFrom?.time, message: wrongMessage))
        }()
        let freshnessHeight: CGFloat = freshness != nil ? LiveFreshnessLine.height + 8 : 0
        let peek = TripPanelMetrics.peek - 48 + (TilePager.height - 96) + freshnessHeight
        let stages = VStack(spacing: 8) {
            if let freshness {
                LiveFreshnessLine(freshness: freshness, isLoading: refresher.isLoading) {
                    Task { await refresher.refresh(trips.trip(trip.id) ?? trip, in: trips) }
                }
            }
            TilePager(steps: steps, tiles: tiles, itinerary: it, destination: trip.toName, live: live, now: now,
                      rideProgress: liveRide, shown: overview ? nil : index, v2: inkDot2, problem: problem,
                      onAlternatives: { request in
                          withAnimation(.snappy) { asked = request; overview = false }
                          panelRaiseRequests += 1
                      }) { shown in
                withAnimation(.snappy) {
                    if let shown {
                        overview = false
                        picked = shown == live ? nil : steps[shown].id
                    } else {
                        overview = true
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        let panelDetails = details(it: it, steps: steps, step: step, leg: leg, index: index, live: live, here: here, walk: walk,
                walkPos: walkPos, detour: detourRoute, ride: ride, check: check, wrong: wrong, wrongMessage: wrongMessage,
                searchFrom: searchFrom, fasterWays: fasterWays, rideNotice: rideNotice, reroute: reroute)
        Group {
            if WideLayout.isWide(width: screenWidth, sizeClass: sizeClass) {
                // iPad and iPhone Duo unfolded: the map over the whole screen, the stages and details
                // in a panel on the left that stays open (nothing to pull up).
                let width = WideLayout.panelWidth(for: screenWidth)
                ZStack(alignment: .topLeading) {
                    map
                        .safeAreaPadding(.leading, width + WideLayout.margin * 2)
                        .ignoresSafeArea(edges: .bottom)
                    VStack(spacing: 0) {
                        stages
                            #if DEBUG
                            .background { if LayoutAudit.enabled { LayoutMarker(name: "stages") } }
                            #endif
                            .padding(.top, 14)
                            .padding(.bottom, 10)
                        panelDetails
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .environment(\.horizontalSizeClass, .compact)
                    // Only the panel's own edges count, like the Plan and Nearby panel (#113).
                    .panelSafeArea()
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .background(Color.ground)
                    #if DEBUG
                    .background { if LayoutAudit.enabled { LayoutMarker(name: "guide") } }
                    #endif
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 18, y: 4)
                    .padding(WideLayout.margin)
                }
            } else {
                // The map is the screen; the stages and their details sit in a panel you pull up over it.
                ZStack(alignment: .bottom) {
                    map
                        // Frame the route in the part of the map the panel leaves free.
                        .safeAreaPadding(.bottom, peek + 24)
                        .ignoresSafeArea(edges: .bottom)
                    TripPanel(peek: peek, lowerRequests: panelLowerRequests, raiseRequests: panelRaiseRequests,
                              onDetent: { d in withAnimation(.snappy) { panelUp = d != .peek } }) { stages } content: { panelDetails }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .onChange(of: riskKey) { _, key in
            guard !key.isEmpty, let r = SmartRouting.changeAtRisk(trip.itinerary, at: .now) else { return }
            feedbackKind = .platform
            feedback += 1
            _ = r
            Task { await ChangeRiskNotifier.follow(trip) }
        }
        .ticking(every: 15, now: $now)
        .navigationTitle(trip.toName)
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Live trip")
        // Tap: the default ticket at once. Hold: pick another one or make it the default.
        .quickTicketToolbar(tripId: trip.id, at: now, enabled: Features.passes)
        .toolbar {
            // Closing the screen keeps the trip running (the live bar brings it back); ending it is in this menu.
            ToolbarItem(placement: .topBarTrailing) { tripMenu }
        }
        .task(id: detourKey) { await detour.update(from: here, to: detourTarget) }
        // Fresh live times at once and every 30 s while the screen is open and the app in front.
        .task(id: scenePhase == .active ? trip.id : "") {
            guard scenePhase == .active else { return }
            await refresher.run(tripId: trip.id, trips: trips)
        }
        .task(id: fasterKey) { await faster.look(key: fasterKey, from: here, trip: trip, options: app.routeOptions) }
        // Exit numbers of the underground stations on the way ("Take exit B2"), from OpenStreetMap.
        .task(id: it.id) {
            if await StationExits.shared.load(it) { now = Date() }
            if await StationPlatforms.shared.load(it) { now = Date() }
        }
        .onReceive(NotificationCenter.default.publisher(for: StationExits.preferenceChanged)) { _ in now = Date() }
        // At the destination the trip ends by itself.
        .onChange(of: finished) { _, done in
            guard done else { return }
            // A trip that arrived on time is the moment to ask for a rating (`ReviewPrompt`).
            // Asked before the trip stops, while this screen (and its environment action) is still there.
            if ReviewPrompt.recordArrival(trip.itinerary, tripId: trip.id) { requestReview() }
            // Every arrived trip counts towards the quiet "Support Publit" card in Saved (`SupportNudge`).
            SupportNudge.recordArrival(tripId: trip.id)
            Task { await TripSession.stop(trip, in: trips) }
        }
        .sensoryFeedback(trigger: feedback) { _, _ in
            feedbackKind == .platform || feedbackKind == .delay ? SensoryFeedback.warning : SensoryFeedback.impact(weight: .heavy, intensity: 1)
        }
        .onChange(of: cue) { _, new in announce(new) }
        .onAppear {
            // What is on screen when it opens needs no announcement.
            if let cue { announced.insert(cue.key) }
            location.start()
            location.setPrecise(scenePhase == .active)
            location.setHeading(scenePhase == .active)
        }
        .onDisappear {
            location.setPrecise(false)
            location.setHeading(false)
            GuideVoice.shared.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            location.setPrecise(phase == .active)
            location.setHeading(phase == .active)
        }
        .onChange(of: live) { _, _ in
            asked = nil
            // The trip moved on: a stage picked earlier is over or now current.
            if let picked, let i = steps.firstIndex(where: { $0.id == picked }), i <= live { self.picked = nil }
            // #431: past the held ride (got off by your fix, or run out): drop the hold for good.
            if TripGuide.holdOver(steps, live: live, heldLeg: AboardHold.leg(for: trip.id)) { AboardHold.release(trip.id) }
        }
    }

    /// #431: the vehicle is late, there are no live times and no fix (tunnel, location off), so the trip moved on to
    /// the walk while you are still sitting in it. "Still on board" keeps the ride on screen; "Got off" lets it go.
    @ViewBuilder
    private func stillOnBoardSection(it: Itinerary, steps: [GuideStep], live: Int) -> some View {
        if let held = AboardHold.leg(for: trip.id), steps[live].kind == .ride, steps[live].legIndex == held,
           it.legs.indices.contains(held), now >= it.legs[held].endTime {
            Section {
                Button {
                    AboardHold.release(trip.id)
                    withAnimation(.snappy) { now = Date() }
                } label: {
                    Label(L10n.t("Got off"), systemImage: "figure.walk")
                }
                .accessibilityIdentifier("guideGotOff")
            } footer: {
                Text(L10n.t("Kept on this ride because you are still on board."))
            }
        } else if let r = TripGuide.holdable(steps, it, live: live, at: now) {
            Section {
                Button {
                    AboardHold.hold(trip.id, legIndex: steps[r].legIndex)
                    withAnimation(.snappy) { now = Date() }
                } label: {
                    Label(L10n.t("Still on board"), systemImage: "tram")
                }
                .accessibilityIdentifier("guideStillOnBoard")
            } footer: {
                Text(L10n.t("Late and the trip moved on? Keep the ride on screen until you get off."))
            }
        }
    }

    /// What the panel shows under the stage card: the shown stage in detail, then the whole trip as a timeline.
    @ViewBuilder
    private func details(it: Itinerary, steps: [GuideStep], step: GuideStep, leg: Leg, index: Int, live: Int, here: LatLon?,
                         walk: WalkRoute?, walkPos: WalkRoute.Position?, detour: WalkDetour.Route?,
                         ride: (progress: TripProgress, basis: RideEstimate.Basis)?,
                         check: TripGuide.Check, wrong: Bool, wrongMessage: String,
                         searchFrom: (point: LatLon, time: Date)? = nil, fasterWays: [Itinerary] = [],
                         rideNotice: RideWatch.Notice? = nil, reroute: Reroute.Suggestion? = nil) -> some View {
        List {
            // Caught an earlier or later run than planned: the trip follows it now.
            if let switched = RunSwitchWatch.shared.notice(for: trip.id, now: now) {
                Section {
                    RunSwitchRow(tripId: trip.id, info: switched)
                        .listRowBackground(NoticeBackground(tint: .live, tinted: true))
                }
            }
            if let rideNotice {
                Section {
                    RideCheckRow(trip: trip, notice: rideNotice, here: here)
                        .listRowBackground(NoticeBackground(tint: .danger, tinted: true))
                        .accessibilityIdentifier("rideCheckNotice")
                }
            } else if let reroute {
                Section {
                    AlternativeRow(trip: trip, from: here, message: Reroute.title(reroute.reason), offered: [reroute.option],
                                   note: reroute.origin.getOff ? L10n.f("Get off at %@", reroute.origin.name) : nil,
                                   onKeep: { RerouteStore.shared.dismiss(trip.id) })
                        .listRowBackground(NoticeBackground(tint: wrong ? Color.danger : Color.live, tinted: true))
                        .accessibilityIdentifier("guideReroute")
                }
            } else if wrong {
                Section {
                    AlternativeRow(trip: trip, from: searchFrom?.point ?? here, time: searchFrom?.time, message: wrongMessage)
                        .listRowBackground(NoticeBackground(tint: .danger, tinted: true))
                }
            } else if let asked {
                // Ink & Dot 2.0: "See alternatives" on a tight or broken change.
                Section {
                    AlternativeRow(trip: trip, from: asked.point ?? here, time: asked.time, message: asked.message)
                        .listRowBackground(NoticeBackground(tint: .delay, tinted: true))
                        .accessibilityIdentifier("guideAskedAlternatives")
                }
            } else if !fasterWays.isEmpty {
                // Nothing is wrong, but from here another stop or an earlier vehicle arrives clearly sooner (#110).
                Section {
                    AlternativeRow(trip: trip, from: here, message: L10n.t("Faster"), offered: fasterWays)
                        .listRowBackground(NoticeBackground(tint: .live, tinted: true))
                        .accessibilityIdentifier("guideFasterWay")
                }
            }

            if !overview, index == live { stillOnBoardSection(it: it, steps: steps, live: live) }

            if !overview {
                // Only the stage in front: the others are the cards above and the route details.
                switch step.kind {
                case .walk: walkSections(leg, index: step.legIndex, in: it, route: walk!, position: walkPos, detour: detour, check: check, isLive: index == live)
                case .wait: waitSection(leg, index: step.legIndex, in: it)
                case .ride: rideSections(leg, index: step.legIndex, in: it, progress: ride?.progress ?? .notStarted, basis: ride?.basis ?? .timetable, check: check)
                case .arrive: arriveSection(it, here: here)
                }
            }

            // The whole trip as one line, as ÖBB Scotty shows it (Dec 2026): every station with time and platform,
            // each ride in its colour with its stops folded, walks as dots, changes with the time to spare and the
            // exit under each ride; the yellow dot is where you are. A tap opens that stage in detail.
            Section("Trip overview") {
                TripLineDiagram(itinerary: it, steps: steps, live: live, shown: overview ? nil : index,
                                destination: trip.toName,
                                rideProgress: steps[live].kind == .ride
                                    ? Self.ride(it.legs[steps[live].legIndex], at: now, location: here).progress : nil) { i in
                    withAnimation(.snappy) { overview = false; picked = i == live ? nil : steps[i].id }
                }
            }

            Section {
                NavigationLink {
                    ItineraryDetailView(itinerary: it, fromName: trip.fromName, toName: trip.toName,
                                        statusAt: { TripStatus.at($0, it) }, refreshedAt: trip.refreshedAt)
                } label: {
                    Label("Route details", systemImage: "list.bullet")
                }
            } footer: {
                if let refreshedAt = trip.refreshedAt {
                    Text("Updated \(refreshedAt.formatted(date: .omitted, time: .shortened))")
                }
            }
        }
        .inkList()
    }

    // MARK: Walk

    /// The walk on the map (#322): the panel goes down; on the walk you are on, the map follows you and turns
    /// with you. A later walk stays framed on its own way (you are not there yet).
    private func showWalkOnMap(isLive: Bool) {
        overview = false
        if isLive { walkMapRequests += 1 }
        panelLowerRequests += 1
    }

    @ViewBuilder
    private func walkSections(_ leg: Leg, index: Int, in it: Itinerary, route: WalkRoute,
                              position: WalkRoute.Position?, detour: WalkDetour.Route?, check: TripGuide.Check,
                              isLive: Bool = true) -> some View {
        let next = it.legs[(index + 1)...].first(where: \.isTransit)
        let target = next?.from.name ?? (index == it.legs.count - 1 ? trip.toName : ItineraryDetailView.placeName(leg.to))
        let away = position == nil ? detour : nil
        let remaining = position?.remaining ?? away?.distance ?? leg.distance ?? route.length * route.scale
        let pace = (leg.distance ?? 0) > 0 ? Double(leg.duration) / (leg.distance ?? 1) : 1 / 1.3
        // At the stop already: nothing left to walk, so no "40 m · 1 min".
        let atStop = next != nil && (position != nil || away != nil) && Reach.isAtStop(meters: remaining)
        let walkSeconds = atStop ? 0 : away.map { Int($0.seconds) } ?? Int(remaining * pace)
        let nextIndex = it.legs[(index + 1)...].firstIndex(where: \.isTransit)
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: leg.rental.map { $0.kind.symbol } ?? ModeStyle.symbol(leg.mode))
                        .font(.title3.weight(.semibold)).frame(width: 30)
                    Text(leg.goTo(target)).font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if atStop {
                    Text("Board here").font(.headline).foregroundStyle(.secondary)
                } else {
                    // Wish #49 (#322): a tap shows the way on the map, centred on you and turned the way you face.
                    Button { showWalkOnMap(isLive: isLive) } label: {
                        HStack(spacing: 6) {
                            Text(verbatim: "\(Fmt.distance(meters: remaining)) · \(Fmt.duration(seconds: max(60, walkSeconds)))")
                                .font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                            Image(systemName: "map").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkAction)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableRow)
                    .accessibilityHint(Text("Show on map"))
                    .accessibilityIdentifier("liveWalkOnMap")
                }
                if now < leg.startTime {
                    Text(TripStatus.at(now, it).headline).font(.subheadline.weight(.semibold)).foregroundStyle(Color.live)
                }
                if let next {
                    let spare = Int(next.startTime.timeIntervalSince(now)) - walkSeconds
                    HStack(spacing: 6) {
                        LineBadge(next, compact: true)
                        Text(Self.departure(next, now: now)).font(.subheadline)
                        if let change = next.from.platformChange {
                            Text(verbatim: "· " + PlatformWord.long(change.now, mode: next.mode)).font(.subheadline.weight(.bold)).foregroundStyle(Color.delay)
                        } else if let track = TransitLabels.clean(next.from.track) {
                            Text(verbatim: "· " + PlatformWord.long(track, mode: next.mode)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let change = next.from.platformChange { PlatformChangeLabel(change: change, mode: next.mode) }
                    if spare < 60 && next.startTime > now {
                        Label("Walk faster to make it.", systemImage: "hare.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay)
                    }
                    // No second start needed: walk, wait and ride are one trip (tester feedback, 2 Dec 2026).
                    if isLive, !atStop {
                        Label("At the stop, Publit switches to the ride by itself.", systemImage: "arrow.triangle.branch")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
            if away == nil, let b = route.bearing(at: position?.along ?? 0) {
                HeadingRow(bearing: b, title: Compass.head(Compass.point(b)))
            }
            if let position, let nextMove = route.maneuvers[safe: position.index + 1] {
                HStack(spacing: 12) {
                    Image(systemName: nextMove.symbol).font(.title2.weight(.bold)).frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.f("In %@", Fmt.distance(meters: position.toNext ?? 0)))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Text(nextMove.instruction(destination: target)).font(.headline)
                        if let note = nextMove.exitNote {
                            Text(note).font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            // The change's facts (where, platforms, minutes to spare) are on its tile; here only how to get there.
            if changeGuide, let nextIndex, let guide = ChangeGuideCard(before: nextIndex, in: it) { guide }
            // A later walk starts where the trip will be then, not where you stand now.
            Button { Self.openInMaps(leg.to, name: target, from: isLive ? nil : leg.from) } label: {
                Label(DirectionsApp.current.openLabel, systemImage: "map")
            }
        }
        if let away {
            // The way from here, from Apple Maps, instead of the one planned from where you were.
            Section("Directions") {
                ForEach(Array(away.steps.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "figure.walk").font(.subheadline)
                }
            }
        } else {
        Section("Directions") {
            ForEach(Array(route.maneuvers.enumerated()), id: \.offset) { i, m in
                let isNow = position?.index == i
                let isPast = (position?.index ?? -1) > i
                HStack(spacing: 12) {
                    Image(systemName: m.symbol).font(.body.weight(.semibold)).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.instruction(destination: target))
                            .font(.subheadline.weight(isNow ? .bold : .regular))
                        if let note = m.exitNote {
                            Text(note).font(.footnote.weight(.semibold))
                        }
                        if m.kind != .arrive, m.distance >= 1 {
                            Text(Fmt.distance(meters: m.distance)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if isNow { SignatureDot(size: 10) }
                }
                .foregroundStyle(isPast ? Color.secondary : Color.primary)
                .accessibilityElement(children: .combine)
            }
        }
        }
    }

    // MARK: Wait

    @ViewBuilder
    private func waitSection(_ leg: Leg, index legIndex: Int, in it: Itinerary) -> some View {
        let warnings = TransferRisk.warnings(for: it).filter { $0.stopName == leg.from.name }
        let city = CityPrefix.common(in: it)
        let rideSummary: String = [Fmt.stops(max(leg.allStops.count - 1, 1)), Fmt.duration(seconds: leg.duration),
                                   L10n.f("Get off at %@", CityPrefix.short(leg.to.name, prefix: city))].joined(separator: " · ")
        Section {
            VStack(alignment: .leading, spacing: 10) {
                lineAndDirection {
                    LineBadge(leg)
                    DirectionLabel(direction: leg.shownDirection, circular: leg.isCircular)
                }
                Text(Self.departure(leg, now: now)).font(.title2.weight(.bold).monospacedDigit())
                HStack(spacing: 8) {
                    Text(Fmt.time(leg.startTime, tz: leg.from.tz)).font(.headline.monospacedDigit())
                    if leg.delayMinutes > 0 {
                        Text(L10n.f("+%lld min", leg.delayMinutes)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay)
                    } else if leg.realTime {
                        Text("On time").font(.subheadline.weight(.semibold)).foregroundStyle(Color.live)
                    }
                }
                Text(verbatim: CityPrefix.short(leg.from.name, prefix: city)).font(.subheadline)
                if let change = leg.from.platformChange {
                    Text(PlatformWord.long(change.now, mode: leg.mode)).font(.title3.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(Color.delay)
                        .background(Color.delay.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                    PlatformChangeLabel(change: change, mode: leg.mode)
                } else if let track = TransitLabels.clean(leg.from.track) {
                    Text(PlatformWord.long(track, mode: leg.mode)).font(.title3.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8))
                }
                if leg.isReplacementBus {
                    Label("Rail replacement bus", systemImage: "bus.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay)
                }
                if leg.cancelled == true {
                    Text("This trip is cancelled.").font(.subheadline.weight(.semibold)).foregroundStyle(Color.danger)
                }
            }
            .padding(.vertical, 4)
            ForEach(warnings, id: \.self) { w in
                Label(w.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(w.level == .missed ? Color.danger : Color.delay)
            }
            // Where to stand on the platform: the part of the train nearest the way out or the next train.
            if let advice = ExitAdvice.forRide(legIndex, in: it.legs) {
                ExitAdviceRow(advice: advice, onCorrect: { ExitAdvice.correctAndReport(legIndex, in: it.legs, to: $0) })
            }
            if changeGuide, let guide = ChangeGuideCard(before: legIndex, in: it) { guide }
            TrainDivisionNotice(leg: leg)
            CrowdingRow(leg: leg)
            ServiceAlertsView(alerts: leg.serviceAlerts)
            // One shared line style with "Not right?" and the reminder; the ticket is the key at the top.
            Label(rideSummary, systemImage: "arrow.right")
                .labelStyle(.cardRowInfo)
            GetOffButton(leg: leg)
        }
    }

    // MARK: Ride

    /// Where you are on the ride: your location on the line (confirmed), else the stops counted with
    /// the motion sensors while GPS is gone (#237), else the (live) timetable. Always says which.
    static func ride(_ leg: Leg, at now: Date, location: LatLon?) -> (progress: TripProgress, basis: RideEstimate.Basis) {
        let ride = TripGuide.ridePosition(leg, at: now, location: location)
        if ride.fromGPS { return (ride.progress, .gps) }
        if let estimate = RideEstimator.shared.estimate(for: leg) { return (estimate.progress, estimate.basis) }
        return (ride.progress, leg.realTime ? .liveTimes : .timetable)
    }

    @ViewBuilder
    private func rideSections(_ leg: Leg, index: Int, in it: Itinerary, progress: TripProgress, basis: RideEstimate.Basis, check: TripGuide.Check) -> some View {
        let stops = leg.allStops
        let left = TripGuide.stopsLeft(progress, count: stops.count)
        let arrivalDelay = Int((leg.endTime.timeIntervalSince(leg.scheduledEndTime) / 60).rounded())
        let value = progress.stopValue(count: stops.count) / Double(max(stops.count - 1, 1))
        Section {
            VStack(alignment: .leading, spacing: 10) {
                lineAndDirection {
                    LineBadge(leg)
                    DirectionLabel(direction: leg.shownDirection, circular: leg.isCircular)
                }
                Text(L10n.f("Get off at %@", leg.to.name)).font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(left == 0 ? L10n.t("Next stop") : L10n.f("in %@", Fmt.stops(left)))
                        .font(.headline)
                    Text(verbatim: "· \(Fmt.time(leg.endTime, tz: leg.to.tz))").font(.headline.monospacedDigit())
                    if arrivalDelay > 0 {
                        Text(L10n.f("+%lld min", arrivalDelay)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay)
                    }
                }
                if let line = Self.whereNow(progress, stops: stops) {
                    Text(line).font(.subheadline).foregroundStyle(.secondary)
                }
                // Which end of the train to be at when the doors open, and the exit.
                if let advice = ExitAdvice.forRide(index, in: it.legs) { ExitAdviceLine(advice: advice) }
                InkProgress(value: value, tint: leg.lineStroke).padding(.top, 2)
                RideBasisLine(basis: basis)
            }
            .padding(.vertical, 4)
            // The vehicle's whole trip: also the stops before boarding, its map and the line.
            if let tripView = TripView(leg: leg) {
                NavigationLink { tripView } label: {
                    Label(L10n.f("Line %@: all stops and map", leg.lineName),
                          systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .accessibilityIdentifier("openLegTrip")
            }
            TrainDivisionNotice(leg: leg)
            if index + 1 < it.legs.count,
               let next = it.legs[(index + 1)...].firstIndex(where: \.isTransit),
               let transfer = TransferInfo(before: next, in: it) {
                TransferCard(info: transfer)
            }
            // Still on board: the way to the next vehicle, before the doors open.
            if changeGuide, index + 1 < it.legs.count,
               let next = it.legs[(index + 1)...].firstIndex(where: \.isTransit),
               let guide = ChangeGuideCard(before: next, in: it) {
                guide
            }
            ServiceAlertsView(alerts: leg.serviceAlerts)
            GetOffButton(leg: leg)
        }
        // The ride's stops and the change after it are in "Trip overview" below (Dec 2026: the list
        // "Stops and change" showed the same stops a second time).
    }

    // MARK: Arrive

    private func arriveSection(_ it: Itinerary, here: LatLon?) -> some View {
        let last = it.legs.last
        let arrived = now >= it.endTime
        let dest = last?.to.coordinate
        let away = here.flatMap { h in dest.map { h.distance(to: $0) } }
        return Section {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "flag.checkered").font(.title.weight(.semibold))
                Text(arrived ? L10n.t("You have arrived") : L10n.f("Arrive at %@", trip.toName))
                    .font(.title3.weight(.bold))
                Text(verbatim: "\(trip.toName) · \(Fmt.time(it.endTime, tz: last?.to.tz))")
                    .font(.headline.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            // The last metres: how far and which way to the door, after the last stop.
            if let here, let dest, let away, away > 15, away < 3000 {
                HeadingRow(bearing: PathGeometry.bearing(here, dest), title: L10n.f("Destination in %@", Fmt.distance(meters: away)))
            }
            if arrived {
                Button {
                    Task { await TripSession.stop(trip, in: trips) }
                } label: {
                    Text("End trip").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.ink)
                .controlSize(.large)
            }
        }
    }

    // MARK: Helpers

    /// Spoken directions, the map look (the same setting as the Map tab) and ending the trip.
    private var tripMenu: some View {
        Menu {
            voiceButton
            Picker(selection: $mapBase) {
                ForEach(MapBase.allCases) { base in
                    Label(base.title, systemImage: base.symbol).tag(base.rawValue)
                }
            } label: {
                Label(L10n.t("Map style"), systemImage: "map")
            }
            .pickerStyle(.menu)
            Toggle(isOn: $map3D) {
                Label(L10n.t("3D terrain and buildings"), systemImage: "view.3d")
            }
            Divider()
            Button(role: .destructive) {
                Task { await TripSession.stop(trip, in: trips) }
            } label: {
                Label(L10n.t("End trip"), systemImage: "stop.circle")
            }
            .accessibilityIdentifier("endTrip")
        } label: {
            Label(L10n.t("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("tripMenu")
    }

    private var voiceButton: some View {
        Button {
            voice.toggle()
            if !voice { GuideVoice.shared.stop() }
        } label: {
            Label(voice ? L10n.t("Turn off spoken directions") : L10n.t("Turn on spoken directions"),
                  systemImage: voice ? "speaker.wave.2.fill" : "speaker.slash")
        }
        .accessibilityIdentifier("guideVoice")
    }

    /// A vibration for each new cue, and the words: read out by VoiceOver when it is on (#300),
    /// otherwise spoken when spoken directions are on.
    private func announce(_ cue: GuideCue?) {
        guard let cue, !announced.contains(cue.key) else { return }
        announced.insert(cue.key)
        feedbackKind = cue.kind
        feedback += 1
        switch GuideCueSpeaker.choose(voiceOverRunning: UIAccessibility.isVoiceOverRunning, spokenDirections: voice) {
        case .voiceOver:
            // Queued behind what VoiceOver is reading, so "get off at the next stop" is not cut off.
            let words = NSAttributedString(string: cue.text, attributes: [.accessibilitySpeechQueueAnnouncement: true])
            UIAccessibility.post(notification: .announcement, argument: words)
        case .guideVoice:
            GuideVoice.shared.say(cue.text)
        case .nobody:
            break
        }
    }

    /// "Your change at Ostbahnhof may not work (40 %). Backup: S7 at 13:27"
    static func riskMessage(_ r: SmartRouting.Change) -> String {
        let backup = SmartRouting.backup(for: r.outgoing).map { b -> String in
            " " + L10n.f("Backup: %@ at %@", b.leg.lineName, Fmt.time(b.leg.startTime, tz: b.leg.from.tz))
        } ?? ""
        let text = r.isEstimate ? L10n.f("Your change at %@ may not work.", r.stopName)
            : L10n.f("Your change at %@ may not work (%lld %%).", r.stopName, r.percent)
        return text + backup
    }

    static func departure(_ leg: Leg, now: Date) -> String {
        let secs = leg.startTime.timeIntervalSince(now)
        if secs > 60 { return L10n.f("Departs in %lld min", Int(ceil(secs / 60))) }
        if secs > -60 { return L10n.t("Departs now") }
        return L10n.f("Departed %@", Fmt.time(leg.startTime, tz: leg.from.tz))
    }

    static func whereNow(_ progress: TripProgress, stops: [Place]) -> String? {
        switch progress {
        case .notStarted: return stops.first.map { L10n.f("Board at %@", $0.name) }
        case .atStop(let i): return L10n.f("Now at %@", stops[i].name)
        case .between(let i, _): return stops.indices.contains(i + 1) ? L10n.f("Next: %@", stops[i + 1].name) : nil
        case .finished: return nil
        }
    }

    static func stopState(_ i: Int, progress: TripProgress, count: Int) -> GuideStopRow.Mark {
        switch progress {
        case .notStarted: return i == 0 ? .here : .ahead
        case .finished: return i == count - 1 ? .here : .past
        case .atStop(let s): return i < s ? .past : i == s ? .here : .ahead
        case .between(let s, _): return i <= s ? .past : i == s + 1 ? .next : .ahead
        }
    }

    static func openInMaps(_ place: Place, name: String, from start: Place? = nil) {
        DirectionsApp.current.open(place.coordinate, name: name, mode: .walking,
                                   from: start.map { (point: $0.coordinate, name: ItineraryDetailView.placeName($0)) })
    }
}

/// The words for a stage, shared by the stage cards and the timeline. (The stage strip that once showed
/// them above the cards gave way to the timeline in layout A.)
private enum StageStrip {
    /// What the stage is about, with a place: where to walk to, which line, where to get off.
    fileprivate static func label(_ step: GuideStep, in it: Itinerary, destination: String) -> String {
        let leg = it.legs[step.legIndex]
        switch step.kind {
        case .walk:
            let target = it.legs[(step.legIndex + 1)...].first(where: \.isTransit)?.from.name
                ?? (step.legIndex == it.legs.count - 1 ? destination : ItineraryDetailView.placeName(leg.to))
            return leg.goTo(target)
        case .wait:
            if let d = leg.shownDirection { return L10n.f("Take %@ towards %@", leg.lineName, d) }
            return L10n.f("Take %@", leg.lineName)
        case .ride: return L10n.f("Get off at %@", leg.to.name)
        case .arrive: return L10n.f("Arrive at %@", destination)
        }
    }
}

/// One stop of the ride on a line in the line's colour; the yellow dot is where you are.
/// The line starts at the first stop and ends at the last one, without breaks between the rows.
struct GuideStopRow: View {
    enum Mark { case past, here, next, ahead }
    let stop: Place
    let state: Mark
    var isFirst = false
    let isLast: Bool
    let color: Color

    var body: some View {
        let time = stop.arrival ?? stop.departure
        let scheduled = stop.scheduledArrival ?? stop.scheduledDeparture
        let delay = time.flatMap { t in scheduled.map { Int((t.timeIntervalSince($0) / 60).rounded()) } } ?? 0
        HStack(spacing: 12) {
            // Room for the line, drawn behind the whole row (padding included) so it has no gaps.
            Color.clear.frame(width: 16, height: 1)
            Text(time.map { Fmt.time($0, tz: stop.tz) } ?? "–")
                .font(.subheadline.monospacedDigit().weight(isLast ? .bold : .regular))
                .lineLimit(1).fixedSize()
            if delay > 0 {
                Text(verbatim: "+\(delay)").font(.footnote.monospacedDigit()).foregroundStyle(Color.delay)
            }
            Text(verbatim: stop.name)
                .font(.subheadline.weight(isLast || state == .here || state == .next ? .bold : .regular))
                .lineLimit(2)
                .strikethrough(stop.cancelled == true)
            Spacer(minLength: 4)
            if isLast { Image(systemName: "figure.walk.departure").foregroundStyle(.secondary).accessibilityLabel(Text("Get off here")) }
            else if let track = TransitLabels.clean(stop.track) {
                Text(L10n.f("Pl. %@", track)).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 44, maxHeight: .infinity)
        .background(alignment: .leading) { line.frame(width: 16).accessibilityHidden(true) }
        .foregroundStyle(state == .past ? Color.secondary : Color.primary)
        .listRowSeparator(.hidden)
    }

    private var line: some View {
        let faded = color.opacity(0.35)
        return ZStack {
            VStack(spacing: 0) {
                // Above the dot: travelled once you are here or past it.
                Rectangle().fill(isFirst ? Color.clear : (state == .past || state == .here ? faded : color))
                Rectangle().fill(isLast ? Color.clear : (state == .past ? faded : color))
            }
            .frame(width: 4)
            if state == .here || state == .next {
                Circle().fill(Color.signature).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(Color.surface, lineWidth: 2.5))
            } else {
                Circle().fill(Color.surface).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(state == .past ? faded : color, lineWidth: 2.5))
            }
        }
    }
}

/// The station door a walk goes out by, on the live map.
private struct ExitMark: View {
    var body: some View {
        Image(systemName: "door.left.hand.open")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color.onInk)
            .frame(width: 26, height: 26)
            .background(Color.ink, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .accessibilityHidden(true)
    }
}

// ref 95eff08cd698
/// The map of the stage: its leg in full colour, the rest faded; you, the vehicle and the next turn.
private struct GuideMap: View {
    let itinerary: Itinerary
    let step: GuideStep
    let vehicle: LatLon?
    /// The next instruction of the walk you are on (shown over the map).
    struct Turn: Equatable {
        let symbol: String
        let text: String
        let meters: Double?
    }
    var nextTurn: Turn? = nil
    /// Spoken directions, the same switch as in the guide's menu.
    @Binding var voice: Bool
    let focus: LatLon?
    /// Where the trip is now: what lies behind is drawn light blue.
    let trace: TripTrace.Progress
    /// The walk from where you are, replacing the planned one of that leg.
    let detour: (legIndex: Int, points: [LatLon])?
    /// The station door the walk goes out by, with its number or name.
    var exit: (point: LatLon, label: String?)? = nil
    /// The stage shown is the one you are on: only then does a walk follow your position.
    var isLive = true
    /// The camera follows you (walking navigation); otherwise it frames the stage.
    var followsYou = false
    /// Bumped to follow you with the map turned your way, as the compass key does (a tap on the walk hint, #322).
    var followRequests = 0
    @State private var camera: MapCameraPosition = .automatic
    /// The map turns with the phone (like a compass) and follows you.
    @State private var followHeading = false
    /// The whole trip at once instead of the current stage (also the first card of the pager).
    @Binding var overview: Bool
    /// The whole trip or another stage is on the map: the key brings you back to now.
    var away = false
    var toggleOverview: () -> Void = {}
    @AppStorage(MapProvider.defaultsKey) private var mapProvider = MapProvider.apple.rawValue
    @Environment(LocationManager.self) private var location
    /// The map's own turn when it last stopped moving, for the arrow on your position.
    @State private var mapHeading = 0.0

    var body: some View {
        mapLayer
        .overlay(alignment: .topLeading) {
            // The panel covers the bottom, so the map's own buttons sit at the top.
            VStack(spacing: 8) {
                Button {
                    followHeading.toggle()
                    overview = false
                    withAnimation {
                        camera = followHeading ? .userLocation(followsHeading: true, fallback: stageCamera(step))
                            : stageCamera(step)
                    }
                } label: {
                    Image(systemName: followHeading ? "location.north.line.fill" : "location.north.line")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .matteSurface(in: Circle())
                }
                .accessibilityLabel(Text(followHeading ? L10n.t("Stop turning the map") : L10n.t("Turn the map with you")))
                .accessibilityAddTraits(followHeading ? .isSelected : [])
                .accessibilityIdentifier("guideFollowHeading")
                Button(action: toggleOverview) {
                    Image(systemName: away ? "location.fill" : "map")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .matteSurface(in: Circle())
                }
                .accessibilityLabel(Text(away ? L10n.t("Back to now") : L10n.t("Trip overview")))
                .accessibilityIdentifier("liveOverviewToggle")
                Button {
                    voice.toggle()
                    if !voice { GuideVoice.shared.stop() }
                } label: {
                    Image(systemName: voice ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .matteSurface(in: Circle())
                }
                .accessibilityLabel(Text(voice ? L10n.t("Turn off spoken directions") : L10n.t("Turn on spoken directions")))
                .accessibilityAddTraits(voice ? .isSelected : [])
                .accessibilityIdentifier("guideMapVoice")
            }
            .buttonStyle(.pressable)
            .padding(8)
        }
        .overlay(alignment: .top) {
            if isLive, !overview, step.kind == .walk, let nextTurn {
                TurnCard(turn: nextTurn)
                    .padding(.top, 8)
                    .padding(.horizontal, 64)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            // Moved the map by hand while walking: one tap follows you again.
            if followsYou, !overview, !followHeading, camera.positionedByUser {
                Button {
                    withAnimation { camera = stageCamera(step) }
                } label: {
                    Image(systemName: "location.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .matteSurface(in: Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Follow my location"))
                .accessibilityIdentifier("guideFollowMe")
                .padding(8)
            }
        }
        .onAppear { camera = overview ? Self.overviewCamera(itinerary) : stageCamera(step) }
        .onChange(of: step) { _, s in
            guard !followHeading, !overview else { return }
            withAnimation { camera = stageCamera(s) }
        }
        // The way from where you are came in: frame it once (not on every update while you walk).
        .onChange(of: detour == nil) { _, _ in
            guard !followHeading, !overview, step.kind == .walk, !followsYou else { return }
            withAnimation { camera = stageCamera(step) }
        }
        .onChange(of: followsYou) { _, _ in
            guard !followHeading, !overview else { return }
            withAnimation { camera = stageCamera(step) }
        }
        .onChange(of: followRequests) { _, _ in
            followHeading = true
            overview = false
            withAnimation { camera = .userLocation(followsHeading: true, fallback: stageCamera(step)) }
        }
        .onChange(of: overview) { _, whole in
            if whole { followHeading = false } else if followHeading { return }
            withAnimation { camera = whole ? Self.overviewCamera(itinerary) : stageCamera(step) }
        }
    }

    @ViewBuilder private var mapLayer: some View {
        #if canImport(GoogleMaps)
        if MapProvider.usesGoogle(mapProvider) {
            GoogleMapView(content: googleContent, camera: googleCamera)
        } else {
            appleMap
        }
        #else
        appleMap
        #endif
    }

    private var appleMap: some View {
        let current = itinerary.legs[step.legIndex]
        return Map(position: $camera) {
            ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { i, leg in
                let active = overview || i == step.legIndex
                let width: CGFloat = active ? 6 : 4
                let part = detour?.legIndex == i ? TripTrace.Parts(done: [], ahead: detour?.points ?? [])
                    : TripTrace.split(i == step.legIndex ? leg.mapPath : leg.overviewPath, legIndex: i, at: trace)
                if part.done.count > 1 {
                    MapPolyline(coordinates: part.done.map(\.clCoordinate))
                        .stroke(Color.routeTraveled, style: .leg(true, width: width))
                }
                if part.ahead.count > 1 {
                    MapPolyline(coordinates: part.ahead.map(\.clCoordinate))
                        .stroke((leg.isTransit ? leg.lineStroke : Color.routeAhead).opacity(active ? 1 : 0.6),
                                style: .leg(leg.isTransit, width: width))
                }
            }
            // Closed stretches and alerts on the way (Dec 2026).
            DisruptionMarks(disruption: DisruptionMap.of(itinerary))
            // The stops of the ride on the map (Dec 2026), as on a line plan: rings on the line, the ends larger.
            // The stop to get off (or to board) carries the marker with its name below.
            if !overview, current.isTransit, step.kind == .ride || step.kind == .wait {
                let stops = current.allStops
                ForEach(Array(stops.enumerated()), id: \.offset) { s, stop in
                    let end = s == 0 || s == stops.count - 1
                    Annotation("", coordinate: stop.coordinate.clCoordinate, anchor: .center) {
                        Circle().fill(Color.surface).frame(width: end ? 14 : 9, height: end ? 14 : 9)
                            .overlay(Circle().strokeBorder(current.lineStroke, lineWidth: end ? 3.5 : 2.5))
                    }
                }
            }
            // The whole trip: every station where you get on, change or get off, with its name.
            if overview {
                ForEach(Array(itinerary.legs.enumerated().filter { $0.element.isTransit }), id: \.offset) { _, leg in
                    Annotation(leg.from.name, coordinate: leg.from.coordinate.clCoordinate, anchor: .center) {
                        Circle().fill(Color.surface).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(leg.lineStroke, lineWidth: 3.5))
                    }
                    Annotation(leg.to.name, coordinate: leg.to.coordinate.clCoordinate, anchor: .center) {
                        Circle().fill(Color.surface).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(leg.lineStroke, lineWidth: 3.5))
                    }
                }
            }
            if overview, let first = itinerary.legs.first {
                Annotation("", coordinate: first.from.coordinate.clCoordinate, anchor: .center) { RouteMark(kind: .start) }
            }
            if let vehicle {
                Annotation("", coordinate: vehicle.clCoordinate) {
                    Circle().fill(current.lineStroke).frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(radius: 2)
                }
            }
            // A later walk: where it starts (you will be there then).
            if !isLive, !overview, step.kind == .walk {
                Annotation("", coordinate: current.from.coordinate.clCoordinate) {
                    Circle().fill(Color.routeAhead).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                }
            }
            if let exit {
                Annotation(exit.label.map { L10n.f("Take exit %@", $0) } ?? "", coordinate: exit.point.clCoordinate, anchor: .center) {
                    ExitMark()
                }
            }
            if let focus {
                Annotation("", coordinate: focus.clCoordinate) {
                    Circle().fill(Color.signature).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 2))
                }
            }
            if overview, let last = itinerary.legs.last {
                Annotation(ItineraryDetailView.placeName(last.to), coordinate: last.to.coordinate.clCoordinate, anchor: .center) {
                    RouteMark(kind: .destination)
                }
            } else {
                Marker(current.isTransit && step.kind == .wait ? current.from.name : ItineraryDetailView.placeName(current.to),
                       systemImage: step.kind == .arrive ? "flag.fill" : "mappin",
                       coordinate: (step.kind == .wait ? current.from : current.to).coordinate.clCoordinate)
                    .tint(step.kind == .arrive ? Color.danger : Color.ink)
            }
            // You, on top. Turning with you, the map points where you face: the arrow then points up.
            YouAreHere(here: location.coordinate, heading: location.heading,
                       mapHeading: followHeading ? (location.heading ?? 0) : mapHeading)
        }
        .publitMapStyle()
        .mapControls { MapUserLocationButton(); MapCompass() }
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
    }

    /// The same drawing as the Apple map, for Google's.
    private var googleContent: GoogleMapContent {
        let current = itinerary.legs[step.legIndex]
        var content = GoogleMapContent()
        for (i, leg) in itinerary.legs.enumerated() {
            let active = overview || i == step.legIndex
            let width: CGFloat = active ? 6 : 4
            let part = detour?.legIndex == i ? TripTrace.Parts(done: [], ahead: detour?.points ?? [])
                : TripTrace.split(i == step.legIndex ? leg.mapPath : leg.overviewPath, legIndex: i, at: trace)
            content.lines.append(.init(points: part.done, color: Color.routeTraveled, width: width))
            content.lines.append(.init(points: part.ahead, color: (leg.isTransit ? leg.lineStroke : Color.routeAhead).opacity(active ? 1 : 0.6),
                                       width: leg.isTransit ? width : max(3, width - 1)))
        }
        content.add(DisruptionMap.of(itinerary))
        if overview, let first = itinerary.legs.first {
            content.pins.append(.init(coordinate: first.from.coordinate,
                                      kind: .dot(color: Color.inkAction, border: .white, size: 16, borderWidth: 3)))
        }
        if overview, let last = itinerary.legs.last {
            content.pins.append(.init(coordinate: last.to.coordinate,
                                      kind: .marker(title: ItineraryDetailView.placeName(last.to), color: Color.danger)))
        } else {
            content.pins.append(.init(coordinate: (step.kind == .wait ? current.from : current.to).coordinate,
                                      kind: .marker(title: current.isTransit && step.kind == .wait ? current.from.name
                                                        : ItineraryDetailView.placeName(current.to),
                                                    color: step.kind == .arrive ? Color.danger : Color.ink)))
        }
        if let vehicle {
            content.pins.append(.init(coordinate: vehicle, kind: .dot(color: current.lineStroke, border: .white, size: 18, borderWidth: 3)))
        }
        if let focus {
            content.pins.append(.init(coordinate: focus, kind: .dot(color: Color.signature, border: .black.opacity(0.6), size: 14, borderWidth: 2)))
        }
        if let exit {
            content.pins.append(.init(coordinate: exit.point,
                                      kind: .marker(title: exit.label.map { L10n.f("Take exit %@", $0) } ?? "", color: Color.ink)))
        }
        return content
    }

    private var googleCamera: GoogleCamera {
        let leg = itinerary.legs[step.legIndex]
        if overview {
            return .fit(itinerary.legs.flatMap { $0.legGeometry.mapPoints + [$0.from.coordinate, $0.to.coordinate] })
        }
        let stage = leg.legGeometry.mapPoints + [leg.from.coordinate, leg.to.coordinate]
        if followHeading { return .follow(heading: true, fallback: stage) }
        switch step.kind {
        case .walk: return followsYou ? .follow(heading: false, fallback: stage) : .fit(detour?.points ?? stage)
        case .wait: return .around(leg.from.coordinate, meters: 900)
        case .ride: return .fit(leg.legGeometry.mapPoints + leg.allStops.map(\.coordinate))
        case .arrive: return .around(leg.to.coordinate, meters: 900)
        }
    }

    static func overviewCamera(_ it: Itinerary) -> MapCameraPosition {
        .rect(rect(it.legs.flatMap { $0.legGeometry.mapPoints + [$0.from.coordinate, $0.to.coordinate] }))
    }

    /// The camera for a stage on this map: following you on the walk you are on, else the stage's place.
    private func stageCamera(_ step: GuideStep) -> MapCameraPosition {
        Self.camera(step, itinerary, follow: followsYou, detour: detour?.points)
    }

    static func camera(_ step: GuideStep, _ it: Itinerary, follow: Bool = false, detour: [LatLon]? = nil) -> MapCameraPosition {
        let leg = it.legs[step.legIndex]
        switch step.kind {
        case .walk:
            // Not on this walk (a later one, or you are still elsewhere): its own way from start to end;
            // away from it with a way from here, that way. Only on the walk does the map follow you.
            let points = (detour?.count ?? 0) > 1 ? detour! : leg.legGeometry.mapPoints + [leg.from.coordinate, leg.to.coordinate]
            let whole = MapCameraPosition.rect(rect(points))
            return follow ? .userLocation(fallback: whole) : whole
        case .wait:
            return .camera(MapCamera(centerCoordinate: leg.from.coordinate.clCoordinate, distance: 900))
        case .ride:
            return .rect(rect(leg.legGeometry.mapPoints + leg.allStops.map(\.coordinate)))
        case .arrive:
            return .camera(MapCamera(centerCoordinate: leg.to.coordinate.clCoordinate, distance: 900))
        }
    }

    static func rect(_ points: [LatLon]) -> MKMapRect {
        let r = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1.clCoordinate), size: MKMapSize(width: 1, height: 1))) }
        let pad = max(max(r.width, r.height) * 0.15, 400)
        return r.insetBy(dx: -pad, dy: -pad)
    }
}

/// The next turn over the walking map: arrow, metres to go and the instruction.
private struct TurnCard: View {
    let turn: GuideMap.Turn

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: turn.symbol)
                .font(.title2.weight(.bold))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 1) {
                if let meters = turn.meters {
                    Text(verbatim: Fmt.distance(meters: meters)).font(.headline.monospacedDigit())
                }
                Text(verbatim: turn.text).font(.subheadline).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .matteSurface(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guideMapTurn")
    }
}

/// "Head north-east" with an arrow that points the way: turned by the compass while it works,
/// otherwise drawn with north at the top.
private struct HeadingRow: View {
    let bearing: Double
    let title: String
    @Environment(LocationManager.self) private var location

    var body: some View {
        // Only this row reads the compass, so only it redraws when the phone turns.
        let heading = location.heading
        HStack(spacing: 12) {
            Image(systemName: "location.north.fill")
                .font(.title2.weight(.bold))
                .rotationEffect(.degrees(heading.map { Compass.relative(bearing, heading: $0) } ?? bearing))
                .foregroundStyle(heading == nil ? Color.secondary : Color.ink)
                .frame(width: 36, height: 36)
                .animation(.easeOut(duration: 0.25), value: heading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if heading == nil {
                    Text("No compass: the arrow has north at the top.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Platform changed (was 3)".
private struct PlatformChangeLabel: View {
    let change: PlatformChange
    var mode: String? = nil
    var body: some View {
        Label(PlatformWord.f("Platform changed (was %@)", change.scheduled, mode: mode), systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.delay)
    }
}

/// Missed, off the path or cancelled: the next connection from where you are, compared with the
/// trip as planned, to switch to in one tap (the guide goes on with it). "Other connections"
/// lists more choices in place: the old way of opening the planner closed the trip and often
/// did not open anything (a screen cannot show over another one).
struct AlternativeRow: View {
    let trip: SavedTrip
    let from: LatLon?
    /// When to leave `from`; nil = now.
    var time: Date? = nil
    let message: String
    /// Faster ways found while nothing is wrong (a better stop on the walk): shown as they are,
    /// without a search of its own, in the calm colour of a tip instead of a warning.
    var offered: [Itinerary]? = nil
    /// A line under the message (#446: "Get off at …" when the way starts at a stop of this ride).
    var note: String? = nil
    /// "Keep my trip" for an offer of another way (#446); nil shows no such button.
    var onKeep: (() -> Void)? = nil
    @Environment(TripStore.self) private var trips
    @Environment(AppState.self) private var app
    @State private var choices: [Itinerary] = []
    @State private var searching = false
    @State private var switching = false
    @State private var showAll = false
    @State private var failed = false
    /// #486: connections that left in the last minutes, for when you caught an earlier vehicle than planned.
    @State private var earlier: [Itinerary] = []
    @State private var searchingEarlier = false
    @State private var earlierTried = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(message).foregroundStyle(Color.ink)
            } icon: {
                Image(systemName: offered == nil ? "exclamationmark.circle.fill" : "bolt.circle.fill")
                    .foregroundStyle(offered == nil ? Color.danger : Color.live)
            }
            .font(.subheadline.weight(.semibold))
            if let note {
                Label(note, systemImage: "arrow.down.to.line").font(.subheadline.weight(.semibold))
            }
            Text(verbatim: L10n.f("Your trip: arrive %@", Fmt.time(trip.itinerary.endTime, tz: trip.itinerary.legs.last?.to.tz)))
                .font(.footnote).foregroundStyle(.secondary)
            let choices = offered ?? self.choices
            ForEach(Array((showAll ? choices : Array(choices.prefix(1))).enumerated()), id: \.element.routeKey) { i, option in
                if i > 0 { Divider() }
                choice(option, primary: i == 0)
            }
            if searching {
                LogoLoader(label: L10n.t("Looking for the next connection…"), size: 40)
            } else if choices.isEmpty, failed {
                Text("No other connection found right now.").font(.footnote).foregroundStyle(.secondary)
            }
            if let onKeep {
                Button { withAnimation { onKeep() } } label: {
                    Label("Keep my trip", systemImage: "xmark").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.soft)
                .accessibilityIdentifier("guideKeepTrip")
            }
            if choices.count > 1 {
                Button { withAnimation { showAll.toggle() } } label: {
                    Label(showAll ? L10n.t("Fewer connections") : L10n.t("Other connections"),
                          systemImage: showAll ? "chevron.up" : "list.bullet")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.soft)
                .accessibilityIdentifier("guideOtherConnections")
            } else if !searching, offered == nil {
                Button { Task { await search() } } label: {
                    Label("New route from here", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.soft)
            }
            if offered == nil { earlierSection }
        }
        .padding(.vertical, 4)
        .task(id: trip.itinerary.id) {
            // Another trip (after "Switch"): the earlier ones were found for the one before.
            earlier = []; earlierTried = false; searchingEarlier = false
            if offered == nil { await search() }
        }
    }

    @ViewBuilder private func choice(_ option: Itinerary, primary: Bool) -> some View {
        let later = TripAlternative.minutesLater(option, than: trip.itinerary)
        HStack(spacing: 8) {
            if let first = option.firstTransitLeg {
                LineBadge(first, compact: true)
            } else {
                Image(systemName: "figure.walk").frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(option.firstTransitLeg.map { LiveTripView.departure($0, now: .now) } ?? L10n.t("Walk"))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: [option.firstTransitLeg?.from.name, L10n.f("Arrive %@", Fmt.time(option.endTime, tz: option.legs.last?.to.tz)),
                                Fmt.changes(option.transfers)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
                Text(TripAlternative.comparison(option, than: trip.itinerary))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(later > 2 ? Color.delay : later < 0 ? Color.live : Color.secondary)
            }
            Spacer(minLength: 4)
            if !primary { switchButton(option, compact: true) }
        }
        .accessibilityElement(children: .combine)
        if primary { switchButton(option, compact: false) }
    }

    @ViewBuilder private func switchButton(_ option: Itinerary, compact: Bool) -> some View {
        Button {
            switching = true
            Task {
                await TripSession.reroute(trip, to: option, in: trips)
                switching = false
                showAll = false
            }
        } label: {
            if compact {
                Text("Switch").font(.subheadline.weight(.semibold))
            } else {
                Label("Switch to this connection", systemImage: "arrow.triangle.branch")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .buttonStyle(.ink)
        .disabled(switching)
        .accessibilityIdentifier(compact ? "guideSwitchOther" : "guideSwitchConnection")
    }

    /// #486: on board an earlier vehicle than planned, the ones you can still catch are all later. These left
    /// in the last minutes; switching to one makes the trip follow it.
    @ViewBuilder private var earlierSection: some View {
        if !earlier.isEmpty {
            Divider()
            ForEach(earlier, id: \.routeKey) { option in
                choice(option, primary: false)
            }
        } else if searchingEarlier {
            LogoLoader(label: L10n.t("Looking for the next connection…"), size: 40)
        } else if earlierTried {
            Text("No other connection found right now.").font(.footnote).foregroundStyle(.secondary)
        }
        if earlier.isEmpty, !searchingEarlier, !earlierTried {
            Button { Task { await searchEarlier() } } label: {
                Label(L10n.t("Earlier connections"), systemImage: "chevron.backward")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.soft)
            .accessibilityIdentifier("guideEarlierConnections")
        }
    }

    private func searchEarlier() async {
        guard let from, let dest = trip.itinerary.legs.last?.to else { earlierTried = true; return }
        searchingEarlier = true
        let tripId = trip.itinerary.id
        // After a switch mid-search the new trip starts afresh (`.task(id:)`), with its own button.
        defer { if tripId == trip.itinerary.id { searchingEarlier = false; earlierTried = true } }
        // From the same place and time as the search above: the stop of a shaky change at its time, else here now.
        let now = time ?? .now
        guard let res = try? await TransitousClient.shared.plan(from: from, to: dest.coordinate,
                                                                 time: TripAlternative.earlierSearchTime(at: now), arriveBy: false,
                                                                 options: app.routeOptions,
                                                                 stops: PlanStops(from: nil, to: dest.stopId)) else { return }
        let known = Set(choices.map(\.routeKey))
        let enriched = await LiveOverlay.apply(res.itineraries, budget: 3)
        guard tripId == trip.itinerary.id else { return }
        earlier = TripAlternative.earlierChoices(enriched, at: now).filter { !known.contains($0.routeKey) }
    }

    private func search() async {
        guard let from, let dest = trip.itinerary.legs.last?.to else { failed = true; return }
        searching = true
        defer { searching = false }
        failed = false
        guard let res = try? await TransitousClient.shared.plan(from: from, to: dest.coordinate, time: time, arriveBy: false,
                                                                 options: app.routeOptions,
                                                                 stops: PlanStops(from: nil, to: dest.stopId)) else { failed = true; return }
        let enriched = await LiveOverlay.apply(res.itineraries, budget: 3)
        choices = TripAlternative.choices(enriched, at: .now)
        failed = choices.isEmpty
    }
}

/// The trip as tiles you swipe through (Dec 2026, feedback on build 145): the whole trip, then one tile per
/// thing to do (`TripTile`): get to the first vehicle, each ride, each change, arrive. The ride tile is the
/// ride itself (line, direction, where you are among its stops, where you get off, minutes left); the change
/// tile is the whole change (where, platforms, minutes to spare, the next line). Nothing is said twice:
/// the separate ride and next-change cards under the stage card are gone. A tap on a tile shows it on the
/// map and in detail in the panel.
private struct TilePager: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let steps: [GuideStep]
    let tiles: [TripTile]
    let itinerary: Itinerary
    let destination: String
    let live: Int
    let now: Date
    /// Where you are on the ride under way (for its tile).
    let rideProgress: TripProgress?
    /// The step on the map; nil for the whole trip.
    let shown: Int?
    /// Ink & Dot 2.0 (experiment): the phase tiles (`LivePhaseTile`).
    let v2: Bool
    /// What is wrong right now, for the tile you are on (v2).
    let problem: PhaseProblem?
    let onAlternatives: (PhaseAlternatives) -> Void
    let onShow: (Int?) -> Void
    /// The tile in front: -1 is the whole trip.
    @State private var position: Int?
    /// Set while the pager scrolls by itself, so the tiles it passes are not picked.
    @State private var target: Int?

    static let height: CGFloat = 128

    private var shownTile: Int? { shown.flatMap { TripTile.index(of: $0, in: tiles) } }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                overviewCard
                    .containerRelativeFrame(.horizontal) { w, _ in w - 32 }
                    .id(-1)
                ForEach(tiles.indices, id: \.self) { t in
                    tile(t)
                        .containerRelativeFrame(.horizontal) { w, _ in w - 32 }
                        .id(t)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $position)
        // A sideways scroll view would take all the height it is offered.
        .frame(height: Self.height)
        .padding(.horizontal, -12)
        .onAppear { position = shownTile ?? -1 }
        .onChange(of: shownTile) { _, t in
            let wanted = t ?? -1
            guard position != wanted else { return }
            target = wanted
            withAnimation(.snappy) { position = wanted }
        }
        .onChange(of: position) { _, p in
            guard let p else { return }
            if let target {
                if p == target { self.target = nil }
                return
            }
            guard p >= 0, tiles.indices.contains(p) else {
                if shown != nil { onShow(nil) }
                return
            }
            if shownTile != p { onShow(tiles[p].step(live: live)) }
        }
    }

    private var overviewCard: some View {
        let first = itinerary.legs.first, last = itinerary.legs.last
        return frame(selected: shown == nil, action: { if shown != nil { onShow(nil) } }) {
            if typeSize.isAccessibilitySize {
                Text(L10n.t("Trip overview")).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.8)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.title3.weight(.semibold))
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.t("Trip overview")).font(.headline).lineLimit(1)
                        if let first, let last {
                            Text(verbatim: "\(Fmt.time(first.startTime, tz: first.from.tz)) – \(Fmt.time(last.endTime, tz: last.to.tz)) · \(Fmt.duration(seconds: Int(last.endTime.timeIntervalSince(first.startTime))))")
                                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                        }
                        // The lines in order: the trip at a glance, as a picture rather than words.
                        // Every ride, never a name cut in the middle: short rides shrink to their symbol, then "+2"
                        // (a trip with six rides showed "I C'" and lost the last one, 16.12.2026).
                        RouteLineChips(itinerary: itinerary)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(RouteLineChips.spoken(itinerary))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ t: Int) -> some View {
        let tile = tiles[t]
        let isNow = tile.steps.contains(live)
        let done = tile.steps.allSatisfy { $0 < live }
        if v2 {
            LivePhaseTile(tile: tile, steps: steps, itinerary: itinerary, destination: destination, live: live, now: now,
                          rideProgress: isNow ? rideProgress : nil, problem: problem, selected: shownTile == t,
                          height: Self.height,
                          onSelect: { if shownTile != t { onShow(tile.step(live: live)) } },
                          onAlternatives: onAlternatives)
                .opacity(done ? 0.55 : 1)
        } else {
            standardTile(t, tile: tile, isNow: isNow, done: done)
        }
    }

    @ViewBuilder
    private func standardTile(_ t: Int, tile: TripTile, isNow: Bool, done: Bool) -> some View {
        frame(selected: shownTile == t, action: { if shownTile != t { onShow(tile.step(live: live)) } }) {
            if typeSize.isAccessibilitySize {
                // In the fixed-height pager use the same instruction as the timeline.
                // Full stop lists and times are in the scrollable details below.
                let step = steps[tile.step(live: live)]
                Text(verbatim: StageStrip.label(step, in: itinerary, destination: destination))
                    .font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
            } else {
                switch tile.kind {
                case .ride: rideTile(tile, isNow: isNow)
                case .start, .change, .arrive: stepTile(tile, isNow: isNow)
                }
            }
        }
        .opacity(done ? 0.55 : 1)
    }

    /// The ride: line and direction, where you are among its stops, where you get off and when.
    private func rideTile(_ tile: TripTile, isNow: Bool) -> some View {
        let leg = itinerary.legs[tile.legIndex]
        let progress: TripProgress = isNow ? (rideProgress ?? .notStarted) : (tile.steps[0] < live ? .finished : .notStarted)
        let left = max(0, Int((leg.endTime.timeIntervalSince(now) / 60).rounded(.up)))
        return VStack(alignment: .leading, spacing: 4) {
            RideGlanceCard(leg: leg, progress: progress, embedded: true, minutesLeft: isNow && left < 120 ? left : nil)
        }
    }

    /// Getting to the first vehicle, a change, or the arrival: what to do, the next line, platforms, the time.
    private func stepTile(_ tile: TripTile, isNow: Bool) -> some View {
        let leg = itinerary.legs[tile.legIndex]
        let shownStep = tile.step(live: live)
        let step = steps[shownStep]
        let change = tile.kind == .change ? TransferInfo(before: tile.legIndex, in: itinerary) : nil
        let next: Leg? = tile.kind == .arrive ? nil : leg
        // The moment that counts: the next vehicle leaves, or you arrive.
        let until: Date = next?.startTime ?? leg.endTime
        let left = max(0, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
        let title: String = {
            if let change { return L10n.f("Change at %@", change.arrivalStop.name) }
            if tile.kind == .arrive { return L10n.f("Arrive at %@", destination) }
            return StageStrip.label(step, in: itinerary, destination: destination)
        }()
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if isNow { nowMark }
                    if let next {
                        LineBadge(next, compact: true)
                        if let d = next.shownDirection {
                            Text(verbatim: d).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } else {
                        Image(systemName: tile.kind == .arrive ? "flag.checkered" : StagePager.icon(step, itinerary.legs[step.legIndex]))
                            .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                Text(verbatim: title)
                    .font(isNow ? .title3.weight(.heavy) : .headline)
                    .lineLimit(2).minimumScaleFactor(0.8)
                facts(tile, change: change, next: next)
            }
            Spacer(minLength: 8)
            if isNow, !(tile.kind == .arrive && step.kind == .arrive) {
                bigNumber(left: left, until: until)
            }
        }
    }

    /// One line of facts under the title: platforms and minutes to spare at a change, the platform and time of
    /// the next departure, the time of arrival.
    @ViewBuilder
    private func facts(_ tile: TripTile, change: TransferInfo?, next: Leg?) -> some View {
        HStack(spacing: 6) {
            if let change {
                let tint = LiveChanges.tint(change, chance: LiveChanges.chance(into: tile.legIndex, in: itinerary))
                Text(verbatim: LiveChanges.spare(change)).fontWeight(.semibold)
                    .foregroundStyle(tint == .secondary ? Color.secondary : tint)
                if let platforms = Self.platforms(change) {
                    Text(verbatim: platforms).fontWeight(.bold).foregroundStyle(Color.ink)
                }
            } else if let next {
                Text(verbatim: Fmt.time(next.startTime, tz: next.from.tz)).foregroundStyle(.secondary)
                if let track = next.from.platformChange?.now ?? TransitLabels.clean(next.from.track) {
                    Text(verbatim: PlatformWord.long(track, mode: next.mode))
                        .fontWeight(.bold)
                        .foregroundStyle(next.from.platformChange != nil ? Color.delay : Color.ink)
                }
            } else if let last = itinerary.legs.last {
                Text(verbatim: Fmt.time(last.endTime, tz: last.to.tz)).foregroundStyle(.secondary)
            }
        }
        .font(.footnote).monospacedDigit().lineLimit(1)
    }

    /// "Pl. 2 → Pl. 3", or just the platform to go to.
    static func platforms(_ c: TransferInfo) -> String? {
        let from = TransitLabels.clean(c.fromTrack).map { PlatformWord.short($0, mode: c.fromMode) }
        let to = TransitLabels.clean(c.toTrack).map { PlatformWord.short($0, mode: c.toMode) }
        switch (from, to) {
        case let (f?, t?): return "\(f) → \(t)"
        case let (nil, t?): return "→ \(t)"
        case let (f?, nil): return f
        default: return nil
        }
    }

    private var nowMark: some View {
        HStack(spacing: 4) {
            SignatureDot(size: 7)
            Text(verbatim: L10n.t("now").localizedCapitalized).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    /// The minutes, large; far ahead the hours or the day.
    @ViewBuilder
    private func bigNumber(left: Int, until: Date) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            if left >= 24 * 60 {
                Text(until, format: .dateTime.weekday(.abbreviated)).font(.system(size: 30, weight: .heavy))
                Text(until, format: .dateTime.day().month(.abbreviated)).font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            } else if left >= 120 {
                Text(verbatim: "\(left / 60)").font(.system(size: 34, weight: .heavy).monospacedDigit())
                Text(verbatim: "h").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            } else {
                Text(verbatim: "\(left)").font(.system(size: 34, weight: .heavy).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: left)
                Text("min").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            }
        }
    }

    /// A tile is a key: it gives way under the finger like every card that opens (docs/design §5, rule 10),
    /// and a keyboard or switch reaches it.
    private func frame<C: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder _ content: () -> C) -> some View {
        Button(action: action) {
            content()
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(selected ? Color.ink.opacity(0.35) : Color.primary.opacity(0.06)))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressableRow)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.snappy, value: selected)
    }
}

/// Symbols for a stage (shared with the panel).
private enum StagePager {
    fileprivate static func icon(_ step: GuideStep, _ leg: Leg) -> String {
        switch step.kind {
        case .walk: return leg.rental.map { $0.kind.symbol } ?? ModeStyle.symbol(leg.mode)
        case .wait: return "clock"
        case .ride: return ModeStyle.symbol(leg.mode)
        case .arrive: return "flag.checkered"
        }
    }
}

/// One look per walk to a ride for a way that arrives clearly sooner (#110): the routes from where you
/// are to the trip's destination, leaving now. Asked once per walk (`key`), not as you move; what is
/// shown of them is decided on every redraw (`TripAlternative.faster`), so a route that has left or
/// no longer beats the trip drops out by itself.
@MainActor @Observable
final class FasterWay {
    private(set) var key = ""
    private(set) var options: [Itinerary] = []

    func look(key: String, from: LatLon?, trip: SavedTrip, options routeOptions: RouteOptions) async {
        guard !key.isEmpty, key != self.key, let from, let dest = trip.itinerary.legs.last?.to else { return }
        self.key = key
        options = []
        // An extra (`PlanBudget`): looked for on the side, not asked for.
        guard let res = try? await PlanBudget.$extra.withValue(true, operation: {
                  try await TransitousClient.shared.plan(from: from, to: dest.coordinate, time: nil, arriveBy: false,
                                                         options: routeOptions, stops: PlanStops(from: nil, to: dest.stopId))
              }),
              !Task.isCancelled else {
            // Not answered (offline, or the walk ended meanwhile): the next walk, or this one again, may ask anew.
            if self.key == key { self.key = "" }
            return
        }
        let enriched = await LiveOverlay.apply(res.itineraries, budget: 3)
        guard self.key == key else { return }
        options = enriched
    }
}

/// A walk from where you are to the stop, from Apple Maps; asked again as you move (about every 50 m).
@MainActor @Observable
final class WalkDetour {
    struct Route {
        let to: LatLon
        let points: [LatLon]
        let distance: Double
        let seconds: TimeInterval
        let steps: [String]
    }

    private(set) var route: Route?

    func update(from: LatLon?, to: LatLon?) async {
        guard let from, let to else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.clCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.clCoordinate))
        request.transportType = .walking
        guard let found = try? await MKDirections(request: request).calculate().routes.first, !Task.isCancelled else { return }
        let line = found.polyline
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: line.pointCount)
        line.getCoordinates(&coords, range: NSRange(location: 0, length: line.pointCount))
        route = Route(to: to, points: [from] + coords.map { LatLon(lat: $0.latitude, lon: $0.longitude) },
                      distance: found.distance, seconds: found.expectedTravelTime,
                      steps: found.steps.map(\.instructions).filter { !$0.isEmpty })
    }
}

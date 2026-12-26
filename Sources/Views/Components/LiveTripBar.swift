import SwiftUI

/// A bar above the tab bar while a saved trip is on: what to do next ("Leave in 6 min",
/// "Get off at …"), the line, delay and how far along the trip is. Tap for the trip with live status.
/// Shown 30 min before leaving until 5 min after arrival, or for the trip started by hand.
/// ▶ starts the trip; a started trip shows as a dark live bar with a ring and a countdown.
struct LiveTripBar: View {
    @Environment(TripStore.self) private var trips
    @Environment(AppState.self) private var app
    @Environment(PassStore.self) private var passes
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.8))) private var pull: CGFloat = 0
    /// Hidden by hand for this trip only; the next trip shows again.
    @AppStorage("liveBarHiddenTrip") private var hiddenId = ""

    var body: some View {
        // Minute clock: countdowns are in whole minutes, so one redraw a minute is enough.
        let now = Ticker.minute.now
        // A started trip always shows: hidden before it was started, it used to stay out of the bar
        // while it ran (Live Activity on, "Active trip" in Nearby), with no way to end it from here
        // (feedback on build 98: "I tapped the X and the trip is still active").
        let current = trips.current(now: now).flatMap { $0.id == hiddenId && trips.activeTripId != $0.id ? nil : $0 }
        Group {
            if let trip = current {
                bar(trip, now: now)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .task(id: "\(trip.id)|\(scenePhase)") { await follow(trip.id) }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: current?.id)
    }

    private func bar(_ trip: SavedTrip, now: Date) -> some View {
        let it = trip.itinerary
        let started = trips.activeTrip?.id == trip.id
        // Started: the countdown stands on its own, so the headline says "Leave at 14:05".
        let status = TripStatus.at(now, it, countdown: !started)
        let leg = it.transitLegs.first { $0.endTime > now }
        let total = max(it.endTime.timeIntervalSince(it.startTime), 60)
        let progress = min(max(now.timeIntervalSince(it.startTime) / total, 0), 1)
        let alert = status.phase == .cancelled || status.delayMinutes > 0
        let color: Color = status.phase == .cancelled ? .danger : status.delayMinutes > 0 ? .delay : .ink
        return HStack(spacing: 10) {
            Button { app.deepLink = .trip(trip.id) } label: {
                if started && typeSize.isAccessibilitySize {
                    // The ring, badge and separate countdown can consume the whole row.
                    // Give the next instruction the available width at accessibility sizes.
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: status.headline)
                            .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        Text(verbatim: status.detail.isEmpty ? trip.title : status.detail)
                            .font(.caption).lineLimit(1)
                    }
                    .foregroundStyle(Color.onInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityLabel(Text(verbatim: [L10n.t("Live trip"), status.headline, status.detail].joined(separator: ", ")))
                } else if started {
                    liveContent(trip, status: status, leg: leg, progress: progress, now: now)
                } else {
                    HStack(spacing: 10) {
                        if let leg { LineBadge(leg) } else {
                            Image(systemName: status.phase == .arrived ? "flag.checkered" : "figure.walk")
                                .font(.body.weight(.semibold)).frame(width: 28)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(verbatim: status.headline).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if status.delayMinutes > 0 {
                                    Text(verbatim: "+\(status.delayMinutes)").font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(Color.delay)
                                }
                            }
                            Text(verbatim: status.detail.isEmpty ? trip.title : status.detail)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            InkProgress(value: progress, tint: color).padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.pressableRow)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("liveTripBar")
            if started {
                // Ends the trip, not only the bar: reminders, Live Activity and watch stop with it.
                CloseKey(label: L10n.t("End trip"), look: .bare, tint: Color.onInk.opacity(0.7)) {
                    hiddenId = trip.id
                    Task { await TripSession.stop(trip, in: trips) }
                }
                .accessibilityIdentifier("liveTripBarEnd")
            } else {
                if status.phase != .arrived && status.phase != .cancelled {
                    // Like starting a workout: one tap and the trip screen guides you.
                    Button { Task { await start(trip) } } label: {
                        Image(systemName: "play.fill").font(.subheadline.weight(.bold)).foregroundStyle(Color.black)
                            .frame(width: 36, height: 36)
                            .background(Color.signature, in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Start trip"))
                    .accessibilityIdentifier("liveTripBarStart")
                }
                CloseKey(label: L10n.t("Hide"), look: .bare) { hiddenId = trip.id }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, started ? 10 : 8)
        .background {
            if started {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.ink)
            } else {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.surface)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: started ? 24 : 22, style: .continuous)
            .strokeBorder(started ? Color.clear : alert ? color.opacity(0.35) : Color.primary.opacity(0.08)))
        .overlay(alignment: .top) {
            Capsule().fill(started ? Color.onInk.opacity(0.35) : Color.ink.opacity(0.2))
                .frame(width: 24, height: 3).padding(.top, 3).accessibilityHidden(true)
        }
        #if DEBUG
        .background { if LayoutAudit.enabled { LayoutMarker(name: "live") } }
        #endif
        .offset(y: reduceMotion ? 0 : pull)
        .simultaneousGesture(DragGesture(minimumDistance: 12)
            .updating($pull) { value, state, transaction in
                transaction.animation = nil
                if abs(value.translation.height) > abs(value.translation.width) {
                    state = max(-36, min(0, value.translation.height * 0.25))
                }
            }
            .onEnded { value in
                if abs(value.translation.height) > abs(value.translation.width),
                   value.translation.height < -40 || (value.translation.height < -15 && value.predictedEndTranslation.height < -100) {
                    app.deepLink = .trip(trip.id)
                }
            })
        .accessibilityAction(named: Text("Open trip")) { app.deepLink = .trip(trip.id) }
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    /// A started trip, like a running workout: a ring for the trip so far, what to do now,
    /// and a big countdown to the next moment (leave, departure, get off).
    private func liveContent(_ trip: SavedTrip, status: TripStatus, leg: Leg?, progress: Double, now: Date) -> some View {
        let mins = Int(ceil(status.nextEvent.timeIntervalSince(now) / 60))
        let showCountdown = status.phase != .arrived && status.phase != .cancelled && mins >= 0
        let symbol: String = switch status.phase {
        case .beforeLeaving: "figure.walk.departure"
        case .walking: "figure.walk"
        case .transfer: leg.map { ModeStyle.symbol($0.mode) } ?? "arrow.triangle.swap"
        case .riding: leg.map { ModeStyle.symbol($0.mode) } ?? "tram.fill"
        case .arrived: "flag.checkered"
        case .cancelled: "exclamationmark.triangle.fill"
        }
        return HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Color.onInk.opacity(0.18), lineWidth: 4)
                Circle().trim(from: 0, to: max(progress, 0.02))
                    .stroke(Color.signature, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Color.onInk)
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle().fill(status.phase == .cancelled ? Color.danger : Color.live).frame(width: 6, height: 6)
                    Text("Live trip").font(.caption2.weight(.bold)).lineLimit(1)
                        .foregroundStyle(Color.onInk.opacity(0.7))
                    if let leg, status.phase == .riding || status.phase == .transfer {
                        LineBadge(leg, compact: true)
                    }
                }
                HStack(spacing: 6) {
                    Text(verbatim: status.headline).font(.subheadline.weight(.bold)).lineLimit(1)
                    if status.delayMinutes > 0 {
                        Text(verbatim: "+\(status.delayMinutes)").font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.delay)
                    }
                }
                .foregroundStyle(Color.onInk)
                Text(verbatim: status.detail.isEmpty ? trip.title : status.detail)
                    .font(.caption).foregroundStyle(Color.onInk.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showCountdown {
                VStack(spacing: 0) {
                    if mins < 60 {
                        Text(verbatim: "\(mins)").font(.title2.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText(value: Double(mins)))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: mins)
                        Text("min").font(.caption2.weight(.semibold)).foregroundStyle(Color.onInk.opacity(0.7))
                    } else {
                        Text(Fmt.time(status.nextEvent, tz: trip.itinerary.legs.first?.from.tz))
                            .font(.headline.weight(.bold).monospacedDigit())
                    }
                }
                .foregroundStyle(Color.onInk)
                .fixedSize()
            }
            Image(systemName: "chevron.up").font(.caption.weight(.bold)).foregroundStyle(Color.onInk.opacity(0.5))
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private func start(_ trip: SavedTrip) async {
        app.deepLink = .trip(trip.id)
        await TripSession.start(trip, in: trips, hasTicket: !passes.passes(forTrip: trip.id, at: trip.startTime).isEmpty)
    }

    /// Live times every 90 s while the app is open and the trip is not over.
    private func follow(_ id: String) async {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
            guard let t = trips.trip(id), t.endTime > .now else { return }
            await SavedTripView.refresh(t, in: trips)
            try? await Task.sleep(for: Energy.duration(90))
        }
    }
}

/// NavigationStack's destinations do not reliably honour an inset applied outside the stack.
/// Measure the actual bar (Dynamic Type included), then reserve it on each content scroller.
private struct LiveBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct LiveBarInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

/// The live bar's top edge on screen (global), nil while there is no bar.
private struct LiveBarTopKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct LiveBarTopPreference: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

private struct PinnedBottomPreference: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension EnvironmentValues {
    var liveBarInset: CGFloat {
        get { self[LiveBarInsetKey.self] }
        set { self[LiveBarInsetKey.self] = newValue }
    }
    var liveBarTop: CGFloat? {
        get { self[LiveBarTopKey.self] }
        set { self[LiveBarTopKey.self] = newValue }
    }
}

private struct LiveTripBarHost: ViewModifier {
    /// The ground behind the bar only on the phone: on iPad and Mac the bar floats over the map and the
    /// detail pane, which must stay visible.
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var height: CGFloat = 0
    @State private var top: CGFloat?

    func body(content: Content) -> some View {
        content
            .environment(\.liveBarInset, height)
            .environment(\.liveBarTop, height > 0 ? top : nil)
            // Everything in the tab keeps clear of the bar, not only lists: buttons and notes
            // pinned to the bottom (Plan's search key, "Updated", map controls) were hidden behind it.
            // Scrolling content still runs under it.
            .safeAreaPadding(.bottom, height)
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) { LiveTripBar() }
                    .fixedSize(horizontal: false, vertical: true)
                    // The ground behind the bar down to the screen's edge, fading in above it: routes and
                    // headings no longer peek out between the live bar and the tab bar or show through the
                    // tab bar (tap test 11 Dec 2026, Plan and Saved).
                    .background(alignment: .top) {
                        if height > 0, sizeClass == .compact {
                            VStack(spacing: 0) {
                                BottomBarFade()
                                Color.ground
                            }
                            .padding(.top, -BottomBarFade.height)
                            .ignoresSafeArea(edges: .bottom)
                            .allowsHitTesting(false)
                        }
                    }
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: LiveBarHeightKey.self, value: proxy.size.height)
                                .preference(key: LiveBarTopPreference.self, value: proxy.frame(in: .global).minY)
                        }
                    }
            }
            .onPreferenceChange(LiveBarTopPreference.self) { value in
                guard let value, abs(value - (top ?? -1)) > 0.5 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { top = value }
            }
            .onPreferenceChange(LiveBarHeightKey.self) { value in
                // Geometry must not inherit row/appearance animations and bounce the list.
                guard abs(value - height) > 0.5 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { height = value }
            }
    }
}

/// A bar pinned to the bottom of a pushed screen (Route's Start, Save, Calendar … bar) stays above the
/// live bar. Pushed screens do not always get the tab's bottom padding (see `LiveTripBarHost`), and then
/// the live bar lay over the whole action bar (feedback on build 156: "while a trip runs I can't start,
/// save or add to the calendar"). The bar's lower edge is measured on screen; where it reaches below the
/// live bar's top, it is lifted by that much (a filled strip under it, hidden by the live bar). Where the
/// padding did arrive the two edges meet and nothing changes.
private struct ClearOfLiveBar: ViewModifier {
    @Environment(\.liveBarTop) private var liveTop
    /// Zero in sheets and screens without the bar (they reset it), where the bar's top does not apply.
    @Environment(\.liveBarInset) private var liveInset
    @State private var bottom: CGFloat = 0
    /// What fills the strip under the lifted content: the bar's own surface, or the page's ground.
    var fill: Color = .surface

    func body(content: Content) -> some View {
        let lift = liveInset > 0 ? liveTop.map { max(0, bottom - $0) } ?? 0 : 0
        VStack(spacing: 0) {
            content
                #if DEBUG
                .background { if LayoutAudit.enabled { LayoutMarker(name: "actions") } }
                #endif
            if lift > 0.5 { fill.frame(height: lift).accessibilityHidden(true) }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: PinnedBottomPreference.self, value: proxy.frame(in: .global).maxY)
            }
        }
        .onPreferenceChange(PinnedBottomPreference.self) { value in
            guard abs(value - bottom) > 0.5 else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { bottom = value }
        }
    }
}

private struct LiveBarPadding: ViewModifier {
    @Environment(\.liveBarInset) private var height
    /// The host already pads the whole tab (see `LiveTripBarHost`); kept so call sites stay valid.
    func body(content: Content) -> some View { content }
}

extension View {
    /// Install once, on the tab's NavigationStack. Sheets with no bar reset liveBarInset to zero.
    func liveTripBar() -> some View { modifier(LiveTripBarHost()) }
    func liveBarPadding() -> some View { modifier(LiveBarPadding()) }
    /// For a bar pinned to the bottom of a screen: kept above the live bar (`ClearOfLiveBar`).
    func clearOfLiveBar(fill: Color = .surface) -> some View { modifier(ClearOfLiveBar(fill: fill)) }
}

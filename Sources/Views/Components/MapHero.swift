import SwiftUI

/// A map as the picture at the top of a screen, like the route of a workout in a fitness app:
/// edge to edge, up under the navigation bar, fading into the background right above the first card,
/// and the list scrolls up over it (feedback 2026-11-17: "the part in red is so well done" — the
/// Nearby look of build 87; build 88 put the map into an inset, rounded list row, which looked like
/// a frame around it). The map stays live: move it, zoom it, tap what is on it (feedback
/// 2026-11-16: "everywhere, also in the small state"). The expand key opens the full map.
///
/// How: the list's first section is `MapHeroSpace`, an empty row that only says where it is. The
/// map lies over the list (`MapHeroLayer`), moved along with that row, so it gets its touches
/// (a map behind a list never does). It ends at the first card, so the card stays tappable.
/// The same on every screen with a map at the top: Nearby, a stop, a route, Go now, a trip and a line.
///
/// The hide key on the map takes it away on all of them (`MapAtTop`, #510): the map is not built at all
/// then, and the first row shrinks to the "Show map" key.
enum MapHero {
    /// Map below the navigation bar down to the first card.
    static let height: CGFloat = 300
    /// Lower part of the map that fades into the background, above the first card.
    static let fade: CGFloat = 64
    /// Gap between the hero row and the first card (`listSectionSpacing`).
    static let gap: CGFloat = 12
    static let space = "mapHero"
    /// A map whose screen is covered (another tab, a screen pushed over it) is let go after this
    /// long, and at once in the background or when iOS warns about memory. Each live map holds
    /// tiles and a render surface; several of them, kept under other screens, cost memory and froze
    /// the app for seconds when iOS brought them all back at once (diagnostics of build 96:
    /// 5.8 s in the map renderer on the way back from Tickets to Nearby). Coming back builds a
    /// fresh map; a quick look at another tab keeps it.
    static let releaseDelay: Duration = .seconds(20)
    /// Pulled down this far (points), the list opens the full map where that is offered (#17):
    /// well past the pull that refreshes, so a refresh does not open it by accident.
    static let pullToExpand: CGFloat = 170
    static let zoomID = "mapHeroZoom"

    /// Hiding and showing the map; at once with Reduce Motion.
    static func toggleAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.25)
    }
}

/// Where the hero row is in the list; nil while it is scrolled out of the list.
struct MapHeroFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue() { value = next }
    }
}

/// Where the hero row is on screen, written by the row itself and read by the map over the list.
/// An observed object handed down through the environment, not a preference: preferences from a
/// List row did not reach the list while scrolling (UI test F31: the list moved 121 pt, the map 0).
@Observable
final class MapHeroTrack {
    /// The row's top in global (screen) coordinates; nil while it is out of the list.
    var globalY: CGFloat?
    var restGlobalY: CGFloat?
}

/// The list's first section: the free space the map shows through.
/// With the map hidden (#510) it is only as tall as the key that brings the map back.
struct MapHeroSpace: View {
    @Environment(MapHeroTrack.self) private var track: MapHeroTrack?
    @AppStorage(MapAtTop.defaultsKey) private var shown = MapAtTop.defaultValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            // One row in both states, so its place keeps being reported while the map comes and goes.
            ZStack {
                if shown {
                    Color.clear
                        .frame(height: MapHero.height)
                        .accessibilityHidden(true)
                } else {
                    showKey
                }
            }
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { g in
                    Color.clear.preference(key: MapHeroFrameKey.self, value: g.frame(in: .named(MapHero.space)))
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y in
                guard let track else { return }
                if track.restGlobalY == nil { track.restGlobalY = y }
                track.globalY = y
            }
            .onDisappear { track?.globalY = nil }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    /// Where the map's own keys were: at the trailing edge, above the first card.
    private var showKey: some View {
        Button {
            withAnimation(MapHero.toggleAnimation(reduceMotion: reduceMotion)) { shown = true }
        } label: {
            Label(L10n.t("Show map"), systemImage: "map")
        }
        .buttonStyle(.chip)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityIdentifier("mapHeroShow")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The map over the list, placed after `MapHeroSpace`'s row. It ends at the first card's top edge:
/// MapKit's map is a UIKit view, and a shape cut out of it does not stop it taking touches, so it
/// must not lie over the card at all (a cut-out version swallowed taps on "Where to now?").
private struct MapHeroLayer<M: View>: View {
    /// How far the list has moved from its rest: negative scrolled up, positive pulled down.
    let moved: CGFloat
    /// The hero row's top on screen (global), when the row reports it: then the map is placed from
    /// it directly, not from a rest remembered once (on Route that rest was caught mid-push and
    /// the map lay over "Leave now", feedback 2026-11-17).
    var rowTop: CGFloat? = nil
    let map: (EdgeInsets) -> M
    var tourTarget: TourTarget? = nil
    let onExpand: () -> Void
    let onHide: () -> Void

    var body: some View {
        GeometryReader { g in
            // Placed from the bar's lower edge, where the hero row sits at rest (as in build 87), and
            // moved exactly as far as the list.
            let bar = g.safeAreaInsets.top
            // The row's distance below the bar's lower edge (the top of this reader).
            let moved = rowTop.map { $0 - g.frame(in: .global).minY } ?? self.moved
            // Scrolled up the map goes along; pulled down (refresh) it stays and stretches.
            let top = min(0, moved)
            // The first card moves with the list both ways (the bug of builds 91–93: it was held at
            // its rest, so scrolling up made the map taller by as much as it moved up, and its lower
            // edge with the cards under it stood still).
            let cardTop = bar + MapHero.height + moved
            let height = max(1, cardTop - top)
            // The map itself keeps its size at rest; pulled down it is scaled up from the top edge
            // instead of made taller. A map resized on every frame of the pull lays out its tiles,
            // pins and region again each time, and the pull stuttered (feedback 2026-11-30).
            // Scrolled up it is cut to the part above the first card again, as before build 121: a map at
            // its rest size reached down over the cards there, and MapKit's view took their taps
            // (feedback 2026-11-30: "the map does not open").
            let rest = max(1, bar + MapHero.height)
            let stretch = max(1, height / rest)
            let mapHeight = min(rest, height)

            // Read in the safe area, drawn from the top of the screen (like build 87's map).
            ZStack(alignment: .top) {
                // The insets keep the content in the part that shows: not under the bar, not in the fade.
                map(EdgeInsets(top: bar, leading: 0, bottom: MapHero.fade, trailing: 0))
                    .frame(width: g.size.width, height: mapHeight)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: max(0, (mapHeight - MapHero.fade) / mapHeight)),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .scaleEffect(stretch, anchor: .top)
                    .frame(width: g.size.width, height: height, alignment: .top)
                    .overlay(alignment: .bottomTrailing) {
                        HStack(spacing: 8) {
                            key("eye.slash", action: onHide)
                                .accessibilityLabel(Text(L10n.t("Hide map")))
                                .accessibilityIdentifier("mapHeroHide")
                            key("arrow.up.left.and.arrow.down.right", action: onExpand)
                                .accessibilityLabel(Text("Map"))
                                .accessibilityIdentifier("mapHeroExpand")
                                .tourTarget(tourTarget)
                        }
                        .padding(.trailing, 20)
                        .padding(.bottom, 10)
                    }
                    .offset(y: top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
        }
    }

    private func key(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 44, height: 44)
                .matteSurface(in: Circle())
                .mapShadow()
        }
        .buttonStyle(.pressable)
    }
}

/// The ground behind the list and the map over its first row; the bar is see-through while the map shows.
///
/// The map follows the list's own scroll offset (iOS 18+), read every frame, so it goes up exactly
/// with the content (feedback 2026-11-17: with the hero row's reported place it lagged or stood
/// still, and the cards slid under the map). On iOS 17 the hero row's movement is the fallback.
private struct MapHeroOverList<M: View>: ViewModifier {
    let map: (EdgeInsets) -> M
    var tourTarget: TourTarget? = nil
    let onExpand: () -> Void
    /// Pulling the list far down opens the full map (Nearby, #17), past the pull that refreshes.
    var pullToExpand = false
    /// The full map grows out of this map (iOS 18 zoom), when the screen shows it with the same namespace.
    var zoom: Namespace.ID? = nil
    /// Pulled past `MapHero.pullToExpand`: the map opens when the finger lets go (feedback on build 100:
    /// opening it in the middle of the pull, with the list still under the finger, felt slow and buggy).
    @State private var armed = false
    @State private var pulledOpen = false
    /// The finger is on the list (iOS 18 scroll phases) and whether this device reports phases at all.
    @State private var touching = false
    @State private var phaseSeen = false
    /// iOS 18+: the list's offset from its rest (negative = scrolled up).
    @State private var offset: CGFloat?
    /// iOS 17: the hero row's place now and when the screen opened; nil while it is out of the list.
    @State private var row: CGRect?
    @State private var restY: CGFloat?
    @State private var rowGone = false
    @State private var track = MapHeroTrack()
    /// This screen is the one on show (not covered by a pushed screen, not in another tab).
    @State private var onScreen = true
    /// False once a covered screen's map was let go (see `MapHero.releaseDelay`).
    @State private var keepsMap = true
    /// Hidden with its key (#510): no map is built, the list starts right under the bar.
    @AppStorage(MapAtTop.defaultsKey) private var shown = MapAtTop.defaultValue
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var moved: CGFloat? {
        if let y = track.globalY, let rest = track.restGlobalY { return y - rest }
        if let offset { return offset }
        guard let row, let restY else { return nil }
        return row.minY - restY
    }

    /// The map is fully out of sight: hidden, and the bar is solid again.
    ///
    /// With the list's own offset (iOS 18+) that offset decides alone. The hero row's rest is caught
    /// once, the first time it reports; caught while a screen slides or a sheet rises (Route from a
    /// live trip), every later place looked scrolled far up, and the row reports nothing while it is
    /// off screen: the map stayed hidden for good, only the "Maps" mark showed at the top
    /// (feedback on build 98: "the map disappears").
    private var gone: Bool {
        if let offset { return offset < -(MapHero.height + 120) }
        if track.restGlobalY != nil, track.globalY == nil { return true }
        if track.restGlobalY == nil, offset == nil, rowGone { return true }
        guard let moved else { return false }
        return moved < -(MapHero.height + 120)
    }

    private var scrolledAway: Bool {
        gone || (offset ?? moved ?? 0) < -MapHero.height * 0.6
    }

    private func openPulled() {
        guard !pulledOpen else { return }
        pulledOpen = true
        armed = false
        onExpand()
    }

    func body(content: Content) -> some View {
        content
            .environment(track)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .background(Color.ground.ignoresSafeArea())
            .modifier(ListOffset(offset: $offset))
            .onChange(of: offset) { _, now in
                // Without the map on top a pull only refreshes.
                guard pullToExpand, shown, let now else { return }
                if now > MapHero.pullToExpand {
                    if !armed {
                        armed = true
                        // No finger reported on the list (no scroll phases on this device, or none for this
                        // pull): open at the mark, as before build 102, rather than never.
                        if !phaseSeen || !touching { openPulled() }
                    }
                } else if now < MapHero.pullToExpand * 0.7, armed, !pulledOpen, touching {
                    armed = false   // pulled back before letting go: nothing opens
                }
                if now < 20 { pulledOpen = false }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now }
            .modifier(PullPhase(enabled: pullToExpand) { isTouching in
                phaseSeen = true
                touching = isTouching
                // Let go (or the list moves on by itself): an armed pull opens the map. The list bounces
                // back in the same moment; armed only drops while the finger is still on the list, so the
                // bounce can no longer disarm it first (build 102: the map did not open at all).
                if !isTouching, armed { openPulled() }
            })
            .overlay {
                // Kept while scrolled away (only hidden), so the map keeps where you moved it.
                if shown, let moved, keepsMap {
                    MapHeroLayer(moved: max(moved, -(MapHero.height + 400)),
                                 rowTop: track.globalY.map { max($0, -(MapHero.height + 1000)) },
                                 map: map, tourTarget: tourTarget, onExpand: onExpand,
                                 onHide: { withAnimation(MapHero.toggleAnimation(reduceMotion: reduceMotion)) { shown = false } })
                        .modifier(MapZoomSource(zoom: zoom))
                        .opacity(gone ? 0 : 1)
                        .allowsHitTesting(!gone)
                        .accessibilityHidden(gone)
                }
            }
            .coordinateSpace(name: MapHero.space)
            .onAppear { onScreen = true; keepsMap = true }
            .onDisappear { onScreen = false }
            .task(id: onScreen) {
                guard !onScreen else { return }
                try? await Task.sleep(for: MapHero.releaseDelay)
                if !Task.isCancelled, !onScreen { keepsMap = false }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, !onScreen { keepsMap = false }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                if !onScreen { keepsMap = false }
            }
            .onPreferenceChange(MapHeroFrameKey.self) { frame in
                guard let frame else {
                    // The row left the list: the map is gone with it.
                    if row != nil { rowGone = true }
                    return
                }
                rowGone = false
                if restY == nil { restY = frame.minY }
                row = frame
            }
            .onChange(of: shown) { _, _ in armed = false }
            // Over the map the bar is see-through; once the map has scrolled away or is hidden it is solid again.
            .toolbarBackground(scrolledAway || !shown ? .automatic : .hidden, for: .navigationBar)
    }
}

/// Reports whether the finger is on the list (iOS 18 scroll phases: tracking or interacting). iOS 17 has
/// no scroll phases and no list offset; there the pull does not open the map.
private struct PullPhase: ViewModifier {
    let enabled: Bool
    let touching: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled {
            content.onScrollPhaseChange { _, new in
                touching(new == .interacting || new == .tracking)
            }
        } else {
            content
        }
    }
}

/// The hero map as the source the full map zooms out of (iOS 18).
struct MapZoomSource: ViewModifier {
    let zoom: Namespace.ID?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let zoom {
            content.matchedTransitionSource(id: MapHero.zoomID, in: zoom)
        } else {
            content
        }
    }
}

/// The full map grows out of the hero map (iOS 18), instead of sliding up from the bottom.
struct MapZoomDestination: ViewModifier {
    let zoom: Namespace.ID?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let zoom {
            content.navigationTransition(.zoom(sourceID: MapHero.zoomID, in: zoom))
        } else {
            content
        }
    }
}

/// The list's scroll offset from its rest (0 at rest, negative scrolled up, positive pulled down), iOS 18+.
private struct ListOffset: ViewModifier {
    @Binding var offset: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            // Clamped just past where the map is fully gone (`MapHeroOverList.gone`, `MapHeroLayer`'s own
            // limit): further down the list the value no longer changes, so scrolling there no longer
            // redraws the map layer and the bar on every frame (Time Profiler, Nearby, 10.12.2026).
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                max(-(geo.contentOffset.y + geo.contentInsets.top), -(MapHero.height + 401))
            } action: { _, now in
                offset = now
            }
        } else {
            content
        }
    }
}

extension View {
    /// `inkList()` with a map at its top (see `MapHero`); its first section must be `MapHeroSpace()`.
    /// With `hero` false it is the plain `inkList()`. `tourTarget` marks the expand key for the guided tour (Nearby).
    @ViewBuilder
    func inkList<M: View>(hero: Bool, pullToExpand: Bool = false, zoom: Namespace.ID? = nil, tourTarget: TourTarget? = nil,
                          onExpand: @escaping () -> Void,
                          @ViewBuilder map: @escaping (EdgeInsets) -> M) -> some View {
        if hero {
            modifier(MapHeroOverList(map: map, tourTarget: tourTarget, onExpand: onExpand, pullToExpand: pullToExpand, zoom: zoom))
                .listSectionSpacing(MapHero.gap)
                .liveBarPadding()
        } else {
            inkList()
        }
    }
}

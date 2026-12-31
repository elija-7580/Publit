import SwiftUI
import MapKit

// The iPad layout (also iPad Split View at half width and the inner display of iPhone Duo): the map
// fills the screen and the content floats over it in a panel on the left, like Apple Maps on iPad.
// The views in the panel are the iPhone views; they tell the big map what to show (`wideMapScene`).

enum WideLayout {
    /// Wide enough for a panel next to a useful map. Below this (iPhone, Slide Over, the folded
    /// iPhone Duo, narrow Split View) the iPhone layout is used.
    static let minWidth: CGFloat = 680

    static func isWide(width: CGFloat, sizeClass: UserInterfaceSizeClass?) -> Bool {
        sizeClass == .regular && width >= minWidth
    }

    /// The panel: a phone-like column, a bit wider on the big screens. About 40 % in portrait,
    /// about a third in landscape, so the map always keeps the larger part.
    static func panelWidth(for width: CGFloat) -> CGFloat {
        min(max((width * 0.4).rounded(), 340), 420)
    }

    static let margin: CGFloat = 12
}

/// What the big map shows next to the panel.
enum WideMapScene {
    /// The live transit map: stations, lines and vehicles around you.
    case explore
    /// Several routes at once; the selected one strong, the others pale.
    case routes([Itinerary], selected: String?)
    /// One route with where it starts, changes and ends; `focus` is the step tapped in the panel (#221).
    case route(Itinerary, focus: Int? = nil)

    var key: String {
        switch self {
        case .explore: return "explore"
        case .routes(let its, let selected): return "routes|\(selected ?? "")|" + its.map(\.routeKey).joined(separator: ",")
        case .route(let it, let focus): return "route|\(it.routeKey)|\(focus.map(String.init) ?? "")"
        }
    }
}

/// The scenes asked for by the screens in the panel; the topmost one (the screen on top of the
/// panel's navigation stack) is shown. A screen leaves when it disappears (popped or covered).
@MainActor
@Observable
final class WideMapState {
    private struct Entry { let owner: String; var scene: WideMapScene }
    private var entries: [Entry] = []

    var scene: WideMapScene { entries.last?.scene ?? .explore }

    func show(_ scene: WideMapScene, for owner: String) {
        if let i = entries.firstIndex(where: { $0.owner == owner }) {
            entries[i].scene = scene
        } else {
            entries.append(Entry(owner: owner, scene: scene))
        }
    }

    func remove(_ owner: String) { entries.removeAll { $0.owner == owner } }
}

private struct WideMapSceneModifier: ViewModifier {
    let scene: WideMapScene
    @Environment(WideMapState.self) private var state: WideMapState?
    @State private var owner = UUID().uuidString

    func body(content: Content) -> some View {
        content
            .panelContent()
            .onAppear { state?.show(scene, for: owner) }
            .onDisappear { state?.remove(owner) }
            .onChange(of: scene.key) { _, _ in state?.show(scene, for: owner) }
    }
}

extension View {
    /// What the big map should show while this screen is on top of the panel (iPad layout only;
    /// on iPhone it does nothing).
    func wideMapScene(_ scene: WideMapScene) -> some View {
        modifier(WideMapSceneModifier(scene: scene))
    }
}

/// A tab in the iPad layout: the map over the whole screen, the tab's screens in a floating panel.
struct WideMapScreen<Panel: View>: View {
    @ViewBuilder var panel: Panel
    @State private var state = WideMapState()

    var body: some View {
        GeometryReader { geo in
            let width = WideLayout.panelWidth(for: geo.size.width)
            ZStack(alignment: .topLeading) {
                WideMapCanvas(leadingInset: width + WideLayout.margin * 2)
                    // Draw behind the status and tab bars (#120), but keep the sidebar's
                    // leading safe area. Otherwise MapKit places its interaction region
                    // across the right-hand actions of the panel on iPad rotation (#471).
                    .ignoresSafeArea(edges: .vertical)
                NavigationStack { panel.panelMargins() }
                    .liveTripBar()
                    // The panel is a phone-sized column: its screens lay out as on iPhone.
                    .environment(\.horizontalSizeClass, .compact)
                    // Only the panel's own edges count: no screen insets or margins from outside it
                    // (iPhone Duo's upright tab bar narrowed the list, #113; see PanelMargins.swift).
                    .panelSafeArea()
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    #if DEBUG
                    .background { if LayoutAudit.enabled { LayoutMarker(name: "panel") } }
                    #endif
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 18, y: 4)
                    .padding(WideLayout.margin)
            }
        }
        .environment(state)
    }
}

/// The big map behind the panel.
struct WideMapCanvas: View {
    let leadingInset: CGFloat
    @Environment(WideMapState.self) private var state

    var body: some View {
        let scene = state.scene
        ZStack {
            switch scene {
            case .explore:
                StationMapView(embedded: true, leadingInset: leadingInset)
                    .transition(.opacity)
            case .routes(let its, let selected):
                WideRoutesMap(itineraries: its, selectedId: selected ?? its.first?.routeKey, leadingInset: leadingInset)
                    .id(scene.key)
                    .transition(.opacity)
            case .route(let it, let focus):
                WideRoutesMap(itineraries: [it], selectedId: it.routeKey, leadingInset: leadingInset, focusedLeg: focus)
                    // The same map while steps are tapped: it moves to them instead of starting over.
                    .id("route|\(it.routeKey)")
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: scene.key)
    }
}

/// Routes on the big map, framed in the part the panel leaves free: the selected one in its line
/// colours with line badges, start, changes and destination; the others pale underneath.
struct WideRoutesMap: View {
    let itineraries: [Itinerary]
    let selectedId: String?
    let leadingInset: CGFloat
    /// The step tapped in the panel (one route only): framed, the other legs faded.
    var focusedLeg: Int? = nil

    private var selected: Itinerary? { itineraries.first { $0.routeKey == selectedId } ?? itineraries.first }

    /// The selected route drawn last, on top.
    private var ordered: [Itinerary] {
        itineraries.filter { $0.routeKey != selected?.routeKey } + itineraries.filter { $0.routeKey == selected?.routeKey }
    }

    /// All routes in view; around the selected one when they spread far apart.
    private var frame: MKMapRect? {
        let rects = itineraries.compactMap { RouteMap.frame($0, margin: 0.12) }
        guard var all = rects.first else { return nil }
        for r in rects.dropFirst() { all = all.union(r) }
        return all
    }

    /// The focused step with a margin, or all routes.
    private var camera: MapCameraPosition {
        if let focusedLeg, let it = selected,
           let rect = RouteMap.frame(RouteChangePoints.framePoints(it, leg: focusedLeg), margin: 0.25) {
            return .rect(rect)
        }
        return frame.map { MapCameraPosition.rect($0) } ?? .automatic
    }

    @Environment(LocationManager.self) private var location
    @State private var mapHeading = 0.0
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position) {
            ForEach(ordered, id: \.routeKey) { it in
                let isSelected = it.routeKey == selected?.routeKey
                ForEach(Array(it.legs.enumerated()), id: \.offset) { index, leg in
                    let faded = isSelected && focusedLeg != nil && focusedLeg != index
                    MapPolyline(coordinates: leg.overviewPath.map(\.clCoordinate))
                        .stroke(isSelected ? (leg.isTransit ? leg.lineStroke : Color.routeAhead).opacity(faded ? 0.3 : 1) : Color.gray.opacity(0.45),
                                style: .leg(leg.isTransit, width: isSelected ? (focusedLeg == index ? 8 : 6) : 4))
                }
            }
            if let it = selected {
                // Where you get on and off, named, with the line boarded there (#221).
                RouteChangeMarks(itinerary: it, focusedLeg: focusedLeg)
                if let first = it.legs.first {
                    Annotation("", coordinate: first.from.coordinate.clCoordinate, anchor: .center) { RouteMark(kind: .start) }
                }
                if let last = it.legs.last {
                    Annotation(ItineraryDetailView.placeName(last.to), coordinate: last.to.coordinate.clCoordinate, anchor: .center) {
                        RouteMark(kind: .destination)
                    }
                }
            }
            YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
        }
        .publitMapStyle()
        .mapControls { MapUserLocationButton(); MapCompass(); MapScaleView() }
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
        .onAppear { position = camera }
        .onChange(of: focusedLeg) { _, _ in withAnimation(.easeInOut(duration: 0.45)) { position = camera } }
        .compassWhileShown("wideRoutes")
        // Frame the routes beside the panel, not under it.
        .safeAreaPadding(.leading, leadingInset)
        .safeAreaPadding(.vertical, 16)
    }
}

/// Tickets and Saved in the iPad layout: the list on the left, what you open on the right.
struct WideSplitScreen<Sidebar: View>: View {
    @ViewBuilder var list: Sidebar
    let placeholder: String
    let symbol: String

    var body: some View {
        NavigationSplitView {
            list
                #if DEBUG
                .background { if LayoutAudit.enabled { LayoutMarker(name: "column") } }
                #endif
                .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 440)
        } detail: {
            EmptyState(title: placeholder, systemImage: symbol)
        }
        .navigationSplitViewStyle(.balanced)
        .liveTripBar()
    }
}

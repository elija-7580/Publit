import SwiftUI
import MapKit

// The three station views (Settings → Stations): platform map, departures by platform, change guide.

/// The map of a stop: the stop itself, its platforms as named pins when there are several, and you.
/// One view for both places it shows: the picture at the top of the stop page (`MapHero`, like Nearby,
/// a trip and a route; feedback 2026-12-06: "on Nearby the map flows in, on a stop it was a window
/// again") and the full map behind the expand key. A tapped platform (pin or chip) is framed close up.
struct StopMap: View {
    let name: String
    let coordinate: LatLon
    /// The station's platforms; empty for a single street stop or with the platform map off.
    let groups: [PlatformGroup]
    @Binding var selected: String?
    /// The map at the top of the page: movable, pins tappable, no controls.
    var preview = false
    @Environment(LocationManager.self) private var location
    @State private var camera: MapCameraPosition = .automatic
    @State private var mapHeading = 0.0

    var body: some View {
        Map(position: $camera) {
            if groups.count > 1 {
                ForEach(groups) { g in
                    Annotation("", coordinate: g.coordinate.clCoordinate, anchor: .center) {
                        Button { select(g) } label: {
                            PlatformPin(group: g, selected: selected == g.id)
                                // A small pin, a 44-pt touch area around it.
                                .padding(8).contentShape(Rectangle()).padding(-8)
                        }
                        .buttonStyle(.pressable(scale: 0.92))
                        .accessibilityAddTraits(selected == g.id ? .isSelected : [])
                    }
                }
            } else {
                Annotation(name, coordinate: coordinate.clCoordinate, anchor: .center) {
                    Circle().fill(Color.ink).frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .accessibilityHidden(true)
                }
            }
            YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
        }
        .publitMapStyle()
        .mapControls { MapUserLocationButton(); MapCompass() }
        .mapControlVisibility(preview ? .hidden : .automatic)
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
        .compassWhileShown(preview ? "stopMapPreview" : "stopMap")
        .onAppear { camera = framing }
        .onChange(of: selected) { _, _ in withAnimation { camera = framing } }
        .onChange(of: groups.map(\.id)) { _, _ in if selected == nil { camera = framing } }
        .accessibilityIdentifier("stopMap")
    }

    /// The tapped platform close up; else the stop and its platforms, at least ~400 m across.
    private var framing: MapCameraPosition {
        if let g = groups.first(where: { $0.id == selected }) {
            return .camera(MapCamera(centerCoordinate: g.coordinate.clCoordinate, distance: 250))
        }
        let points = [coordinate] + (groups.count > 1 ? groups.map(\.coordinate) : [])
        let far = points.map { coordinate.distance(to: $0) }.max() ?? 0
        let radius = max(200, far * 1.4)
        return .region(MKCoordinateRegion(center: coordinate.clCoordinate, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2))
    }

    private func select(_ g: PlatformGroup) {
        selected = selected == g.id ? nil : g.id
    }
}

/// One row of platform keys under the stop's map ("All · A · B · 1 · 2"), and the tapped platform's
/// lines and next stops. A tapped key also narrows the departures to that platform (wish #57, #348).
struct PlatformChipsSection: View {
    let groups: [PlatformGroup]
    @Binding var selected: String?

    /// The chosen platform, if it runs now; a remembered one that is not in the list means "All".
    private var current: PlatformGroup? { groups.first { $0.id == selected } }

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button { selected = nil } label: { Text("All") }
                        .buttonStyle(.chip(selected: current == nil))
                        .accessibilityAddTraits(current == nil ? AccessibilityTraits.isSelected : [])
                        .accessibilityIdentifier("platformChipAll")
                    ForEach(groups) { g in
                        Button { selected = selected == g.id ? nil : g.id } label: {
                            Text(verbatim: g.pinText)
                        }
                        .buttonStyle(.chip(selected: current?.id == g.id))
                        .accessibilityLabel(Text(verbatim: g.title))
                        .accessibilityAddTraits(current?.id == g.id ? AccessibilityTraits.isSelected : [])
                        .accessibilityIdentifier("platformChip")
                    }
                }
            }
            if let g = current {
                PlatformSummaryRow(group: g, selected: true)
            }
        } header: {
            Text("Platforms")
        }
    }
}

/// Where each platform of a station is, as a map in its own card: only where the stop page has no
/// map at the top (iPad, where the big map is beside the panel). Same map and keys as on the iPhone.
struct PlatformMapSection: View {
    let name: String
    let coordinate: LatLon
    let groups: [PlatformGroup]
    @Binding var selected: String?

    var body: some View {
        Section {
            StopMap(name: name, coordinate: coordinate, groups: groups, selected: $selected)
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
        }
        PlatformChipsSection(groups: groups, selected: $selected)
    }
}

/// A platform on the map: its name ("A", "3") in a dark key, the first line's colour as an edge.
private struct PlatformPin: View {
    let group: PlatformGroup
    let selected: Bool

    var body: some View {
        Text(verbatim: group.pinText)
            .font((selected ? Font.headline : .subheadline).weight(.bold))
            .foregroundStyle(Color.onInk)
            .padding(.horizontal, selected ? 10 : 7)
            .padding(.vertical, selected ? 6 : 4)
            .background(Color.ink, in: Capsule())
            .overlay(Capsule().strokeBorder(group.lines.first?.lineColor ?? .white, lineWidth: 3))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }
}

/// "Platform A · 17 18 · Next: Karlovy lázně → Národní divadlo".
struct PlatformSummaryRow: View {
    let group: PlatformGroup
    var selected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: group.title).font(.subheadline.weight(.bold))
                if selected { SignatureDot(size: 8) }
                Spacer(minLength: 0)
            }
            FlowLines(lines: group.lines)
            ForEach(Array(group.ways.enumerated()), id: \.offset) { _, way in
                Label {
                    Text(verbatim: L10n.f("Next: %@", way.joined(separator: " → ")))
                } icon: {
                    Image(systemName: "arrow.turn.down.right")
                }
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("platformSummary")
    }
}

/// The line badges of a platform, wrapping onto more rows when there are many.
private struct FlowLines: View {
    let lines: [StopTime]
    static let shown = 8

    var body: some View {
        HStack(spacing: 4) {
            ForEach(lines.prefix(Self.shown)) { LineBadge($0, compact: true) }
            if lines.count > Self.shown {
                Text(verbatim: "+\(lines.count - Self.shown)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }
}

/// The header row of a platform in "Departures by platform".
struct PlatformHeaderRow: View {
    let group: PlatformGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: group.title).font(.headline)
            ForEach(Array(group.ways.enumerated()), id: \.offset) { _, way in
                Text(verbatim: L10n.f("Next: %@", way.joined(separator: " → ")))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("platformHeader")
    }
}

/// During a live trip: the change from platform to platform on a small map, with stairs, lifts,
/// levels and exits on the way.
struct ChangeGuideCard: View {
    let guide: ChangeGuide
    @Environment(LocationManager.self) private var location
    @State private var camera: MapCameraPosition = .automatic
    @State private var mapHeading = 0.0

    init?(before legIndex: Int, in it: Itinerary) {
        guard let g = ChangeGuide(before: legIndex, in: it) else { return nil }
        guide = g
        _camera = State(initialValue: Self.framing(g))
    }

    /// The change itself: where you get off, where you board and the way between, close up.
    /// `.automatic` also took in your own position, so far from the station the map showed half the
    /// country (feedback 2026-11-17); your position is still on the map, one pan away.
    static func framing(_ g: ChangeGuide) -> MapCameraPosition {
        let points = ([g.arriving.to.coordinate, g.departing.from.coordinate] + g.path).filter(\.isValidCoordinate)
        guard let first = points.first else { return .automatic }
        let lats = points.map(\.lat), lons = points.map(\.lon)
        let minLat = lats.min() ?? first.lat, maxLat = lats.max() ?? first.lat
        let minLon = lons.min() ?? first.lon, maxLon = lons.max() ?? first.lon
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        // At least ~250 m across, with room around the two ends.
        let span = MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.8, 0.0025),
                                    longitudeDelta: max((maxLon - minLon) * 1.8, 0.0035))
        return .region(MKCoordinateRegion(center: center, span: span))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(guide.headline, systemImage: "figure.walk.motion")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                if guide.path.count > 1 {
                    MapPolyline(coordinates: guide.path.map(\.clCoordinate))
                        .stroke(Color.routeAhead, style: .leg(false, width: 5))
                }
                Annotation(L10n.t("Get off here"), coordinate: guide.arriving.to.coordinate.clCoordinate, anchor: .center) {
                    end(guide.arriving, track: guide.arriving.to.track)
                }
                Annotation(L10n.t("Board here"), coordinate: guide.departing.from.coordinate.clCoordinate, anchor: .center) {
                    end(guide.departing, track: guide.departing.from.track)
                }
                YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
            }
            .publitMapStyle()
            .mapControls { MapUserLocationButton(); MapCompass() }
            .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
            .compassWhileShown("changeGuide")
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
            summary
            ForEach(Array(guide.steps.enumerated()), id: \.offset) { _, m in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: m.symbol).font(.subheadline.weight(.semibold)).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.instruction(destination: guide.departing.from.name)).font(.subheadline)
                        if let note = m.exitNote { Text(note).font(.footnote.weight(.semibold)) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("changeGuide")
    }

    @ViewBuilder
    private var summary: some View {
        if guide.isSamePlatform {
            Label("Same platform", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.live)
        } else {
            HStack(spacing: 6) {
                Text(L10n.f("%@ walk", Fmt.duration(seconds: max(60, guide.walkSeconds))))
                Text(verbatim: "·").accessibilityHidden(true)
                if guide.isStepFree {
                    Label("Step-free", systemImage: "figure.roll")
                } else {
                    Label("With stairs", systemImage: "figure.stairs").foregroundStyle(Color.delay)
                }
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityElement(children: .combine)
        }
    }

    /// A platform on the change map: the line's badge with the platform underneath.
    private func end(_ leg: Leg, track: String?) -> some View {
        VStack(spacing: 2) {
            LineBadge(leg, compact: true)
            if let t = TransitLabels.clean(track) {
                Text(verbatim: t).font(.caption2.weight(.bold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    // Matte white with a hairline on the map, no material (docs/design §1.2).
                    .matteSurface(in: Capsule())
            }
        }
        .mapShadow()
    }
}

extension PlatformGroup {
    /// On the map and the platform buttons: the platform's name, or its first line where the feed
    /// names no platforms (not the first letters of the stop: "Ma", "Ma", "Ma" at Marienplatz).
    var pinText: String { label ?? lines.first?.lineName ?? String(name.prefix(3)) }
}

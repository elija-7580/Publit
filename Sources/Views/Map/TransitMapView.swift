import SwiftUI
import MapKit
import UIKit

/// A vehicle tapped on the map shows its line badge in the colours of its dot (`MapPalette`), so the sheet matches the map.
extension LiveVehicle: RouteStyled {
    var routeColor: String? { swatch.fill }
    var routeTextColor: String? { swatch.text }
    var routeShortName: String? { name }
    var displayName: String? { nil }
    /// The map's own route type, not only the mode (`LiveVehicle.swatch`): the badge is the colour of the dot.
    var paletteSwatch: MapPalette.Swatch { swatch }
}

/// Something tapped on the transit map.
enum MapSelection: Identifiable {
    case station(MapStation)
    case vehicle(LiveVehicle)
    case rentalStation(RentalsResponse.Station, provider: String)
    case rentalVehicle(RentalsResponse.Vehicle, provider: String)
    /// A hit of the map search (town, address, stop, place).
    case place(GeocodeMatch)
    /// A stop a notice changes (the "Notices" layer, `notices/effects`; UI rework step 9).
    case notice(NoticeEffect)

    var id: String {
        switch self {
        case .station(let s): return "s|\(s.id)"
        case .vehicle(let v): return "v|\(v.id)"
        case .rentalStation(let s, _): return "rs|\(s.id)"
        case .rentalVehicle(let v, _): return "rv|\(v.id)"
        case .place(let m): return "p|\(m.id)"
        case .notice(let e): return "n|\(e.id)"
        }
    }
}

/// Where the map should fly after a search; a new version moves it again (also to the same place).
struct MapFocus: Equatable {
    let version: Int
    let match: GeocodeMatch
    /// False for a place picked on the map itself: it is already in view, the map only marks it.
    var moves = true
}

/// Map content with a version number each: the map view only diffs what changed.
struct TransitMapContent {
    var stations: [MapStation] = []
    var stationsVersion = 0
    var shapes: [LineShape] = []
    var shapesVersion = 0
    /// Zoomed out (city view or trains only): lines drawn thin.
    var overview = false
    /// City view: train and metro stations as dots, the biggest named (see `MapHub`).
    var hubs: [MapHub] = []
    var hubsVersion = 0
    var vehicles: [LiveVehicle] = []
    var vehiclesVersion = 0
    var rentals: RentalsResponse = RentalsResponse()
    var rentalsVersion = 0
    /// The stops notices change (the "Notices" layer, `notices/effects`).
    var notices: [NoticeEffect] = []
    var noticesVersion = 0
}

/// MKMapView instead of SwiftUI's Map: hundreds of line pieces are drawn as one overlay per colour,
/// pins are reused, and moving vehicles only change their coordinate (no SwiftUI diffing per second).
struct TransitMapView: UIViewRepresentable {
    /// Where screenshot runs open the map: "lat,lon" in PUBLIT_MAP_CENTER and the width in PUBLIT_MAP_METERS.
    static var screenshotRegion: MKCoordinateRegion? {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["PUBLIT_MAP_CENTER"], let meters = env["PUBLIT_MAP_METERS"].flatMap(Double.init) else { return nil }
        let parts = raw.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: parts[0], longitude: parts[1]),
                                  latitudinalMeters: meters, longitudinalMeters: meters)
    }

    let content: TransitMapContent
    let initialCenter: LatLon?
    var look = MapLook()
    /// Search hit to show with a marker; nil removes the marker.
    var focus: MapFocus?
    /// Seconds a vehicle takes to glide to its next position (a little longer than the refresh tick).
    let glide: TimeInterval
    /// Vehicles as Publit's own pictures with the line name beside them, instead of line badges (#32).
    var vehicleIcons = false
    let onRegion: (MKCoordinateRegion) -> Void
    let onSelect: (MapSelection) -> Void
    /// A place picked on the map: a tapped Apple Maps point of interest (museum, shop, beach …)
    /// or a long press anywhere. Called again with `refined` true and a better name once the address is known.
    var onPick: ((_ place: GeocodeMatch, _ refined: Bool) -> Void)? = nil
    /// A tap on empty map (no pin, station or place): closes what is open.
    var onTapEmpty: (() -> Void)? = nil
    /// Raised by the "My location" control: the map follows you again.
    var recenter = 0
    /// "Find nearby" hits (all restaurants, pharmacies … in view), as coloured Apple Maps style markers.
    var places: [GeocodeMatch] = []
    var placesVersion = 0
    /// Which way the iPhone points (compass), for the arrow on your position.
    var heading: Double? = nil
    /// The compass goes into the map controls column (`MapCompassView`) instead of MapKit's own top
    /// corner, where it sat under the search bar and off the rounded screen corner (#335).
    var compassLink: MapCompassLink? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = compassLink == nil
        if let link = compassLink {
            // Handed over after this update pass: changing observed state while SwiftUI builds the view warns.
            Task { @MainActor in link.map = map }
        }
        map.showsScale = true
        map.isRotateEnabled = true
        context.coordinator.applyLook(look, to: map, animated: false)
        map.register(StationPinView.self, forAnnotationViewWithReuseIdentifier: StationPinView.reuseId)
        map.register(VehiclePinView.self, forAnnotationViewWithReuseIdentifier: VehiclePinView.reuseId)
        map.register(RentalPinView.self, forAnnotationViewWithReuseIdentifier: RentalPinView.reuseId)
        map.register(HubPinView.self, forAnnotationViewWithReuseIdentifier: HubPinView.reuseId)
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: SearchPin.reuseId)
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: PlacePin.reuseId)
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: NoticePin.reuseId)
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier)
        map.register(UserHeadingView.self, forAnnotationViewWithReuseIdentifier: UserHeadingView.reuseId)
        // Long press drops a pin anywhere ("I want to go there"), like in Apple Maps.
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.longPressed(_:)))
        press.minimumPressDuration = 0.5
        press.delegate = context.coordinator   // alongside MapKit's own gestures, which otherwise swallow it
        map.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        // Lifting the finger after a long press must not count as a tap on the empty map: that closed
        // the sheet of the pin just dropped (UI test F19). The tap waits until the press has failed.
        tap.require(toFail: press)
        map.addGestureRecognizer(tap)
        if let shot = Self.screenshotRegion {
            // Screenshot runs only (PUBLIT_MAP_CENTER / PUBLIT_MAP_METERS): a city zoomed out, without moving the simulator.
            map.setRegion(shot, animated: false)
        } else if let c = initialCenter {
            map.setRegion(MKCoordinateRegion(center: c.clCoordinate, latitudinalMeters: 1600, longitudinalMeters: 1600), animated: false)
        } else {
            map.setUserTrackingMode(.follow, animated: false)
        }
        // "My location" is a SwiftUI map control (white, round), next to the layers button: see `recenter`.
        context.coordinator.recentered = recenter
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply(content, to: map)
        context.coordinator.applyLook(look, to: map, animated: true)
        context.coordinator.applyVehicleIcons(vehicleIcons, to: map)
        context.coordinator.applyFocus(focus, to: map)
        context.coordinator.applyPlaces(places, version: placesVersion, to: map)
        context.coordinator.showHeading(on: map)
        if recenter != context.coordinator.recentered {
            context.coordinator.recentered = recenter
            map.setUserTrackingMode(.follow, animated: true)
        }
    }

    /// Apple's map configuration for a look. Public transport POIs stay off: the stations are our own pins.
    static func configuration(_ look: MapLook) -> MKMapConfiguration {
        let elevation: MKMapConfiguration.ElevationStyle = look.showsRealistic3D ? .realistic : .flat
        let poi: MKPointOfInterestFilter = look.showsPointsOfInterest ? MKPointOfInterestFilter(excluding: [.publicTransport]) : .excludingAll
        switch look.base {
        case .standard, .muted:
            let c = MKStandardMapConfiguration(elevationStyle: elevation, emphasisStyle: look.base == .muted ? .muted : .default)
            c.pointOfInterestFilter = poi
            c.showsTraffic = look.showsTraffic
            return c
        case .satellite:
            let c = MKHybridMapConfiguration(elevationStyle: elevation)
            c.pointOfInterestFilter = poi
            c.showsTraffic = look.showsTraffic
            return c
        case .imagery:
            return MKImageryMapConfiguration(elevationStyle: elevation)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: TransitMapView
        private var versions = (stations: -1, shapes: -1, vehicles: -1, rentals: -1, hubs: -1, notices: -1)
        /// When vehicle positions last reached the map; a long gap means jump, not glide (#368).
        private var lastVehicleUpdate: Date?
        private var stationPins: [String: StationPin] = [:]
        private var vehiclePins: [String: VehiclePin] = [:]
        private var rentalPins: [String: RentalPin] = [:]
        private var hubPins: [String: HubPin] = [:]
        private var overlays: [MKOverlay] = []
        private var reportedRegion = false
        private var appliedLook: MapLook?
        private var vehicleIcons = false
        /// The map's zoom on TransitGraph's map page scale (`MapPalette.webZoom`), in tenths: vehicle dots size by it.
        private var vehicleZoom = 15.0
        private var focusVersion = 0
        private var searchPin: SearchPin?
        private var placePins: [String: PlacePin] = [:]
        private var noticePins: [String: NoticePin] = [:]
        private var placesVersion = 0
        /// When something on the map was last selected: a tap that selects is not a tap on empty map.
        private var lastSelect = Date.distantPast
        /// When the last long press began. A short long press (about 0.5–0.8 s) also ends as a tap; that
        /// tap closed the sheet of the pin it had just dropped, so the pin flashed and was gone.
        private var lastLongPress = Date.distantPast
        var recentered = 0
        /// The map is moving (finger or animation): new lines and vehicle glides wait until it stops.
        /// Swapping every line overlay and animating hundreds of pins mid-gesture made panning stutter.
        /// A "will change" without its "did change" (MapKit skips it at times, e.g. while the map is laid
        /// out during the zoom transition) must not hold the lines back for good: it counts for a moment only.
        private var movingSince: Date?
        private var moving: Bool { movingSince.map { Date().timeIntervalSince($0) < 1.5 } ?? false }

        init(_ parent: TransitMapView) { self.parent = parent }

        /// Swaps the configuration only when the look changed (a new one makes MapKit reload its tiles).
        func applyLook(_ look: MapLook, to map: MKMapView, animated: Bool) {
            guard look != appliedLook else { return }
            let before = appliedLook
            appliedLook = look
            map.preferredConfiguration = TransitMapView.configuration(look)
            // Apple's points of interest can be tapped when they are shown; transit stays our own pins.
            map.selectableMapFeatures = look.showsPointsOfInterest ? [.pointsOfInterest] : []
            // Names and pins stay readable on aerial imagery: dark style there, like Apple Maps.
            map.overrideUserInterfaceStyle = look.base.isSatellite ? .dark : .unspecified
            // Switching 3D on tilts the map so it shows; off lays it flat again.
            if let before, before.showsRealistic3D != look.showsRealistic3D, animated {
                let camera = map.camera.copy() as! MKMapCamera
                camera.pitch = look.showsRealistic3D ? 55 : 0
                map.setCamera(camera, animated: true)
            }
        }

        /// Pictures or badges for the vehicles: the pins on the map are restyled at once.
        func applyVehicleIcons(_ on: Bool, to map: MKMapView) {
            guard on != vehicleIcons else { return }
            vehicleIcons = on
            for pin in vehiclePins.values {
                guard let view = map.view(for: pin) as? VehiclePinView else { continue }
                view.iconStyle = on
                view.zoom = vehicleZoom
                view.show(pin.vehicle, restyle: true)
            }
        }

        /// Flies to a new search hit and marks it; the hit sits in the upper part, above a half-open sheet.
        func applyFocus(_ focus: MapFocus?, to map: MKMapView) {
            guard let focus else {
                if let old = searchPin { map.removeAnnotation(old); searchPin = nil }
                return
            }
            guard focus.version != focusVersion else { return }
            focusVersion = focus.version
            let m = focus.match
            if let old = searchPin { map.removeAnnotation(old) }
            let pin = SearchPin(m)
            searchPin = pin
            map.addAnnotation(pin)
            guard focus.moves else { return }
            let meters = MapSearch.meters(m)
            let center = CLLocationCoordinate2D(latitude: m.lat - meters / 111_000 * 0.22, longitude: m.lon)
            guard CLLocationCoordinate2DIsValid(center) else { return }
            map.setUserTrackingMode(.none, animated: false)
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: meters, longitudinalMeters: meters), animated: true)
        }

        /// Replaces the "Find nearby" markers when a new set arrives.
        func applyPlaces(_ places: [GeocodeMatch], version: Int, to map: MKMapView) {
            guard version != placesVersion else { return }
            placesVersion = version
            diff(places.map { ($0.id, $0) }, into: &placePins, map: map, make: PlacePin.init, update: { _, _ in })
        }

        func apply(_ c: TransitMapContent, to map: MKMapView) {
            if versions.stations != c.stationsVersion {
                versions.stations = c.stationsVersion
                diff(c.stations.filter { $0.coordinate.isValidCoordinate }.map { ($0.id, $0) }, into: &stationPins, map: map, make: StationPin.init, update: { pin, station in
                    pin.station = station
                    pin.coordinate = station.coordinate.clCoordinate
                    if let view = map.view(for: pin) as? StationPinView { view.show(station) }
                })
            }
            if !moving, versions.shapes != c.shapesVersion {
                versions.shapes = c.shapesVersion
                setShapes(c.shapes, thin: c.overview, on: map)
            }
            if !moving, versions.hubs != c.hubsVersion {
                versions.hubs = c.hubsVersion
                diff(c.hubs.filter { $0.coordinate.isValidCoordinate }.map { ($0.id, $0) }, into: &hubPins, map: map, make: HubPin.init) { pin, hub in
                    let restyle = pin.hub != hub
                    pin.hub = hub
                    if restyle, let view = map.view(for: pin) as? HubPinView { view.show(hub) }
                }
            }
            if !moving, versions.vehicles != c.vehiclesVersion {
                versions.vehicles = c.vehiclesVersion
                let glide = parent.glide
                let now = Date()
                let sinceLast = lastVehicleUpdate.map { now.timeIntervalSince($0) }
                lastVehicleUpdate = now
                diff(c.vehicles.filter { $0.coordinate.isValidCoordinate }.map { ($0.id, $0) }, into: &vehiclePins, map: map, make: VehiclePin.init) { pin, v in
                    let changedLook = pin.vehicle.name != v.name || pin.vehicle.colorHex != v.colorHex || pin.vehicle.compact != v.compact || pin.vehicle.dotSize != v.dotSize
                    pin.vehicle = v
                    let target = v.coordinate.clCoordinate
                    if abs(pin.coordinate.latitude - target.latitude) > 1e-7 || abs(pin.coordinate.longitude - target.longitude) > 1e-7 {
                        // Back from the background or a pause: jump to the live position instead of racing there (#368).
                        if LiveMap.shouldGlide(from: LatLon(lat: pin.coordinate.latitude, lon: pin.coordinate.longitude), to: v.coordinate,
                                               glide: glide, sinceLastUpdate: sinceLast) {
                            UIView.animate(withDuration: glide, delay: 0, options: [.curveLinear, .allowUserInteraction, .beginFromCurrentState]) {
                                pin.coordinate = target
                            }
                        } else {
                            pin.coordinate = target
                        }
                    }
                    if let view = map.view(for: pin) as? VehiclePinView {
                        view.iconStyle = self.vehicleIcons
                        view.zoom = self.vehicleZoom
                        view.show(v, restyle: changedLook)
                    }
                }
            }
            if versions.notices != c.noticesVersion {
                versions.notices = c.noticesVersion
                diff(c.notices.filter { $0.coordinate.isValidCoordinate }.map { ($0.id, $0) }, into: &noticePins, map: map,
                     make: NoticePin.init, update: { _, _ in })
            }
            if versions.rentals != c.rentalsVersion {
                versions.rentals = c.rentalsVersion
                let r = c.rentals
                let items: [(String, RentalPin.Item)] =
                    r.stations.filter { $0.coordinate.isValidCoordinate && $0.isRenting != false }.map { ("s|\($0.providerGroupId)|\($0.id)", .station($0, provider: r.groupName($0.providerGroupId))) }
                    + r.vehicles.filter { $0.isAvailable && $0.coordinate.isValidCoordinate }.map { ("v|\($0.providerGroupId)|\($0.id)", .vehicle($0, provider: r.groupName($0.providerGroupId))) }
                diff(items, into: &rentalPins, map: map, make: RentalPin.init, update: { pin, item in
                    pin.update(item)
                    if let view = map.view(for: pin) as? RentalPinView { view.show(pin) }
                })
            }
        }

        /// Adds new pins, removes gone ones, updates the rest in place.
        private func diff<Value, Pin: MKAnnotation>(_ items: [(String, Value)], into pins: inout [String: Pin], map: MKMapView,
                                                     make: (Value) -> Pin, update: (Pin, Value) -> Void) {
            var keep = Set<String>()
            var added: [Pin] = []
            for (id, value) in items {
                keep.insert(id)
                if let pin = pins[id] { update(pin, value) } else {
                    let pin = make(value)
                    pins[id] = pin
                    added.append(pin)
                }
            }
            let gone = pins.filter { !keep.contains($0.key) }
            for k in gone.keys { pins[k] = nil }
            if !gone.isEmpty { map.removeAnnotations(Array(gone.values)) }
            if !added.isEmpty { map.addAnnotations(added) }
        }

        /// One overlay per colour and mode instead of one per piece of line.
        private func setShapes(_ shapes: [LineShape], thin: Bool, on map: MKMapView) {
            var groups: [String: (mode: String, color: String, lines: [MKPolyline])] = [:]
            var order: [String] = []
            for s in shapes {
                let key = "\(LiveMap.rank(s.mode))|\(s.colorHex)"
                let coords = s.points.filter(\.isValidCoordinate).map(\.clCoordinate)
                guard coords.count >= 2 else { continue }
                let line = MKPolyline(coordinates: coords, count: coords.count)
                if groups[key] == nil { order.append(key); groups[key] = (s.mode, s.colorHex, []) }
                groups[key]?.lines.append(line)
            }
            // Close in, every line on a hairline edge (casing, 1 pt each side), so lines stay apart from
            // the streets. All edges first, then the lines on top of them.
            let made: [(casing: LineOverlay, line: LineOverlay)] = order.compactMap { key in
                guard let g = groups[key] else { return nil }
                let casing = LineOverlay(g.lines)
                casing.colorHex = g.color
                casing.mode = g.mode
                casing.isCasing = true
                casing.isThin = thin
                let multi = LineOverlay(g.lines)
                multi.colorHex = g.color
                multi.mode = g.mode
                multi.isThin = thin
                return (casing, multi)
            }
            // Zoomed out a white edge round a 2 pt line drew every railway twice (feedback 2026-11-30).
            // Thin lines go without it.
            let fresh: [MKOverlay] = (thin ? [] : made.map(\.casing)) + made.map(\.line)
            map.removeOverlays(overlays)
            map.addOverlays(fresh, level: .aboveRoads)
            overlays = fresh
        }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            movingSince = Date()
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            movingSince = nil
            applyVehicleZoom(on: mapView)
            // What arrived while the map moved is drawn now.
            apply(parent.content, to: mapView)
            reportedRegion = true
            parent.onRegion(mapView.region)
            showHeading(on: mapView)
        }

        /// Vehicle dots grow and get their line numbers by zoom, as on TransitGraph's map page: when the zoom changed (to the
        /// tenth), every vehicle on the map is drawn again at the new size.
        private func applyVehicleZoom(on map: MKMapView) {
            let zoom = (MapPalette.webZoom(longitudeDelta: map.region.span.longitudeDelta, widthPoints: Double(map.bounds.width)) * 10).rounded() / 10
            guard zoom != vehicleZoom else { return }
            vehicleZoom = zoom
            for pin in vehiclePins.values {
                guard let view = map.view(for: pin) as? VehiclePinView else { continue }
                view.zoom = zoom
                view.show(pin.vehicle, restyle: false)
            }
        }

        /// Turning the map turns the arrow back, so it keeps pointing the real way.
        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            showHeading(on: mapView)
        }

        /// Your position: the arrow the way you hold the iPhone, against the map's own rotation.
        func showHeading(on map: MKMapView) {
            (map.view(for: map.userLocation) as? UserHeadingView)?.show(heading: parent.heading, mapHeading: map.camera.heading)
        }

        /// The first region also when MapKit sends no region change for the start position
        /// (then nothing loaded until the map was moved).
        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard !reportedRegion, mapView.bounds.width > 0 else { return }
            reportedRegion = true
            applyVehicleZoom(on: mapView)
            parent.onRegion(mapView.region)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? LineOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKMultiPolylineRenderer(multiPolyline: line)
            // Near-black lines are lifted on dark maps (satellite maps are dark too), pale ones darkened on light maps;
            // the zoomed-out rail blue and tram grey get their night shades (`LiveMap.strokeHex`).
            let dark = mapView.traitCollection.userInterfaceStyle == .dark
            let tier: LiveMap.Tier = line.isThin ? .city : .detail
            if line.isCasing {
                r.strokeColor = dark ? UIColor(white: 0.08, alpha: 0.85) : UIColor(white: 1, alpha: 0.9)
                r.lineWidth = CGFloat(LiveMap.casingWidth(line.mode, tier: tier) ?? 0)
            } else {
                r.strokeColor = UIColor(hex: LiveMap.strokeHex(line.colorHex, dark: dark))
                r.lineWidth = CGFloat(LiveMap.lineWidth(line.mode, tier: tier))
                r.alpha = CGFloat(LiveMap.lineAlpha(line.colorHex, tier: tier, mode: line.mode))
            }
            r.lineCap = .round
            r.lineJoin = .round
            return r
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            switch annotation {
            case let you as MKUserLocation:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: UserHeadingView.reuseId, for: you) as! UserHeadingView
                v.show(heading: parent.heading, mapHeading: mapView.camera.heading)
                return v
            case let pin as StationPin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: StationPinView.reuseId, for: pin) as! StationPinView
                v.show(pin.station)
                return v
            case let pin as VehiclePin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: VehiclePinView.reuseId, for: pin) as! VehiclePinView
                v.iconStyle = vehicleIcons
                v.zoom = vehicleZoom
                v.show(pin.vehicle, restyle: true)
                return v
            case let pin as RentalPin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: RentalPinView.reuseId, for: pin) as! RentalPinView
                v.show(pin)
                return v
            case let pin as HubPin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: HubPinView.reuseId, for: pin) as! HubPinView
                v.show(pin.hub)
                return v
            case let pin as PlacePin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: PlacePin.reuseId, for: pin) as! MKMarkerAnnotationView
                let category = PlaceCategory.of(pin.match.category)
                v.markerTintColor = category.map { UIColor(hex: $0.colorHex) } ?? UIColor(Color.ink)
                v.glyphTintColor = .white
                v.glyphImage = UIImage(systemName: category?.symbol ?? "mappin")
                v.titleVisibility = .adaptive
                v.subtitleVisibility = .hidden
                v.displayPriority = .defaultHigh
                v.zPriority = .init(rawValue: 600)
                v.collisionMode = .circle
                v.accessibilityLabel = pin.match.name
                return v
            case let pin as NoticePin:
                // A stop a notice changes: a warning marker in the delay colour, above the station pins, as the map page's pin.
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: NoticePin.reuseId, for: pin) as! MKMarkerAnnotationView
                v.markerTintColor = UIColor(Color.delay)
                v.glyphTintColor = .white
                v.glyphImage = UIImage(systemName: "exclamationmark.triangle.fill")
                v.titleVisibility = .hidden
                v.subtitleVisibility = .hidden
                v.displayPriority = .defaultHigh
                v.zPriority = .init(rawValue: 500)
                v.collisionMode = .circle
                v.accessibilityLabel = pin.effect.stopName.isEmpty ? pin.effect.note.title : "\(pin.effect.stopName), \(pin.effect.note.title)"
                return v
            case let pin as SearchPin:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: SearchPin.reuseId, for: pin) as! MKMarkerAnnotationView
                // Its category's colour like in Apple Maps; ink otherwise, not the yellow dot (that one only means "you" and "live").
                let category = PlaceCategory.of(pin.match.category)
                v.markerTintColor = category.map { UIColor(hex: $0.colorHex) } ?? UIColor(Color.ink)
                v.glyphTintColor = category == nil ? UIColor(Color.onInk) : .white
                v.glyphImage = UIImage(systemName: pin.glyph)
                v.titleVisibility = .visible
                v.displayPriority = .required
                v.zPriority = .max
                v.collisionMode = .none
                v.accessibilityLabel = pin.match.name
                return v
            case let cluster as MKClusterAnnotation:
                let v = mapView.dequeueReusableAnnotationView(withIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier,
                                                              for: cluster) as! MKMarkerAnnotationView
                v.markerTintColor = RentalPinView.tint
                v.glyphText = "\(cluster.memberAnnotations.count)"
                v.displayPriority = .defaultLow
                return v
            default:
                return nil
            }
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            lastSelect = Date()
            defer { mapView.deselectAnnotation(annotation, animated: false) }
            switch annotation {
            case let feature as MKMapFeatureAnnotation: pick(feature)
            case let pin as StationPin: parent.onSelect(.station(pin.station))
            case let pin as VehiclePin: parent.onSelect(.vehicle(pin.vehicle))
            case let pin as SearchPin: parent.onSelect(.place(pin.match))
            case let pin as PlacePin: parent.onSelect(.place(pin.match))
            case let pin as NoticePin: parent.onSelect(.notice(pin.effect))
            case let pin as HubPin:
                // A station on the city view: zoom in to it, where its pin and departures are.
                mapView.setRegion(MKCoordinateRegion(center: pin.coordinate, latitudinalMeters: 2500, longitudinalMeters: 2500), animated: true)
            case let pin as RentalPin:
                switch pin.item {
                case .station(let s, let p): parent.onSelect(.rentalStation(s, provider: p))
                case .vehicle(let v, let p): parent.onSelect(.rentalVehicle(v, provider: p))
                }
            case let cluster as MKClusterAnnotation:
                let r = MKCoordinateRegion(center: cluster.coordinate, span: MKCoordinateSpan(
                    latitudeDelta: mapView.region.span.latitudeDelta / 3, longitudeDelta: mapView.region.span.longitudeDelta / 3))
                mapView.setRegion(r, animated: true)
            default: break
            }
        }

        // MARK: Picking places on the map

        private let geocoder = CLGeocoder()

        /// A tapped point of interest: shown at once under its map label, then with address and category.
        private func pick(_ feature: MKMapFeatureAnnotation) {
            let point = LatLon(lat: feature.coordinate.latitude, lon: feature.coordinate.longitude)
            guard point.isValidCoordinate else { return }
            let label: String? = (feature as MKAnnotation).title ?? nil
            let name = label.flatMap { $0.isEmpty ? nil : $0 } ?? L10n.t("Dropped pin")
            parent.onPick?(.picked(name: name, at: point), false)
            MKMapItemRequest(mapFeatureAnnotation: feature).getMapItem { [weak self] item, _ in
                guard let self, let item else { return }
                DispatchQueue.main.async {
                    self.parent.onPick?(Self.match(item, name: item.name ?? name, at: point), true)
                }
            }
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, parent.onTapEmpty != nil,
                  Date().timeIntervalSince(lastLongPress) > 1.5 else { return }
            // MapKit selects a tapped place a moment after the tap; wait for it before calling the map empty.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, Date().timeIntervalSince(self.lastSelect) > 0.6 else { return }
                self.parent.onTapEmpty?()
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard g is UITapGestureRecognizer else { return true }
            var v: UIView? = touch.view
            while let view = v {
                if view is MKAnnotationView || view is UIControl { return false }
                v = view.superview
            }
            return true
        }

        @objc func longPressed(_ gesture: UILongPressGestureRecognizer) {
            // Lifting the finger is still part of the press, not an empty-map tap.
            if gesture.state == .ended || gesture.state == .cancelled { lastSelect = Date() }
            guard gesture.state == .began, let map = gesture.view as? MKMapView else { return }
            lastLongPress = Date()
            let c = map.convert(gesture.location(in: map), toCoordinateFrom: map)
            let point = LatLon(lat: c.latitude, lon: c.longitude)
            guard point.isValidCoordinate else { return }
            lastSelect = Date()   // not an empty-map tap that closes the sheet again
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onPick?(.picked(name: L10n.t("Dropped pin"), at: point), false)
            geocoder.cancelGeocode()
            geocoder.reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)) { [weak self] marks, _ in
                guard let self, let mark = marks?.first else { return }
                let name = [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
                let match = GeocodeMatch.picked(name: name.isEmpty ? (mark.name ?? L10n.t("Dropped pin")) : name, at: point,
                                                locality: mark.locality, country: mark.isoCountryCode)
                DispatchQueue.main.async { self.parent.onPick?(match, true) }
            }
        }

        /// Apple's place in the same shape as a search hit; the position stays the tapped one, so the ID does not change.
        static func match(_ item: MKMapItem, name: String, at point: LatLon) -> GeocodeMatch {
            let mark = item.placemark
            return .picked(name: name, at: point, street: mark.thoroughfare, houseNumber: mark.subThoroughfare,
                           locality: mark.locality, country: mark.isoCountryCode,
                           category: item.pointOfInterestCategory.map(MapPick.category))
        }
    }
}

/// Apple's point-of-interest categories as short words for the place sheet ("museum", "beach").
enum MapPick {
    static func category(_ c: MKPointOfInterestCategory) -> String {
        var raw = c.rawValue
        if raw.hasPrefix("MKPOICategory") { raw.removeFirst("MKPOICategory".count) }
        return raw.lowercased()
    }
}

// MARK: - Annotations and overlays

final class LineOverlay: MKMultiPolyline {
    var colorHex = "4D4D59"
    var mode = "BUS"
    /// The light edge drawn under the line.
    var isCasing = false
    /// Zoomed out over a region: a hairline, so the dots of the trains lead.
    var isThin = false

    /// Close in (rules in `LiveMap.lineWidth`): 4 pt trains and metros, 3 trams, 2.5 buses.
    static func width(_ mode: String) -> CGFloat { CGFloat(LiveMap.lineWidth(mode, tier: .detail)) }

    /// Zoomed out, as on Apple's transit view: trains and metros 2.25 pt, trams 1.25, buses 1.
    static func thinWidth(_ mode: String) -> CGFloat { CGFloat(LiveMap.lineWidth(mode, tier: .city)) }
}

final class StationPin: NSObject, MKAnnotation {
    var station: MapStation
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { station.name }
    init(_ s: MapStation) { station = s; coordinate = s.coordinate.clCoordinate }
}

final class VehiclePin: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var vehicle: LiveVehicle
    var title: String? { vehicle.name }
    init(_ v: LiveVehicle) { vehicle = v; coordinate = v.coordinate.clCoordinate }
}

/// The place found by the map search.
final class SearchPin: NSObject, MKAnnotation {
    static let reuseId = "search"
    let match: GeocodeMatch
    let coordinate: CLLocationCoordinate2D
    var title: String? { match.name }
    var glyph: String {
        if let c = PlaceCategory.of(match.category) { return c.symbol }
        switch match.type {
        case "STOP": return "tram.fill"
        case "ADDRESS": return "house.fill"
        default: return MapSearch.meters(match) >= 2500 ? "building.2.fill" : "mappin"
        }
    }
    init(_ m: GeocodeMatch) { match = m; coordinate = CLLocationCoordinate2D(latitude: m.lat, longitude: m.lon) }
}

/// One hit of "Find nearby".
final class PlacePin: NSObject, MKAnnotation {
    static let reuseId = "place"
    let match: GeocodeMatch
    let coordinate: CLLocationCoordinate2D
    var title: String? { match.name }
    init(_ m: GeocodeMatch) { match = m; coordinate = CLLocationCoordinate2D(latitude: m.lat, longitude: m.lon) }
}

/// A stop a notice changes, on the "Notices" layer.
final class NoticePin: NSObject, MKAnnotation {
    static let reuseId = "notice"
    let effect: NoticeEffect
    let coordinate: CLLocationCoordinate2D
    var title: String? { effect.stopName.isEmpty ? nil : effect.stopName }
    init(_ e: NoticeEffect) { effect = e; coordinate = e.coordinate.clCoordinate }
}

final class RentalPin: NSObject, MKAnnotation {
    enum Item {
        case station(RentalsResponse.Station, provider: String)
        case vehicle(RentalsResponse.Vehicle, provider: String)
    }
    var item: Item
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String? {
        switch item {
        case .station(let s, _): return s.name
        case .vehicle(_, let p): return p
        }
    }
    func update(_ item: Item) {
        self.item = item
        switch item {
        case .station(let s, _): coordinate = s.coordinate.clCoordinate
        case .vehicle(let v, _): coordinate = v.coordinate.clCoordinate
        }
    }

    init(_ item: Item) {
        self.item = item
        switch item {
        case .station(let s, _): coordinate = s.coordinate.clCoordinate
        case .vehicle(let v, _): coordinate = v.coordinate.clCoordinate
        }
    }
}

extension UIColor {
    convenience init(hex: String) {
        let rgb = LineColors.RGB(hex: hex) ?? LineColors.RGB(hex: "4D4D59")!
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}

/// A stop's symbols, as TransitGraph's map page draws its stops (`stations-circle`, 09.12.2026): one rounded square per
/// kind of transport in that kind's colour (`MapPalette.stopFamilies`), Publit's SF Symbol in white on it, several side
/// by side (train first), an airport always a plane. Major stations also show their name. The label is part of the
/// view's frame, so MapKit hides overlapping names instead of drawing them on top of each other.
final class StationPinView: MKAnnotationView {
    static let reuseId = "station"
    private static var cache: [String: UIImage] = [:]
    private let iconView = UIImageView()
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        collisionMode = .circle
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        isAccessibilityElement = true
        accessibilityTraits = .button
        label.textColor = .label
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.layer.shadowRadius = 2
        label.layer.shadowOpacity = 1
        label.layer.shadowOffset = .zero
        addSubview(iconView)
        addSubview(label)
        updateColors()
        // Layer colours do not follow dark mode by themselves (satellite maps switch to dark).
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: StationPinView, _: UITraitCollection) in view.updateColors() }
    }

    private func updateColors() {
        label.layer.shadowColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        // The symbols have a night version (#335): redrawn when the map turns dark or light.
        if let station = (annotation as? StationPin)?.station { show(station) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ s: MapStation) {
        let size: CGFloat = s.isMajor ? 24 : (s.isPole ? 16 : 18)
        image = nil
        let icon = Self.icon(families: s.stopFamilies, size: size, dark: traitCollection.userInterfaceStyle == .dark)
        iconView.image = icon
        let iconWidth = icon.size.width
        displayPriority = s.isMajor ? .defaultHigh : .defaultLow
        zPriority = s.isMajor ? .init(rawValue: 400) : .init(rawValue: 300)
        accessibilityLabel = s.name
        if s.isMajor || s.isPole {
            label.isHidden = false
            label.text = MapStation.shortName(s.name)
            let text = label.sizeThatFits(CGSize(width: 130, height: 20))
            let w = max(iconWidth, min(130, ceil(text.width)))
            let h = max(44, size + 4 + ceil(text.height))
            frame.size = CGSize(width: w, height: h)
            iconView.frame = CGRect(x: (w - iconWidth) / 2, y: 0, width: iconWidth, height: size)
            label.frame = CGRect(x: 0, y: size + 4, width: w, height: ceil(text.height))
            // Keep the symbols (not the whole block) on the coordinate.
            centerOffset = CGPoint(x: 0, y: h / 2 - size / 2)
            collisionMode = .rectangle
        } else {
            label.isHidden = true
            label.text = nil
            let w = max(44, iconWidth)
            frame.size = CGSize(width: w, height: 44)
            iconView.frame = CGRect(x: (w - iconWidth) / 2, y: (44 - size) / 2, width: iconWidth, height: size)
            centerOffset = .zero
            collisionMode = .circle
        }
    }

    /// The symbols of a stop, side by side and touching, each `size` points square. On a dark map each colour is lifted
    /// until it stands off the map (`LiveMap.liftedHex`) and the white rim is a little stronger, with a dark edge outside
    /// it: dark symbols were hard to make out at night (#335).
    static func icon(families: [MapPalette.StopFamily], size: CGFloat, dark: Bool = false) -> UIImage {
        let families = families.isEmpty ? [MapPalette.StopFamily.bus] : families
        let key = "\(families.map(\.rawValue).joined(separator: "+"))|\(size)|\(dark)"
        if let hit = cache[key] { return hit }
        let width = size * CGFloat(families.count)
        let img = UIGraphicsImageRenderer(size: CGSize(width: width, height: size)).image { _ in
            for (i, family) in families.enumerated() {
                let rect = CGRect(x: CGFloat(i) * size, y: 0, width: size, height: size)
                if dark {
                    UIColor(white: 0, alpha: 0.6).setFill()
                    UIBezierPath(roundedRect: rect, cornerRadius: size * 0.32).fill()
                }
                // A rounded square with the kind's symbol, in the kind's colour.
                let shape = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: size * 0.3)
                UIColor(hex: LiveMap.liftedHex(family.swatch.fill, dark: dark)).setFill()
                shape.fill()
                UIColor.white.setStroke()
                shape.lineWidth = dark ? 1.75 : 1.5
                shape.stroke()
                let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.48, weight: .bold)
                if let sym = (family == .funicular ? UIImage(named: "funicular", in: nil, with: cfg) : UIImage(systemName: family.symbol, withConfiguration: cfg))?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    sym.draw(in: CGRect(x: rect.minX + (size - sym.size.width) / 2, y: (size - sym.size.height) / 2,
                                        width: sym.size.width, height: sym.size.height))
                }
            }
        }
        cache[key] = img
        return img
    }
}

/// A bike or scooter dock as TransitGraph's map page draws it (`mobility-dot`, `mobility-dot-count`, 09.12.2026): a dot
/// of radius 9 in the Bicycle colour (the Scooter colour for a scooter dock), a white 2-point edge, the available count
/// inside. A free bike or scooter: its symbol on a square in the same colours, the provider beside it. The tap area is
/// 44 points or more.
final class RentalPinView: MKAnnotationView {
    static let reuseId = "rental"
    /// The colour of a cluster of docks: the map's bike dock colour.
    static var tint: UIColor { UIColor(hex: MapPalette.dock(nil).fill) }
    private let iconView = UIImageView()
    private let count = UILabel()
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        clusteringIdentifier = "rental"
        displayPriority = .defaultHigh
        collisionMode = .rectangle
        isAccessibilityElement = true
        accessibilityTraits = .button
        iconView.contentMode = .center
        iconView.layer.borderColor = UIColor.white.cgColor
        iconView.layer.borderWidth = CGFloat(MapPalette.strokeWidth)
        count.font = .systemFont(ofSize: CGFloat(MapPalette.dockCountSize), weight: .bold)
        count.textAlignment = .center
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .label
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.9)
        label.layer.cornerRadius = 4
        label.layer.masksToBounds = true
        addSubview(iconView); addSubview(count); addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ pin: RentalPin) {
        image = nil
        switch pin.item {
        case .station(let s, let provider):
            let form = s.formFactors?.first
            let kind = RentalKind(form)
            let swatch = MapPalette.dock(form)
            clusteringIdentifier = "rental-station"
            // MapLibre draws the edge outside the radius, UIKit's border inside the frame: the frame takes both.
            let outer = CGFloat(MapPalette.dockRadius + MapPalette.strokeWidth)
            frame.size = CGSize(width: 44, height: 44)
            centerOffset = .zero
            iconView.image = nil
            iconView.frame = CGRect(x: 22 - outer, y: 22 - outer, width: 2 * outer, height: 2 * outer)
            iconView.layer.cornerRadius = outer
            iconView.backgroundColor = UIColor(hex: swatch.fill).withAlphaComponent(CGFloat(MapPalette.dotOpacity))
            count.isHidden = false
            count.text = s.numVehiclesAvailable.map { String($0) } ?? ""
            count.textColor = UIColor(hex: swatch.text)
            count.frame = iconView.frame.insetBy(dx: -4, dy: 0)
            label.isHidden = true
            label.text = nil
            accessibilityLabel = [s.name, provider, kind.title, s.numVehiclesAvailable.map { L10n.f("Available now: %lld", $0) }]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        case .vehicle(let v, let provider):
            let kind = RentalKind(v.formFactor)
            let swatch = MapPalette.freeVehicle(v.formFactor)
            clusteringIdentifier = "rental-\(kind.rawValue)"
            count.isHidden = true
            count.text = nil
            iconView.image = UIImage(systemName: kind.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))?
                .withTintColor(UIColor(hex: swatch.text), renderingMode: .alwaysOriginal)
            iconView.backgroundColor = UIColor(hex: swatch.fill)
            iconView.layer.cornerRadius = 16
            label.isHidden = false
            label.text = provider.isEmpty ? kind.title : provider
            let w = max(64, min(140, label.intrinsicContentSize.width + 10))
            frame.size = CGSize(width: w, height: 54)
            iconView.frame = CGRect(x: (w - 32) / 2, y: 0, width: 32, height: 32)
            label.frame = CGRect(x: 0, y: 35, width: w, height: 19)
            centerOffset = CGPoint(x: 0, y: 11)
            accessibilityLabel = [provider, kind.title, L10n.t("Available now")].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        accessibilityHint = L10n.t("Show rental details")
    }
}

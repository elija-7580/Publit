import CoreLocation
import Observation

@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    /// Every fix (about every 50 m). Read it in tasks and actions, not in a view body:
    /// a body that reads it is redrawn on every fix.
    private(set) var location: CLLocation?
    /// Changes once, when the first fix arrives. Safe to read in a view body.
    private(set) var hasFix = false
    /// Where the first fix was, for what only depends on the country. Set with `hasFix`, so it is safe in a view body, too.
    private(set) var firstCoordinate: LatLon?
    private(set) var status: CLAuthorizationStatus
    /// Where the top of the phone points (degrees from north), while the trip guide asks for it.
    /// Read it only in small views: it changes often.
    private(set) var heading: Double?

    private let manager: CLLocationManager

    override init() {
        let m = CLLocationManager()
        manager = m
        status = m.authorizationStatus
        super.init()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyHundredMeters
        m.distanceFilter = 50
        useRecentFix(m.location)
    }

    /// The system's last fix, when it is recent and good enough: routes and departures can start
    /// right away instead of waiting a few seconds for GPS.
    private func useRecentFix(_ fix: CLLocation?) {
        guard location == nil, let fix, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 1000,
              Date().timeIntervalSince(fix.timestamp) < 5 * 60 else { return }
        location = fix
        noteFirstFix()
    }

    private func noteFirstFix() {
        guard !hasFix else { return }
        firstCoordinate = coordinate
        hasFix = true
    }

    var coordinate: LatLon? {
        location.map { LatLon(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) }
    }

    /// The location now: the last fix if it is recent, otherwise the next one (waits up to `wait`
    /// seconds, then takes what there is). After the app was in the background the last fix can be
    /// hours old and far away.
    func freshCoordinate(maxAge: TimeInterval = 60, wait: TimeInterval = 6) async -> LatLon? {
        guard !isDenied else { return coordinate }
        if status != .notDetermined { manager.startUpdatingLocation() }
        let start = Date()
        while Date().timeIntervalSince(start) < wait {
            if let l = location, Date().timeIntervalSince(l.timestamp) < maxAge { break }
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { break }
        }
        return coordinate
    }

    var isDenied: Bool { status == .denied || status == .restricted }

    func start() {
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if !isDenied {
            useRecentFix(manager.location)
            manager.startUpdatingLocation()
        }
    }

    /// Walking directions need a fix every few metres; elsewhere every 50 m is plenty.
    func setPrecise(_ precise: Bool) {
        manager.desiredAccuracy = precise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        manager.distanceFilter = precise ? 5 : 50
    }

    /// Screens that want the compass right now ("guide", "nearby"). One screen turning it off
    /// does not take it from another that opened over or under it.
    @ObservationIgnored private var headingUsers: Set<String> = []

    /// The compass, for "which way now" in the trip guide and the direction you face on the
    /// Nearby map (the map draws it as a beam on your position). Off elsewhere (it costs battery).
    func setHeading(_ on: Bool, for user: String = "guide") {
        if on { headingUsers.insert(user) } else { headingUsers.remove(user) }
        if !headingUsers.isEmpty, CLLocationManager.headingAvailable() {
            manager.headingFilter = 8
            manager.startUpdatingHeading()
        } else {
            manager.stopUpdatingHeading()
            if heading != nil { heading = nil }
        }
    }

    /// Metres of uncertainty of the last fix (large when unknown).
    var accuracy: Double { location.map { $0.horizontalAccuracy >= 0 ? $0.horizontalAccuracy : 1000 } ?? 1000 }

    /// Each fix, for the get-off alert on board (set once by the app).
    @ObservationIgnored var onFix: (@MainActor (CLLocation) -> Void)?

    /// On board a started trip with a location-based get-off alert: fixes keep coming with the screen
    /// locked (the blue indicator shows it), every 25 m. Off again at the end of the ride.
    @ObservationIgnored private(set) var tripTracking = false

    func setTripTracking(_ on: Bool) {
        // Switching off always goes through: with the permission taken away meanwhile, background
        // updates must not stay requested.
        guard on != tripTracking, !(on && isDenied) else { return }
        tripTracking = on
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
        manager.pausesLocationUpdatesAutomatically = !on
        if on {
            manager.activityType = .otherNavigation
            if manager.distanceFilter > 25 { manager.distanceFilter = 25 }
            if manager.desiredAccuracy > kCLLocationAccuracyNearestTenMeters { manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters }
            manager.startUpdatingLocation()
        } else {
            manager.activityType = .other
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 50
        }
    }

    /// In the background nothing shows the location: GPS off until the app is open again.
    /// Except on board with the location-based get-off alert (`setTripTracking`).
    func pause() {
        manager.stopUpdatingHeading()
        guard !tripTracking else { return }
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.location = last
            self.noteFirstFix()
            self.onFix?(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        // A negative accuracy means the compass is not usable (interference, needs calibrating).
        let value: Double? = newHeading.headingAccuracy < 0 ? nil
            : (newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading)
        Task { @MainActor in
            if self.heading != value { self.heading = value }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.status = s
            if s == .authorizedWhenInUse || s == .authorizedAlways {
                self.useRecentFix(self.manager.location)
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension LatLon {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

extension EncodedPolyline {
    var clCoordinates: [CLLocationCoordinate2D] { mapPoints.map(\.clCoordinate) }
}

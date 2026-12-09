import Foundation

extension LatLon {
    /// Great-circle distance in metres (haversine). Accurate to well under 1 % at city scale.
    func distance(to other: LatLon) -> Double {
        let r = 6_371_000.0
        let p1 = lat * .pi / 180, p2 = other.lat * .pi / 180
        let dp = (other.lat - lat) * .pi / 180, dl = (other.lon - lon) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        let bounded = max(0, min(1, a))
        return 2 * r * atan2(sqrt(bounded), sqrt(1 - bounded))
    }
}

/// Small-scale path maths for walking directions and positions along a line (metres, flat earth
/// around each point: accurate enough within a city).
enum PathGeometry {
    static func length(_ path: [LatLon]) -> Double {
        zip(path, path.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// The closest point of `path` to `p`: how far along the path it is and how far `p` is from it.
    static func locate(_ p: LatLon, on path: [LatLon]) -> (along: Double, offset: Double)? {
        guard let first = path.first else { return nil }
        guard path.count > 1 else { return (0, p.distance(to: first)) }
        let kx = 111_320 * cos(p.lat * .pi / 180), ky = 110_540.0
        var best: (along: Double, offset: Double) = (0, .infinity)
        var walked = 0.0
        for (a, b) in zip(path, path.dropFirst()) {
            let ax = (a.lon - p.lon) * kx, ay = (a.lat - p.lat) * ky
            let dx = (b.lon - a.lon) * kx, dy = (b.lat - a.lat) * ky
            let seg2 = dx * dx + dy * dy
            let t = seg2 > 0 ? min(max(-(ax * dx + ay * dy) / seg2, 0), 1) : 0
            let cx = ax + t * dx, cy = ay + t * dy
            let offset = (cx * cx + cy * cy).squareRoot()
            let seg = seg2.squareRoot()
            if offset < best.offset { best = (walked + t * seg, offset) }
            walked += seg
        }
        return best
    }

    /// Where a vehicle running along `path` first passes `p` (metres along it), searching only the last
    /// `window` metres. Rail shapes from some feeds run on past the stop and then jump back to it
    /// (NS, Publit#289); the plain nearest point is then that jump, which points the wrong way. Here
    /// the first stretch that comes close to `p` wins (within `slack` metres of the closest approach,
    /// and at least `radius`), and it ends where the path turns back (more than `reversal` degrees),
    /// which tracks never do. Nil for a path with fewer than two points.
    static func firstPass(_ p: LatLon, on path: [LatLon], window: Double = 2_000, radius: Double = 40,
                          slack: Double = 25, reversal: Double = 120) -> Double? {
        guard path.count > 1 else { return nil }
        let kx = 111_320 * cos(p.lat * .pi / 180), ky = 110_540.0
        var hits: [(along: Double, offset: Double, heading: Double?)] = []
        var walked = 0.0
        for (a, b) in zip(path, path.dropFirst()) {
            let ax = (a.lon - p.lon) * kx, ay = (a.lat - p.lat) * ky
            let dx = (b.lon - a.lon) * kx, dy = (b.lat - a.lat) * ky
            let seg2 = dx * dx + dy * dy
            let t = seg2 > 0 ? min(max(-(ax * dx + ay * dy) / seg2, 0), 1) : 0
            let cx = ax + t * dx, cy = ay + t * dy
            // Along the path in the same metres as `point(at:on:)`: the flat scale around `p` drifts over a long ride.
            let seg = a.distance(to: b)
            hits.append((walked + t * seg, (cx * cx + cy * cy).squareRoot(), seg2 > 0 ? atan2(dx, dy) * 180 / .pi : nil))
            walked += seg
        }
        let from = walked - window
        let near = hits.filter { $0.along >= from }
        guard let closest = near.map(\.offset).min() else { return nil }
        let reach = max(radius, closest + slack)
        var best: (along: Double, offset: Double)?
        var heading: Double?
        for h in near {
            if best != nil, h.offset > reach { break }
            if best != nil, let was = heading, let now = h.heading, abs(turn(from: was, to: now)) > reversal { break }
            if h.offset <= reach, best == nil || h.offset < best!.offset { best = (h.along, h.offset) }
            if let now = h.heading { heading = now }
        }
        return best?.along
    }

    /// The point `along` metres into `path` (clamped to its ends).
    static func point(at along: Double, on path: [LatLon]) -> LatLon? {
        guard var prev = path.first else { return nil }
        guard along > 0 else { return prev }
        var walked = 0.0
        for next in path.dropFirst() {
            let seg = prev.distance(to: next)
            if seg > 0, walked + seg >= along {
                let t = (along - walked) / seg
                return LatLon(lat: prev.lat + (next.lat - prev.lat) * t, lon: prev.lon + (next.lon - prev.lon) * t)
            }
            walked += seg
            prev = next
        }
        return prev
    }

    /// Compass bearing from `a` to `b` in degrees (0 = north, 90 = east).
    static func bearing(_ a: LatLon, _ b: LatLon) -> Double {
        let p1 = a.lat * .pi / 180, p2 = b.lat * .pi / 180, dl = (b.lon - a.lon) * .pi / 180
        let y = sin(dl) * cos(p2), x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// -180…180: positive is a turn to the right.
    static func turn(from a: Double, to b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}

/// "Edit in OpenStreetMap" at a stop (wish #60): opens openstreetmap.org's editor there, where people
/// sign in with their own OSM account and fix stairs, platforms or the stop itself. Publit never edits.
enum OSMEdit {
    static func url(at c: LatLon) -> URL {
        URL(string: String(format: "https://www.openstreetmap.org/edit#map=19/%.6f/%.6f", locale: Locale(identifier: "en_US_POSIX"), c.lat, c.lon))!
    }
}

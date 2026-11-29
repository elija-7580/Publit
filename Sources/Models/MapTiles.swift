// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// OpenStreetMap raster tiles for the station map (#33), within the OSMF tile usage policy
/// (https://operations.osmfoundation.org/policies/tiles/): the one HTTPS URL, a User-Agent that
/// names the app, tiles kept in a local cache as the server's caching headers say, only the tiles
/// on screen (no prefetching, no offline download) and the attribution visible on the map.
enum OSMTiles {
    /// The only URL the policy allows (no subdomains, no plain HTTP).
    static let template = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
    static let host = "tile.openstreetmap.org"
    /// Deepest zoom the standard layer is rendered at.
    static let maximumZ = 19
    /// Standard tile edge in pixels.
    static let tileSize = 256
    /// Few connections at once: what a person looking at the map needs, never a burst.
    static let maxConnections = 2

    /// The URL of one tile; nil for a tile that does not exist (outside the world or too deep).
    static func url(z: Int, x: Int, y: Int) -> URL? {
        guard (0...maximumZ).contains(z) else { return nil }
        let count = 1 << z
        guard (0..<count).contains(x), (0..<count).contains(y) else { return nil }
        return URL(string: "https://\(host)/\(z)/\(x)/\(y).png")
    }

    /// The app's own User-Agent ("Publit/0.1.3 (iOS; +contact)"), never a library default.
    static var userAgent: String { AppInfo.userAgent }
}

/// OpenRailwayMap's rail network (standard style) over the station map when it is zoomed out to a
/// country or all of Europe: every railway line, high-speed, main and branch lines in their colours.
/// Within its terms of use (https://wiki.openstreetmap.org/wiki/OpenRailwayMap/API): a public, free
/// app, our own User-Agent, only the few tiles on screen and only zoomed out (`maximumZ`), kept in a
/// disk cache, the attribution visible while the layer is, and a pause after HTTP 429.
enum RailTiles {
    static let host = "tiles.openrailwaymap.org"
    /// Only zoomed out: closer in, the live lines of the area are drawn instead, and the few tiles
    /// down to this zoom stay a small, well cached set for the whole of Europe.
    static let minimumZ = 3
    static let maximumZ = 10
    /// The layer is drawn while the map shows at least this much (degrees latitude, about 45 km).
    static let minSpan = 0.4
    static let maxConnections = 2
    /// After a "too many requests" no tile is asked for this long (their rule: stop, or be blocked).
    static let pauseAfter429: TimeInterval = 15 * 60

    static func url(z: Int, x: Int, y: Int) -> URL? {
        guard (minimumZ...maximumZ).contains(z) else { return nil }
        let count = 1 << z
        guard (0..<count).contains(x), (0..<count).contains(y) else { return nil }
        return URL(string: "https://\(host)/standard/\(z)/\(x)/\(y).png")
    }

    /// Shown for a map this wide (degrees latitude).
    static func shows(span: Double) -> Bool { span.isFinite && span >= minSpan }

    static let copyrightURL = URL(string: "https://www.openrailwaymap.org/")!
}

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

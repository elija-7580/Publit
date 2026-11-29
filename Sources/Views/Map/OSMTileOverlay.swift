// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import MapKit
import SwiftUI

/// OpenStreetMap's standard map under the station map (#33), in place of Apple's. It is still an
/// MKMapView, so stations, lines, vehicles and bikes are drawn on top exactly as before.
/// Follows the OSMF tile usage policy (see `OSMTiles`): our own User-Agent, tiles from a disk cache
/// that keeps them as long as the server's caching headers allow, and only the tiles MapKit asks
/// for to fill the screen.
final class OSMTileOverlay: MKTileOverlay {
    /// One session for all maps: a single cache, and few connections to the tile server.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": OSMTiles.userAgent]
        config.httpMaximumConnectionsPerHost = OSMTiles.maxConnections
        // Honour Cache-Control / Expires / ETag; revalidated tiles come back as 304 from the server.
        config.requestCachePolicy = .useProtocolCachePolicy
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20,
                                   directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                                       .appendingPathComponent("OSMTiles", isDirectory: true))
        return URLSession(configuration: config)
    }()

    init() {
        super.init(urlTemplate: OSMTiles.template)
        canReplaceMapContent = true
        maximumZ = OSMTiles.maximumZ
        tileSize = CGSize(width: OSMTiles.tileSize, height: OSMTiles.tileSize)
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        OSMTiles.url(z: path.z, x: path.x, y: path.y) ?? super.url(forTilePath: path)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        guard let url = OSMTiles.url(z: path.z, x: path.x, y: path.y) else {
            result(nil, URLError(.badURL))
            return
        }
        Self.session.dataTask(with: url) { data, response, error in
            if let error {
                result(nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data else {
                // A blocked or missing tile stays empty instead of showing an error page as a picture.
                result(nil, URLError(.badServerResponse))
                return
            }
            result(data, nil)
        }.resume()
    }
}

/// "© OpenStreetMap contributors" on the map, always visible while the OSM map is shown, and a
/// link to the licence page (attribution guidelines of the OSMF).
struct OSMAttribution: View {
    var body: some View {
        Link(destination: AppInfo.osmCopyrightURL) {
            Text(L10n.t("Map data © OpenStreetMap contributors"))
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color(white: 0.15))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.white.opacity(0.85), in: Capsule())
        }
        .accessibilityIdentifier("osmAttribution")
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CoreImage
import CoreImage.CIFilterBuiltins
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

/// OpenRailwayMap's rail network over the map, zoomed out (see `RailTiles`): transparent tiles with
/// the railway lines, drawn above the base map and below Publit's own lines and vehicles.
final class RailNetworkOverlay: MKTileOverlay {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": OSMTiles.userAgent]
        config.httpMaximumConnectionsPerHost = RailTiles.maxConnections
        config.timeoutIntervalForRequest = 8
        config.requestCachePolicy = .useProtocolCachePolicy
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 100 << 20,
                                   directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                                       .appendingPathComponent("RailTiles", isDirectory: true))
        return URLSession(configuration: config)
    }()
    /// Set by a 429 answer: until then no tile is requested at all.
    private static let pause = TilePause()

    init() {
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = RailTiles.minimumZ
        maximumZ = RailTiles.maximumZ
        tileSize = CGSize(width: 256, height: 256)
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        RailTiles.url(z: path.z, x: path.x, y: path.y) ?? URL(string: "about:blank")!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        guard !Self.pause.isActive, let url = RailTiles.url(z: path.z, x: path.x, y: path.y) else {
            result(nil, URLError(.cancelled))
            return
        }
        Self.session.dataTask(with: url) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 { Self.pause.start(RailTiles.pauseAfter429) }
            guard error == nil, (200..<300).contains(status), let data else {
                result(nil, error ?? URLError(.badServerResponse))
                return
            }
            result(Self.muted(data) ?? data, nil)
        }.resume()
    }

    private static let images = CIContext(options: [.cacheIntermediates: false])

    /// OpenRailwayMap colours main lines orange and red. In grey the network stays a calm
    /// background, and only the live trains and their lines on top carry colour.
    static func muted(_ png: Data) -> Data? {
        guard let image = CIImage(data: png) else { return nil }
        let filter = CIFilter.colorControls()
        filter.inputImage = image
        filter.saturation = 0
        guard let out = filter.outputImage,
              let cg = images.createCGImage(out, from: image.extent) else { return nil }
        return UIImage(cgImage: cg).pngData()
    }
}

/// A pause shared by all tile loads (they come in on URLSession's threads).
final class TilePause: @unchecked Sendable {
    private let lock = NSLock()
    private var until = Date.distantPast
    var isActive: Bool { lock.lock(); defer { lock.unlock() }; return Date() < until }
    func start(_ seconds: TimeInterval) { lock.lock(); until = Date().addingTimeInterval(seconds); lock.unlock() }
}

/// "© OpenRailwayMap" while the rail network is on the map (CC BY-SA, their attribution rule).
struct RailNetworkAttribution: View {
    var body: some View {
        Link(destination: RailTiles.copyrightURL) {
            Text(L10n.t("Rail network © OpenRailwayMap (CC BY-SA), © OpenStreetMap contributors"))
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color(white: 0.15))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.white.opacity(0.85), in: Capsule())
        }
        .accessibilityIdentifier("railAttribution")
    }
}

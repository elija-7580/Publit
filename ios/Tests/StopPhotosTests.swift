// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Publit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Stop photos from Wikimedia Commons (#240), with answers recorded from the Commons API.
final class StopPhotosTests: XCTestCase {
    private let munich = LatLon(lat: 48.1402, lon: 11.5598)
    private let hallesches = LatLon(lat: 52.4977, lon: 13.391)

    func testOnlyFreeLicencesAreAccepted() {
        XCTAssertEqual(StopPhotos.licence(code: "cc-by-sa-4.0", shortName: "CC BY-SA 4.0"), .ccBySA(version: "4.0"))
        XCTAssertEqual(StopPhotos.licence(code: "cc-by-sa-3.0-de", shortName: "CC BY-SA 3.0 de"), .ccBySA(version: "3.0"))
        XCTAssertEqual(StopPhotos.licence(code: "cc-by-2.0", shortName: "CC BY 2.0"), .ccBy(version: "2.0"))
        XCTAssertEqual(StopPhotos.licence(code: "cc0", shortName: "CC0"), .cc0)
        XCTAssertEqual(StopPhotos.licence(code: "pd", shortName: "Public domain"), .publicDomain)
        XCTAssertEqual(StopPhotos.licence(code: nil, shortName: "CC BY-SA 4.0"), .ccBySA(version: "4.0"))
        XCTAssertNil(StopPhotos.licence(code: "cc-by-nc-sa-2.0", shortName: "CC BY-NC-SA 2.0"))
        XCTAssertNil(StopPhotos.licence(code: "cc-by-nd-4.0", shortName: "CC BY-ND 4.0"))
        XCTAssertNil(StopPhotos.licence(code: nil, shortName: "Attribution"))
        XCTAssertNil(StopPhotos.licence(code: "gfdl", shortName: "GFDL"))
        XCTAssertNil(StopPhotos.licence(code: nil, shortName: nil))
    }

    func testRequestAsksCommonsGeosearchAroundTheStop() throws {
        let url = StopPhotos.requestURL(at: munich, radius: 150)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
        XCTAssertEqual(url.host, "commons.wikimedia.org")
        XCTAssertEqual(value("generator"), "geosearch")
        XCTAssertEqual(value("ggsnamespace"), "6")
        XCTAssertEqual(value("ggscoord"), "48.1402|11.5598")
        XCTAssertEqual(value("ggsradius"), "150")
        XCTAssertEqual(StopPhotos.requestURL(at: munich, radius: 1).query?.contains("ggsradius=10"), true)
    }

    func testMunichDropsUnfreeAndUnrelatedFilesAndPutsNamedOnesFirst() throws {
        let photos = try StopPhotos.parse(Fixtures.data("commons_geosearch_muenchen_hbf"), stop: munich, stopName: "München Hbf", limit: 50)
        XCTAssertFalse(photos.isEmpty)
        let titles = photos.map(\.id)
        // Neither transit nor the stop's name.
        XCTAssertFalse(titles.contains("File:Call of Duty Black Ops by Fox Wu.jpg"))
        // "Attribution" is not one of the accepted licences.
        XCTAssertFalse(titles.contains("File:München MVG SL 19 R2.2 782364.jpg"))
        XCTAssertTrue(titles.contains("File:Munich train station - lockers.jpg"))
        // Named ones (Hbf = Hauptbahnhof) before the ones that only show transit.
        let firstUnnamed = photos.firstIndex { !$0.namesStop } ?? photos.count
        XCTAssertTrue(photos[..<firstUnnamed].allSatisfy(\.namesStop))
        XCTAssertTrue(photos[0].id.contains("München Hauptbahnhof") || photos[0].id.contains("München Hbf"))
        XCTAssertTrue(photos.allSatisfy { $0.thumbnailURL.scheme == "https" && $0.pageURL.host == "commons.wikimedia.org" })
        XCTAssertTrue(photos.allSatisfy { !$0.licence.needsAuthor || $0.author?.isEmpty == false })
        XCTAssertEqual(try StopPhotos.parse(Fixtures.data("commons_geosearch_muenchen_hbf"), stop: munich, stopName: "München Hbf").count,
                       StopPhotos.maxShown)
    }

    func testAttributionIsPlainTextWithAuthorAndLicence() throws {
        let photos = try StopPhotos.parse(Fixtures.data("commons_geosearch_hallesches_tor"), stop: hallesches, stopName: "U Hallesches Tor", limit: 50)
        let first = try XCTUnwrap(photos.first)
        XCTAssertTrue(first.namesStop)
        XCTAssertFalse(first.attribution.contains("<"))
        XCTAssertTrue(first.attribution.hasSuffix(first.licence.shortName))
        XCTAssertNotNil(first.licenceURL)
        // Nearest first among the named ones.
        let named = photos.filter(\.namesStop).map(\.distance)
        XCTAssertEqual(named, named.sorted())
    }

    func testNoPagesMeansNoPhotos() throws {
        XCTAssertEqual(try StopPhotos.parse(Fixtures.data("commons_geosearch_empty"), stop: munich, stopName: "Nowhere"), [])
        XCTAssertThrowsError(try StopPhotos.parse(Data("<html>".utf8), stop: munich, stopName: "x"))
    }

    func testHelpers() {
        XCTAssertEqual(StopPhotos.plainText("<a href=\"x\">Jane &amp; Joe</a>\n (talk)"), "Jane & Joe (talk)")
        XCTAssertEqual(StopPhotos.displayTitle("File:Berlin - U-Bahnhof Hallesches Tor (8195160336).jpg"),
                       "Berlin - U-Bahnhof Hallesches Tor (8195160336)")
        XCTAssertTrue(StopPhotos.mentions("Munich main train station München Hauptbahnhof", stopName: "München Hbf"))
        XCTAssertFalse(StopPhotos.mentions("München Marienplatz", stopName: "München Hbf"))
        XCTAssertTrue(StopPhotos.showsTransit("Bus stop at the corner"))
        XCTAssertTrue(StopPhotos.showsTransit("Berlin U-Bahn"))
        XCTAssertFalse(StopPhotos.showsTransit("Busy café terrace"))
    }

    func testLoaderUsesTheWeekOldDiskCopyWithoutAsking() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stopphotos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = ResponseCache(directory: dir)
        let key = StopPhotoLoader.key(at: munich, radius: 150)
        cache.store(key, data: try Fixtures.data("commons_geosearch_muenchen_hbf"), url: "x", persist: false)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [FailingProtocol.self]
        let loader = StopPhotoLoader(session: URLSession(configuration: cfg), cache: cache)
        let photos = await loader.photos(at: munich, name: "München Hbf", radius: 150)
        XCTAssertEqual(photos.count, StopPhotos.maxShown)
        XCTAssertEqual(loader.cached(at: munich, radius: 150), photos)
        // Older than a week: asks again, and the failure gives no photos instead of an error.
        let later = await StopPhotoLoader(session: URLSession(configuration: cfg), cache: cache)
            .photos(at: munich, name: "München Hbf", radius: 150, now: Date().addingTimeInterval(8 * 24 * 3600))
        XCTAssertEqual(later, [])
    }
}

private final class FailingProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

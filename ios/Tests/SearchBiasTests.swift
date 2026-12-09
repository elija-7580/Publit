import XCTest
@testable import Publit

/// Reddit report: a big street in central Milan could not be found from home. The map's search
/// ranks and widens itself (owner, 2026-12-09); the app only leaves the point out when a town is named.
final class SearchBiasTests: XCTestCase {
    func testNamedTownDropsThePositionBias() {
        let here = LatLon(lat: 48.2, lon: 16.37)
        XCTAssertNil(SearchBias.position(for: "Corso Buenos Aires, Milano", location: here))
        XCTAssertEqual(SearchBias.position(for: "Corso Buenos Aires", location: here), here)
    }
}

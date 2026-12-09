import XCTest
@testable import Publit

final class Build55Tests: XCTestCase {
    func testCategoryWordsMatchTheMapsStoredWords() {
        XCTAssertEqual(PlaceCategory.supermarket.word, "foodmarket")
        XCTAssertEqual(PlaceCategory.of("evcharger"), .evCharger)
        XCTAssertEqual(PlaceCategory.of("Restaurant"), .restaurant)
        XCTAssertNil(PlaceCategory.of("beach"))
        XCTAssertNil(PlaceCategory.of(nil))
        XCTAssertEqual(Set(PlaceCategory.allCases.map(\.word)).count, PlaceCategory.allCases.count)
    }

    func testTypedWordFindsCategory() {
        XCTAssertEqual(PlaceCategory.matching("restaurant"), .restaurant)
        XCTAssertNil(PlaceCategory.matching("re"))
    }

    func testTransitLookIsTheDefault() {
        XCTAssertEqual(MapBase(storageValue: MapBase.defaultValue), .muted)
    }
}

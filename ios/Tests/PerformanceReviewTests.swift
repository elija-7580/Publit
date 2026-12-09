import Foundation
import XCTest
@testable import Publit

final class PerformanceReviewTests: XCTestCase {
    func testOversizedResponseIsNotRetainedInMemory() {
        let cache = ResponseCache(directory: nil)
        cache.store("huge", data: Data(repeating: 0, count: ResponseCache.maxMemoryBytes + 1), url: "u", persist: false)
        XCTAssertNil(cache.fresh("huge", maxAge: 60))
        XCTAssertNil(cache.stale("huge"))
    }

    func testReplacingAnEntryDoesNotEvictOtherEntriesAtCountLimit() {
        let cache = ResponseCache(directory: nil)
        for i in 0..<ResponseCache.maxMemoryEntries { cache.store("k\(i)", data: Data(), url: "u", persist: false) }
        cache.store("k0", data: Data("updated".utf8), url: "u", persist: false)
        XCTAssertNotNil(cache.fresh("k1", maxAge: 60))
        XCTAssertEqual(cache.fresh("k0", maxAge: 60)?.data, Data("updated".utf8))
    }
}

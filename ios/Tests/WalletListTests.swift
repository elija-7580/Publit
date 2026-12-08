// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

/// The wallet's search, kind filter and sort, and the rule for the AI reading cards above the wallet.
final class WalletListTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func pass(_ id: String, _ title: String, _ symbol: TicketPass.Symbol, validFrom: Double, added: Double) -> TicketPass {
        TicketPass(id: id, title: title, symbol: symbol, validFrom: day.addingTimeInterval(validFrom),
                   createdAt: day.addingTimeInterval(added))
    }

    func testTheSearchMatchesEveryWordIgnoringCaseAndAccents() {
        let passes = [pass("a", "Bahn Wien", .train, validFrom: 0, added: 0),
                      pass("b", "Tram Graz", .tram, validFrom: 1, added: 1)]
        var filter = WalletFilter()
        filter.query = "wien"
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), ["a"])
        filter.query = "BAHN graz"
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), [], "every word must match")
        filter.query = "  "
        XCTAssertEqual(WalletList.apply(passes, filter: filter).count, 2, "a blank search keeps everything")
    }

    func testTheKindFilterKeepsOneKindAndTheKindsAreTheOnesPresent() {
        let passes = [pass("a", "A", .train, validFrom: 0, added: 0),
                      pass("b", "B", .tram, validFrom: 1, added: 1),
                      pass("c", "C", .train, validFrom: 2, added: 2)]
        XCTAssertEqual(WalletList.kinds(in: passes), [.train, .tram], "in the order of the symbols, only those present")
        var filter = WalletFilter()
        filter.kind = .train
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), ["a", "c"])
    }

    func testTheSortsOrderByValidityDateAddedAndName() {
        let passes = [pass("late", "Zug", .train, validFrom: 200, added: 10),
                      pass("early", "Bus", .bus, validFrom: 100, added: 9),
                      TicketPass(id: "none", title: "Anna", symbol: .ticket, createdAt: day.addingTimeInterval(1))]
        var filter = WalletFilter()
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), ["early", "late", "none"],
                       "valid from: the earliest first, undated last")
        filter.sort = .dateAdded
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), ["late", "early", "none"], "newest added first")
        filter.sort = .name
        XCTAssertEqual(WalletList.apply(passes, filter: filter).map(\.id), ["none", "early", "late"], "by title")
    }

    func testTheWalletIsFlatOnlyWhileSomethingNarrowsOrOrders() {
        var filter = WalletFilter()
        XCTAssertFalse(filter.isFlat)
        XCTAssertFalse(filter.isFilterSet)
        filter.query = "  "
        XCTAssertFalse(filter.isFlat, "a blank search is no search")
        filter.sort = .name
        XCTAssertTrue(filter.isFilterSet, "the filter button is set by a sort")
        XCTAssertTrue(filter.isFlat)
    }

    func testAReadyReadingHasACardUntilItIsOpened() {
        let items = [TicketReadingItem(blobKey: "r1", state: "Ready", failure: nil),
                     TicketReadingItem(blobKey: "r2", state: "Ready", failure: nil),
                     TicketReadingItem(blobKey: "r3", state: "Waiting", failure: nil)]
        XCTAssertEqual(TicketReadingRule.cards(items, opened: [], dismissed: []),
                       [.ready(blobKey: "r1"), .ready(blobKey: "r2")], "a waiting reading shows nothing yet")
        XCTAssertEqual(TicketReadingRule.cards(items, opened: ["r1"], dismissed: []), [.ready(blobKey: "r2")])
    }

    func testAFailedReadingHasACardUntilItIsDismissed() {
        let items = [TicketReadingItem(blobKey: "f1", state: "Failed", failure: "Blurry photo"),
                     TicketReadingItem(blobKey: "f2", state: "Failed", failure: nil)]
        XCTAssertEqual(TicketReadingRule.cards(items, opened: [], dismissed: ["f2"]),
                       [.failed(blobKey: "f1", failure: "Blurry photo")])
        XCTAssertEqual(TicketReadingRule.cards(items, opened: ["f1"], dismissed: []),
                       [.failed(blobKey: "f1", failure: "Blurry photo"), .failed(blobKey: "f2", failure: nil)],
                       "opening a failed reading changes nothing")
    }
}

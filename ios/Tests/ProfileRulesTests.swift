// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

/// The saved traveller form's rules (the server's rules, checked before a send) and Profile's appearance mapping.
final class ProfileRulesTests: XCTestCase {
    /// Europe/Zagreb, as the rules' calendar is passed explicitly in these tests.
    private var zagreb: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zagreb")!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        return zagreb.date(from: parts)!
    }

    private func problem(given: String = "Ana", family: String = "Horvat", type: SherlaneTravellerType = .adult,
                         bornOn: Date? = nil, today: Date) -> SherlaneTravellerRules.Problem? {
        SherlaneTravellerRules.problem(givenName: given, familyName: family, type: type, bornOn: bornOn, today: today,
                                       calendar: zagreb)
    }

    func testAnAdultWithOnlyNamesIsValid() {
        XCTAssertNil(problem(today: day(2026, 12, 8)))
    }

    func testBlankNamesAreRefusedAfterTrimming() {
        XCTAssertEqual(problem(given: "   ", today: day(2026, 12, 8)), .givenName)
        XCTAssertEqual(problem(family: "\n\t", today: day(2026, 12, 8)), .familyName)
    }

    func testNamesOfOneHundredCharactersAreAllowedAndOneHundredOneIsNot() {
        let hundred = String(repeating: "a", count: 100)
        let hundredOne = String(repeating: "a", count: 101)
        XCTAssertNil(problem(given: hundred, today: day(2026, 12, 8)))
        XCTAssertEqual(problem(given: hundredOne, today: day(2026, 12, 8)), .givenName)
        XCTAssertEqual(problem(family: hundredOne, today: day(2026, 12, 8)), .familyName)
    }

    func testAChildAndAnInfantNeedABirthDate() {
        XCTAssertEqual(problem(type: .child, today: day(2026, 12, 8)), .bornOnRequired)
        XCTAssertEqual(problem(type: .infant, today: day(2026, 12, 8)), .bornOnRequired)
        XCTAssertNil(problem(type: .child, bornOn: day(2019, 3, 4), today: day(2026, 12, 8)))
    }

    func testAnAdultSeniorOrYouthNeedNoBirthDate() {
        for type in [SherlaneTravellerType.adult, .senior, .youth] {
            XCTAssertNil(problem(type: type, today: day(2026, 12, 8)))
        }
    }

    func testABirthDateInTheFutureIsRefusedButTodayIsNot() {
        let today = day(2026, 12, 8)
        XCTAssertEqual(problem(bornOn: day(2026, 12, 9), today: today), .bornOnInFuture)
        XCTAssertNil(problem(bornOn: day(2026, 12, 8), today: today))
    }

    func testTheRequiredDateOfAChildIsCheckedAfterTheFutureDate() {
        // A future date is the first answer, as on the server.
        XCTAssertEqual(problem(type: .child, bornOn: day(2027, 1, 1), today: day(2026, 12, 8)), .bornOnInFuture)
    }

    func testNeedsBirthDateOnlyForChildAndInfant() {
        XCTAssertTrue(SherlaneTravellerRules.needsBirthDate(.child))
        XCTAssertTrue(SherlaneTravellerRules.needsBirthDate(.infant))
        XCTAssertFalse(SherlaneTravellerRules.needsBirthDate(.senior))
    }

    func testTheSavedTravellerLimitIsNine() {
        XCTAssertEqual(SherlaneTravellerRules.maxTravellers, 9)
        XCTAssertTrue(SherlaneTravellerRules.canAdd(currentCount: 8))
        XCTAssertFalse(SherlaneTravellerRules.canAdd(currentCount: 9))
    }

    func testTheDateTravelsAsYearMonthDayAndComesBack() {
        let date = day(2019, 3, 4)
        XCTAssertEqual(SherlaneTravellerRules.dateString(date, calendar: zagreb), "2019-03-04")
        XCTAssertEqual(SherlaneTravellerRules.date(from: "2019-03-04", calendar: zagreb).map { zagreb.startOfDay(for: $0) },
                       zagreb.startOfDay(for: date))
        XCTAssertNil(SherlaneTravellerRules.date(from: "04.03.2019", calendar: zagreb))
    }

    func testTheDraftTrimsNamesAndSendsTheBirthDateOnlyWhenThereIsOne() {
        let draft = SherlaneTravellerRules.draft(givenName: " Luka ", familyName: "Novak ", type: .child,
                                                 bornOn: day(2019, 3, 4), calendar: zagreb)
        XCTAssertEqual(draft, SherlaneTravellerDraft(givenName: "Luka", familyName: "Novak", bornOn: "2019-03-04", type: .child))
        let adult = SherlaneTravellerRules.draft(givenName: "Ana", familyName: "Horvat", type: .adult, bornOn: nil, calendar: zagreb)
        XCTAssertNil(adult.bornOn)
    }

    func testTravellerTypesUseTheServerWords() {
        XCTAssertEqual(SherlaneTravellerType.allCases.map(\.rawValue), ["Adult", "Child", "Infant", "Senior", "Youth"])
    }

    // MARK: Appearance

    func testAnUnknownStoredAppearanceFollowsThePhone() {
        XCTAssertEqual(AppearanceChoice.stored("sepia"), .system)
        XCTAssertEqual(AppearanceChoice.stored(""), .system)
    }

    func testEachAppearanceMapsToItsColourScheme() {
        XCTAssertNil(AppearanceChoice.stored("system").colorScheme)
        XCTAssertEqual(AppearanceChoice.stored("light").colorScheme, .light)
        XCTAssertEqual(AppearanceChoice.stored("dark").colorScheme, .dark)
    }

    func testTheAppearanceKeyIsStableForStorage() {
        XCTAssertEqual(AppearanceChoice.defaultsKey, "appearance")
        XCTAssertEqual(AppearanceChoice.allCases.map(\.rawValue), ["system", "light", "dark"])
    }
}

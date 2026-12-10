// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Saved docks on Nearby (10.12.2026): the answers, the bars, the one fact line and a dock that is gone.
@MainActor
final class SavedDocksTests: XCTestCase {
    private let liveJson = """
    [{"key":"dock:gt-nextbike-zg:123","id":12,"name":"Trg Bana Jelačića","formFactor":"bicycle","availableVehicles":12,
      "capacity":20,"lastUpdatedUtc":"2026-12-10T07:41:00Z","status":"Ok","lat":45.813,"lon":15.977},
     {"key":"dock:gt-nextbike-zg:999","id":null,"name":null,"formFactor":null,"availableVehicles":null,"capacity":null,
      "lastUpdatedUtc":null,"status":"Gone","lat":null,"lon":null}]
    """

    private let historyJson = """
    { "stationId": 12, "name": "Trg Bana Jelačića", "formFactor": "bicycle", "timeZone": "Europe/Zagreb",
      "lookbackDays": 28, "daysRecorded": 19, "status": "Ok",
      "hours": [ { "dayKind": "Weekday", "localHour": 8, "usualLow": 4, "usualHigh": 9, "emptyDays": 2, "days": 19 } ],
      "emptyRuns": [ { "startLocalDate": "2026-11-15", "startLocalHour": 2, "hours": 2 } ],
      "hourFacts": [ { "dayKind": "Weekday", "localHour": 8, "lowDays": 6, "fullDays": 0, "days": 19 } ],
      "lowStreaks": [ { "localHour": 8, "days": 6, "lastLocalDate": "2026-11-21" } ] }
    """

    /// Wednesday 10.12.2026, 13:30 UTC = 14:30 in Zagreb.
    private let wednesday = DateParsing.parse("2026-12-10T13:30:00Z")!
    /// Saturday 12.12.2026, 23:30 UTC = 00:30 on Sunday in Zagreb (near local midnight).
    private let saturdayNight = DateParsing.parse("2026-12-12T23:30:00Z")!

    private func history(_ status: String = "Ok", zone: String? = "Europe/Zagreb", hours: [DockHistoryWire.Hour] = [],
                         facts: [DockHistoryWire.HourFact] = [], streaks: [DockHistoryWire.LowStreak] = []) -> DockHistoryWire {
        DockHistoryWire(stationId: 12, name: "Dock", formFactor: "bicycle", timeZone: zone, lookbackDays: 28, daysRecorded: 19,
                        status: status, hours: hours, emptyRuns: [], hourFacts: facts, lowStreaks: streaks)
    }

    private func hour(_ kind: String, _ h: Int, _ low: Int, _ high: Int) -> DockHistoryWire.Hour {
        DockHistoryWire.Hour(dayKind: kind, localHour: h, usualLow: low, usualHigh: high, emptyDays: 0, days: 19)
    }

    private func fact(_ kind: String, _ h: Int, full: Int, of days: Int, low: Int = 0) -> DockHistoryWire.HourFact {
        DockHistoryWire.HourFact(dayKind: kind, localHour: h, lowDays: low, fullDays: full, days: days)
    }

    func testDecodesTheLiveAnswerOkAndGone() throws {
        let answers = try JSONDecoder().decode([DockLiveWire].self, from: Data(liveJson.utf8))
        XCTAssertEqual(answers.count, 2)
        let ok = try XCTUnwrap(DockCards.live(answers, for: "dock:gt-nextbike-zg:123"))
        XCTAssertEqual(ok.id, 12)
        XCTAssertEqual(ok.availableVehicles, 12)
        XCTAssertEqual(ok.capacity, 20)
        XCTAssertFalse(DockCards.isGone(ok))
        XCTAssertTrue(DockCards.isGone(DockCards.live(answers, for: "dock:gt-nextbike-zg:999")))
        // A key the answer does not name at all is gone too, never a blank card.
        XCTAssertTrue(DockCards.isGone(DockCards.live(answers, for: "dock:gt-x:1")))
    }

    func testDecodesTheHistoryAnswer() throws {
        let h = try JSONDecoder().decode(DockHistoryWire.self, from: Data(historyJson.utf8))
        XCTAssertEqual(h.status, "Ok")
        XCTAssertEqual(h.timeZone, "Europe/Zagreb")
        XCTAssertEqual(h.lookbackDays, 28)
        XCTAssertEqual(h.hours, [DockHistoryWire.Hour(dayKind: "Weekday", localHour: 8, usualLow: 4, usualHigh: 9, emptyDays: 2, days: 19)])
        XCTAssertEqual(h.emptyRuns.first?.startLocalDate, "2026-11-15")
        XCTAssertEqual(h.hourFacts.first?.lowDays, 6)
        XCTAssertEqual(h.lowStreaks, [DockHistoryWire.LowStreak(localHour: 8, days: 6, lastLocalDate: "2026-11-21")])
    }

    func testLiveLineAndUpdatedTime() throws {
        let live = try XCTUnwrap(try JSONDecoder().decode([DockLiveWire].self, from: Data(liveJson.utf8)).first)
        XCTAssertEqual(DockCards.liveLine(live, savedFormFactor: nil), "12 bikes")
        // Updated is an event time in the viewer's zone.
        let at = DateParsing.parse("2026-12-10T07:41:00Z")!
        XCTAssertEqual(DockCards.updatedLine(live, viewer: "Europe/Zagreb"), L10n.f("Updated %@", Fmt.time(at, tz: "Europe/Zagreb")))
        XCTAssertNotEqual(DockCards.updatedLine(live, viewer: "Europe/Zagreb"), DockCards.updatedLine(live, viewer: "Europe/London"))
    }

    func testBarsAreTodaysKindOfDayInTheDocksZoneWithNow() throws {
        let h = history(hours: [hour("Weekday", 8, 4, 8), hour("Weekday", 14, 0, 2), hour("Weekend", 8, 10, 10)])
        let bars = try XCTUnwrap(DockCards.bars(h, capacity: 20, now: wednesday))
        XCTAssertEqual(bars.dayKind, "Weekday")
        XCTAssertEqual(bars.nowHour, 14)
        XCTAssertEqual(bars.fractions.count, 24)
        XCTAssertEqual(try XCTUnwrap(bars.fractions[8]), 0.3, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(bars.fractions[14]), 0.05, accuracy: 0.001)
        XCTAssertNil(bars.fractions[3])
        XCTAssertEqual(DockCards.barsTitle(bars, h), L10n.f("Usual on weekdays, last %lld days", 28))
    }

    func testBarsNearMidnightTakeTheDocksDateAndUnknownCapacityScalesToTheTallest() throws {
        let h = history(hours: [hour("Weekend", 0, 2, 4)])
        let bars = try XCTUnwrap(DockCards.bars(h, capacity: nil, now: saturdayNight))
        XCTAssertEqual(bars.dayKind, "Weekend")
        XCTAssertEqual(bars.nowHour, 0)
        XCTAssertEqual(try XCTUnwrap(bars.fractions[0]), 1, accuracy: 0.001)
    }

    func testNoBarsWithoutHistoryAndTheNoteSaysWhy() {
        let none = history(hours: [hour("Weekend", 8, 1, 2)])
        XCTAssertNil(DockCards.bars(none, capacity: 10, now: wednesday))
        XCTAssertEqual(DockCards.note(none, capacity: 10, now: wednesday), L10n.t("Not enough history yet"))
        XCTAssertEqual(DockCards.note(history("NotEnoughHistory"), capacity: 10, now: wednesday), L10n.t("Not enough history yet"))
        XCTAssertEqual(DockCards.note(history("NotRecorded"), capacity: 10, now: wednesday), L10n.t("No history is recorded for this dock."))
        XCTAssertEqual(DockCards.note(history("NoTimeZone", zone: nil), capacity: 10, now: wednesday),
                       L10n.t("No history: this dock's time zone is unknown."))
        // A zone this phone does not know is never guessed.
        let unknownZone = history(zone: "Mars/Olympus", hours: [hour("Weekday", 8, 1, 2)])
        XCTAssertNil(DockCards.bars(unknownZone, capacity: 10, now: wednesday))
        XCTAssertNil(DockCards.note(history("Later"), capacity: 10, now: wednesday))
    }

    func testFactIsTheLongestLowStreakFirst() {
        let h = history(facts: [fact("Weekday", 17, full: 6, of: 9)],
                        streaks: [DockHistoryWire.LowStreak(localHour: 8, days: 5, lastLocalDate: "2026-12-10"),
                                  DockHistoryWire.LowStreak(localHour: 18, days: 3, lastLocalDate: "2026-12-10")])
        XCTAssertEqual(DockCards.fact(h), L10n.f("Under %@ at %lldh on the last %lld days", DockCards.count("bicycle", 2), 8, 5))
        XCTAssertEqual(DockCards.count("bicycle", 2), "2 bikes")
    }

    func testOtherwiseTheHourFullOnTheMostDays() {
        let h = history(facts: [fact("Weekday", 17, full: 6, of: 9), fact("Weekday", 18, full: 6, of: 9),
                                fact("Weekend", 12, full: 2, of: 4), fact("Weekday", 8, full: 0, of: 9, low: 5)])
        XCTAssertEqual(DockCards.fact(h), L10n.f("Full at %lldh on %lld of %lld weekdays", 17, 6, 9))
        let weekend = history(facts: [fact("Weekend", 12, full: 3, of: 4)])
        XCTAssertEqual(DockCards.fact(weekend), L10n.f("Full at %lldh on %lld of %lld weekend days", 12, 3, 4))
    }

    func testNoFactWithoutHistoryOrWithUnknownCapacity() {
        XCTAssertNil(DockCards.fact(history("NotEnoughHistory",
                                            streaks: [DockHistoryWire.LowStreak(localHour: 8, days: 5, lastLocalDate: "2026-12-10")])))
        // Capacity unknown: the server counts no full days, and with no low run there is nothing to say.
        XCTAssertNil(DockCards.fact(history(facts: [fact("Weekday", 17, full: 0, of: 9, low: 3)])))
    }

    func testTheTappedDocksKeyIsFoundByItsIdAndName() throws {
        let geo = try JSONDecoder().decode(DocksGeoJsonWire.self, from: Data("""
        {"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[15.977,45.813]},
         "properties":{"id":12,"stationId":"123","dockKey":"dock:gt-nextbike-zg:123","name":"Trg"}}],"truncated":false}
        """.utf8))
        XCTAssertEqual(DockKeys.match(geo.features, stationId: "123", name: "Trg")?.dockKey, "dock:gt-nextbike-zg:123")
        XCTAssertNil(DockKeys.match(geo.features, stationId: "124", name: "Trg"))
        let twins = [
            DocksGeoJsonWire.Feature(properties: .init(id: 1, stationId: "5", dockKey: "dock:gt-a:5", name: "Main Square")),
            DocksGeoJsonWire.Feature(properties: .init(id: 2, stationId: "5", dockKey: "dock:gt-b:5", name: "Station")),
        ]
        XCTAssertEqual(DockKeys.match(twins, stationId: "5", name: "station")?.dockKey, "dock:gt-b:5")
        XCTAssertNil(DockKeys.match(twins, stationId: "5", name: "Elsewhere"))
    }

    func testASavedDockIsFoundAgainAndKeptApartFromStops() {
        XCTAssertEqual(DockKeys.stationId(of: "dock:gt-nextbike-zg:123"), "123")
        XCTAssertEqual(DockKeys.stationId(of: "dock:gt-x:a:b"), "a:b")
        XCTAssertNil(DockKeys.stationId(of: "gt-stop-1"))
        let dock = SavedDock(key: "dock:gt-nextbike-zg:123", name: "Trg", lat: 45.813, lon: 15.977, formFactor: "bicycle")
        XCTAssertEqual(DockKeys.saved([dock], stationId: "123", at: LatLon(lat: 45.8131, lon: 15.9771)), dock)
        XCTAssertNil(DockKeys.saved([dock], stationId: "123", at: LatLon(lat: 45.9, lon: 15.977)))

        let defaults = UserDefaults(suiteName: "publit-docks-tests-\(UUID().uuidString)")!
        let store = FavoritesStore(defaults: defaults)
        store.toggle(dock)
        XCTAssertTrue(store.containsDock(dock.key))
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(FavoritesStore(defaults: defaults).docks, [dock])
        store.removeDock(dock.key)
        XCTAssertTrue(FavoritesStore(defaults: defaults).docks.isEmpty)
    }

    /// One limit of 10 for saved stops and docks together (owner, 2026-12-10): the 11th is refused by the store itself,
    /// whether a stop or a dock; removing one makes room again, and places that are not stops have no limit.
    func testStopsAndDocksShareOneLimitOfTen() {
        let store = FavoritesStore(defaults: UserDefaults(suiteName: "publit-limit-tests-\(UUID().uuidString)")!)
        func stop(_ n: Int) -> SavedPlace {
            SavedPlace(id: "s\(n)", name: "Stop \(n)", subtitle: nil, lat: 45 + Double(n) / 100, lon: 16, stopId: "s\(n)")
        }
        func dock(_ n: Int) -> SavedDock { SavedDock(key: "dock:gt-b:\(n)", name: "Dock \(n)", lat: 45, lon: 16, formFactor: nil) }
        for n in 0..<6 { XCTAssertTrue(store.toggle(stop(n))) }
        for n in 0..<4 { XCTAssertTrue(store.toggle(dock(n))) }
        XCTAssertEqual(FavoritesStore.savedStopLimit, 10)
        XCTAssertTrue(store.savedStopsFull)
        XCTAssertFalse(store.toggle(stop(6)), "an 11th stop is refused")
        XCTAssertFalse(store.toggle(dock(4)), "an 11th dock is refused")
        XCTAssertFalse(store.contains(stop(6)))
        XCTAssertFalse(store.containsDock(dock(4).key))
        XCTAssertEqual(store.savedStopCount, 10)

        // A place that is not a stop is not limited.
        XCTAssertTrue(store.toggle(SavedPlace(id: "gym", name: "Gym", subtitle: nil, lat: 46, lon: 16, stopId: nil)))

        // The star again takes one off (always allowed), which makes room for another.
        XCTAssertTrue(store.toggle(stop(0)))
        XCTAssertFalse(store.contains(stop(0)))
        XCTAssertTrue(store.toggle(dock(4)))
        XCTAssertTrue(store.savedStopsFull)

        // A stop the account already holds is adopted by a sync whatever the limit.
        XCTAssertTrue(store.toggle(stop(7), enforcingLimit: false))
        XCTAssertEqual(store.savedStopCount, 11)
    }
}

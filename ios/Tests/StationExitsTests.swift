import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Publit

/// Where a walk leaves a station underground or above ground (the train-part advice).
final class StationExitsTests: XCTestCase {
    private func munich() throws -> Itinerary {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        return try XCTUnwrap(res.itineraries.first)
    }

    func testOnlyWalksOutOfAnUndergroundStation() throws {
        let it = try munich()
        XCTAssertFalse(StationExits.leavesStation(it.legs, at: 0), "first walk starts at the origin")
        XCTAssertFalse(StationExits.leavesStation(it.legs, at: 2), "change between two underground platforms")
        XCTAssertTrue(StationExits.leavesStation(it.legs, at: 4))
    }

    /// The fixture's trip with the rides changed to `mode`, walks without levels (as at a station at street level).
    private func trip(rides mode: String) throws -> Itinerary {
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.data("plan_walk_steps")) as? [String: Any])
        var its = try XCTUnwrap(root["itineraries"] as? [[String: Any]])
        var legs = try XCTUnwrap(its[0]["legs"] as? [[String: Any]])
        for i in legs.indices {
            if legs[i]["mode"] as? String == "SUBWAY" { legs[i]["mode"] = mode } else { legs[i]["steps"] = [] as [Any] }
        }
        its[0]["legs"] = legs
        root["itineraries"] = its
        let data = try JSONSerialization.data(withJSONObject: root)
        return try XCTUnwrap(TransitousClient.makeDecoder().decode(PlanResponse.self, from: data).itineraries.first)
    }

    /// Railway stations above ground count too; trams and buses stop in the street.
    func testTrainStationsCountTramsDoNot() throws {
        let train = try trip(rides: "REGIONAL_RAIL")
        XCTAssertTrue(StationExits.leavesStation(train.legs, at: 4))
        XCTAssertFalse(StationExits.leavesStation(train.legs, at: 2), "short walk to the next train is a change")
        let tram = try trip(rides: "TRAM")
        XCTAssertFalse(StationExits.leavesStation(tram.legs, at: 4))
    }
}

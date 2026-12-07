import XCTest
@testable import Publit

/// The map's answers (TransitGraphAPI DTOs, camelCase) read into the app's models, and the requests built for them.
final class TransitGraphMappingTests: XCTestCase {
    private var decoder: JSONDecoder { TransitousClient.makeDecoder() }

    private let planJSON = """
    [{
      "durationSeconds": 1500,
      "startTime": "2026-12-07T10:00:00+01:00",
      "endTime": "2026-12-07T10:25:00+01:00",
      "walkDistanceMeters": 120,
      "legs": [
        {
          "mode": "WALK",
          "startTime": "2026-12-07T10:00:00+01:00",
          "endTime": "2026-12-07T10:05:00+01:00",
          "scheduledStartTime": "2026-12-07T10:00:00+01:00",
          "scheduledEndTime": "2026-12-07T10:05:00+01:00",
          "distanceMeters": 120,
          "isTransit": false,
          "from": { "name": "Origin", "lat": 45.8, "lon": 15.9 },
          "to": { "name": "Trg", "lat": 45.81, "lon": 15.98, "stopId": "stop-1", "stationGlobalId": "gt-st-1" },
          "geometry": "_p~iF~ps|U_ulLnnqC_mqNvxq`@",
          "alerts": [],
          "intermediateStops": []
        },
        {
          "mode": "BUS",
          "startTime": "2026-12-07T10:08:00+01:00",
          "endTime": "2026-12-07T10:25:00+01:00",
          "scheduledStartTime": "2026-12-07T10:05:00+01:00",
          "scheduledEndTime": "2026-12-07T10:25:00+01:00",
          "isTransit": true,
          "from": { "name": "Trg", "lat": 45.81, "lon": 15.98, "stopId": "stop-1", "stationGlobalId": "gt-st-1", "stationId": null },
          "to": { "name": "Airport", "lat": 45.73, "lon": 16.06, "stopId": "stop-9", "stationGlobalId": "gt-st-9" },
          "routeShortName": "290",
          "tripShortName": null,
          "operatorGlobalId": "gt-ag-1",
          "tripGtfsId": "trip-42",
          "realtimeState": true,
          "fromTimeZone": "Europe/Zagreb",
          "toTimeZone": "Europe/Zagreb",
          "isCancelled": false,
          "geometry": "",
          "alerts": [{ "header": "Detour", "description": "Road works", "effect": "DETOUR", "noticeUrl": null }],
          "intermediateStops": [{ "name": "Mid", "lat": 45.8, "lon": 16.0, "arrivalUtc": "2026-12-07T09:15:00Z", "departureUtc": null }]
        }
      ]
    },
    {
      "durationSeconds": 60,
      "startTime": null,
      "endTime": null,
      "walkDistanceMeters": 0,
      "legs": []
    }]
    """

    func testPlanAnswerBecomesItinerariesWithTheirLegs() throws {
        let itineraries = try TransitGraphMapping.itineraries(Data(planJSON.utf8), decoder: decoder)
        // The second itinerary has no times and is left out, never shown with invented ones.
        XCTAssertEqual(itineraries.count, 1)
        let route = try XCTUnwrap(itineraries.first)
        XCTAssertEqual(route.duration, 1500)
        XCTAssertEqual(route.transfers, 0)
        XCTAssertEqual(route.legs.count, 2)
        XCTAssertEqual(route.startTime, DateParsing.parse("2026-12-07T10:00:00+01:00"))

        let bus = route.legs[1]
        XCTAssertTrue(bus.isTransit)
        XCTAssertEqual(bus.routeShortName, "290")
        XCTAssertEqual(bus.tripId, "trip-42")
        XCTAssertEqual(bus.operatorGlobalId, "gt-ag-1")
        XCTAssertTrue(bus.realTime)
        XCTAssertEqual(bus.from.tz, "Europe/Zagreb")
        XCTAssertEqual(bus.from.parentId, "gt-st-1")
        XCTAssertEqual(bus.from.stopId, "stop-1")
        XCTAssertEqual(bus.alertsList.first?.headerText, "Detour")
        XCTAssertEqual(bus.intermediateStops?.first?.name, "Mid")
    }

    func testRouteWithoutItsOwnIdGetsOneFromItsLegs() throws {
        let itineraries = try TransitGraphMapping.itineraries(Data(planJSON.utf8), decoder: decoder)
        XCTAssertFalse(try XCTUnwrap(itineraries.first).id.isEmpty)
    }

    func testPlanRequestCarriesCoordinatesAndAnInstantWithOffset() throws {
        var options = RouteOptions()
        options.wheelchair = true
        let time = try XCTUnwrap(DateParsing.parse("2026-12-07T09:00:00Z"))
        let body = TransitousClient.planBody(from: LatLon(lat: 45.8, lon: 15.9), to: LatLon(lat: 45.81, lon: 15.98),
                                             time: time, arriveBy: false, options: options)
        XCTAssertEqual(body["fromLat"] as? Double, 45.8)
        XCTAssertEqual(body["toLon"] as? Double, 15.98)
        XCTAssertEqual(body["departAt"] as? String, "2026-12-07T09:00:00Z")
        XCTAssertEqual(body["wheelchair"] as? Bool, true)
        // Shared bikes are asked only when the rider picked them.
        XCTAssertEqual(body["includeSharedMobility"] as? Bool, false)
    }

    func testPlanRequestWithoutTimeLeavesDepartureToTheMap() {
        let body = TransitousClient.planBody(from: LatLon(lat: 45.8, lon: 15.9), to: LatLon(lat: 45.81, lon: 15.98),
                                             time: nil, arriveBy: false, options: RouteOptions())
        XCTAssertNil(body["departAt"])
    }

    func testBoardTakesItsTimesInTheZoneTheMapNames() throws {
        let rows = try decoder.decode([TransitGraphMapping.DepartureWire].self, from: Data("""
        [{ "tripId": "t1", "routeName": "2", "direction": "Savska", "scheduledDepartureUtc": "2026-12-07T09:30:00Z",
           "estimatedDeparture": "2026-12-07T09:32:00Z", "routeType": "Tram", "isCancelled": false }]
        """.utf8))
        let station = try decoder.decode(TransitGraphMapping.StationWire.self, from: Data("""
        { "id": 7, "globalId": "gt-st-7", "name": "Glavni kolodvor", "latitude": 45.8, "longitude": 15.97, "primaryRouteType": "Tram" }
        """.utf8))
        let board = try TransitGraphMapping.board(rows, station: station, zone: "Europe/Zagreb", decoder: decoder)
        let row = try XCTUnwrap(board.stopTimes.first)
        XCTAssertEqual(row.mode, "TRAM")
        XCTAssertTrue(row.realTime)
        XCTAssertEqual(row.place.tz, "Europe/Zagreb")
        XCTAssertEqual(row.place.stopId, "7")
        XCTAssertEqual(row.place.globalId, "gt-st-7")
        XCTAssertEqual(row.departureTime, DateParsing.parse("2026-12-07T09:32:00Z"))
        XCTAssertEqual(row.scheduledDepartureTime, DateParsing.parse("2026-12-07T09:30:00Z"))
    }

    func testBoardWithRowsAndNoZoneIsRefusedNotGuessed() throws {
        let rows = try decoder.decode([TransitGraphMapping.DepartureWire].self, from: Data("""
        [{ "tripId": "t1", "scheduledDepartureUtc": "2026-12-07T09:30:00Z", "routeType": "Bus" }]
        """.utf8))
        let station = try decoder.decode(TransitGraphMapping.StationWire.self, from: Data("""
        { "id": 7, "name": "X", "latitude": 45.8, "longitude": 15.9 }
        """.utf8))
        XCTAssertThrowsError(try TransitGraphMapping.board(rows, station: station, zone: nil, decoder: decoder))
        // An empty board has no times to read, so it needs no zone.
        XCTAssertNoThrow(try TransitGraphMapping.board([], station: station, zone: nil, decoder: decoder))
    }

    func testSearchStationsAreStopsAndKeepTheirGlobalId() throws {
        let search = try decoder.decode(TransitGraphMapping.SearchWire.self, from: Data("""
        { "results": [
            { "kind": "station", "title": "Trg bana", "area": "Zagreb", "countryCode": "HR", "lat": 45.8, "lon": 15.98,
              "station": { "members": [{ "id": 3, "globalId": "gt-st-3" }] } },
            { "kind": "address", "title": "Savska 1", "lat": 45.79, "lon": 15.97 }
        ] }
        """.utf8))
        let matches = try TransitGraphMapping.geocodes(search, decoder: decoder)
        XCTAssertEqual(matches.count, 2)
        XCTAssertTrue(matches[0].isStop)
        // The stop id is the integer id the board is read by; the GlobalId rides along.
        XCTAssertEqual(matches[0].id, "3")
        XCTAssertEqual(matches[0].globalId, "gt-st-3")
        XCTAssertEqual(matches[1].type, "ADDRESS")
        XCTAssertEqual(matches[0].areas.first?.name, "Zagreb")
    }

    func testStopsAreKeyedByIntegerIdAndAStationWithoutGlobalIdIsKept() throws {
        let stations = try decoder.decode([TransitGraphMapping.StationWire].self, from: Data("""
        [{ "id": 1, "globalId": "gt-st-1", "name": "A", "latitude": 45.8, "longitude": 15.9, "primaryRouteType": "Bus" },
         { "id": 2, "name": "B", "latitude": 45.8, "longitude": 15.9 }]
        """.utf8))
        let stops = TransitGraphMapping.mapStops(stations)
        XCTAssertEqual(stops.map(\.stopId), ["1", "2"])
        XCTAssertEqual(stops.first?.globalId, "gt-st-1")
        XCTAssertNil(stops.last?.globalId)
        XCTAssertEqual(stops.first?.modes, ["BUS"])
    }

    func testMapProblemsNameTheCauseAndNeverReturnNothing() {
        let unavailable = TransitGraphMapping.error(for: ApiProblem(status: 503, code: "ROUTING_REGION_UNAVAILABLE", title: nil))
        XCTAssertFalse(unavailable.message.isEmpty)
        let outside = TransitGraphMapping.error(for: ApiProblem(status: 422, code: "PLAN_OUTSIDE_TIMETABLE", title: nil))
        XCTAssertNotEqual(outside.message, unavailable.message)
        let offline = TransitGraphMapping.error(for: ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil))
        XCTAssertFalse(offline.message.isEmpty)
    }

    func testRouteTypesBecomeTheModesTheStylesRead() {
        XCTAssertEqual(TransitGraphMapping.mode(forRouteType: "Train"), "RAIL")
        XCTAssertEqual(TransitGraphMapping.mode(forRouteType: "Subway"), "SUBWAY")
        XCTAssertEqual(TransitGraphMapping.mode(forRouteType: "Ferry"), "FERRY")
        XCTAssertEqual(TransitGraphMapping.mode(forRouteType: nil), "BUS")
    }

    func testMobilityStationsBecomeRentals() throws {
        let stations = try decoder.decode([TransitGraphMapping.MobilityStationWire].self, from: Data("""
        [{ "stationId": "b-1", "name": "Bike dock", "latitude": 45.8, "longitude": 15.9, "availableVehicles": 4, "providerName": "Nextbike" }]
        """.utf8))
        let rentals = try TransitGraphMapping.rentals(stations, decoder: decoder)
        XCTAssertEqual(rentals.stations.first?.numVehiclesAvailable, 4)
        XCTAssertEqual(rentals.groupName("Nextbike"), "Nextbike")
        XCTAssertTrue(rentals.vehicles.isEmpty)
    }

    func testSavedStopIdMustBeAWholeNumber() throws {
        XCTAssertEqual(try TransitousClient.stationKey(fromSaved: "123"), "123")
        // A Transitous stop id (or any other text) is refused, never read as a station.
        XCTAssertThrowsError(try TransitousClient.stationKey(fromSaved: "de:09162:6"))
        XCTAssertEqual(try TransitousClient.stationKey(fromSaved: "gt-st-7"), "gt-st-7")
        XCTAssertThrowsError(try TransitousClient.stationKey(fromSaved: "0"))
    }

    func testVehicleTripIdRoundTrips() throws {
        let id = TransitousClient.vehicleTripId(feedId: "12", vehicleId: "bus:42/x")
        let key = try XCTUnwrap(TransitousClient.vehicleKey(id))
        XCTAssertEqual(key.feedId, "12")
        XCTAssertEqual(key.vehicleId, "bus:42/x")
        XCTAssertNil(TransitousClient.vehicleKey("ride:0:1:trip"))
        XCTAssertNil(TransitousClient.vehicleKey("veh:12:"))
        XCTAssertEqual(TransitousClient.pathSegment("bus:42/x"), "bus%3A42%2Fx")
    }

    func testVehicleTripBecomesOneLegFromItsFirstStopToItsLast() throws {
        let trip = Data("""
        { "vehicleId": "v1", "feedId": "12", "found": true, "routeShortName": "2", "routeType": "Tram", "hasRealtime": true,
          "cancelled": false,
          "stops": [
            { "stationId": 1, "name": "A", "sequence": 1, "scheduledArrivalUtc": "2026-12-07T09:00:00Z",
              "scheduledDepartureUtc": "2026-12-07T09:00:00Z", "timeZone": "Europe/Zagreb", "delaySeconds": 60 },
            { "stationId": 2, "name": "B", "sequence": 2, "scheduledArrivalUtc": "2026-12-07T09:10:00Z",
              "scheduledDepartureUtc": "2026-12-07T09:10:00Z", "timeZone": "Europe/Zagreb", "estimatedArrivalUtc": "2026-12-07T09:12:00Z" }
          ] }
        """.utf8)
        XCTAssertEqual(try TransitGraphMapping.vehicleTripStationIds(trip, decoder: decoder), [1, 2])
        let stations: [Int: TransitGraphMapping.StationWire] = [
            1: try decoder.decode(TransitGraphMapping.StationWire.self, from: Data(#"{"id":1,"globalId":"gt-st-1","name":"A","latitude":45.8,"longitude":15.9}"#.utf8)),
            2: try decoder.decode(TransitGraphMapping.StationWire.self, from: Data(#"{"id":2,"name":"B","latitude":45.81,"longitude":15.98}"#.utf8)),
        ]
        let itinerary = try TransitGraphMapping.vehicleTrip(trip, id: "veh:12:v1", stations: stations, decoder: decoder)
        XCTAssertEqual(itinerary.legs.count, 1)
        let leg = itinerary.legs[0]
        XCTAssertEqual(leg.tripId, "veh:12:v1")
        XCTAssertEqual(leg.mode, "TRAM")
        XCTAssertEqual(leg.routeShortName, "2")
        XCTAssertTrue(leg.realTime)
        XCTAssertEqual(leg.from.stopId, "1")
        XCTAssertEqual(leg.from.parentId, nil)
        XCTAssertEqual(leg.from.tz, "Europe/Zagreb")
        // The first stop's departure carries its 60 s delay; the last stop's estimate is used as given.
        XCTAssertEqual(leg.startTime, DateParsing.parse("2026-12-07T09:01:00Z"))
        XCTAssertEqual(leg.endTime, DateParsing.parse("2026-12-07T09:12:00Z"))
    }

    func testVehicleTripWithoutItsStationRefusesRatherThanGuessing() throws {
        let trip = Data("""
        { "found": true, "stops": [
            { "stationId": 1, "name": "A", "scheduledArrivalUtc": "2026-12-07T09:00:00Z", "scheduledDepartureUtc": "2026-12-07T09:00:00Z" },
            { "stationId": 2, "name": "B", "scheduledArrivalUtc": "2026-12-07T09:10:00Z", "scheduledDepartureUtc": "2026-12-07T09:10:00Z" }
        ] }
        """.utf8)
        XCTAssertThrowsError(try TransitGraphMapping.vehicleTrip(trip, id: "veh:1:v", stations: [:], decoder: decoder))
    }
}

import AppIntents
import CoreLocation
import SwiftUI

/// "Next departures at Marienplatz": spoken answer plus a small board.
struct NextDeparturesIntent: AppIntent {
    static var title: LocalizedStringResource = "Next departures"
    static var description = IntentDescription("Tells you the next departures at a stop.")

    @Parameter(title: "Stop")
    var stop: StopEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Next departures at \(\.$stop)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let res = try await TransitousClient.shared.departures(stopId: stop.stopId, count: 30,
                                                               radius: StopDeparturesView.stationRadius)
        let list = Array(StopTime.upcoming(res.stopTimes).prefix(4))
        var text = DepartureSpeech.sentence(list, stopName: stop.name)
        if let area = await Connectivity.shared.offlineArea {
            text = L10n.f("Offline. Times from the downloaded timetable (%@), without delays.", area.name()) + " " + text
        } else if let from = await Connectivity.shared.offlineDataFrom {
            text = L10n.f("Offline. Showing data from %@.", Fmt.time(from)) + " " + text
        }
        return .result(dialog: "\(text)", view: DeparturesSnippet(departures: list))
    }
}

enum DepartureSpeech {
    static func sentence(_ list: [StopTime], stopName: String, now: Date = .now) -> String {
        guard !list.isEmpty else { return L10n.f("No departures from %@ in the next hour.", stopName) }
        let parts = list.prefix(3).map { st -> String in
            let mins = Int(floor(st.departureTime.timeIntervalSince(now) / 60))
            let identity = st.serviceDetail ?? st.lineName
            let dest = st.shownDirection.map { L10n.f("%@ to %@", identity, $0) } ?? identity
            if st.isCancelled { return L10n.f("%@ is cancelled", dest) }
            return mins <= 0 ? L10n.f("%@ now", dest) : L10n.f("%@ in %lld min", dest, mins)
        }
        return L10n.f("At %@: %@.", stopName, parts.joined(separator: ", "))
    }
}

private struct DeparturesSnippet: View {
    let departures: [StopTime]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(departures) { st in
                HStack(spacing: 8) {
                    LineBadge(st)
                    VStack(alignment: .leading, spacing: 4) {
                        if let detail = st.serviceDetail { Text(verbatim: detail).font(.caption) }
                        DirectionLabel(direction: st.shownDirection, circular: st.isCircular)
                    }
                    Spacer()
                    Text(Fmt.time(st.departureTime, tz: st.place.tz))
                        .monospacedDigit()
                        .foregroundStyle(st.realTime ? Color.live : .primary)
                        .strikethrough(st.isCancelled)
                }
                .font(.subheadline)
            }
        }
        .padding()
    }
}

/// "Stops near me" for Shortcuts: the stations within a radius the user picks, nearest first, as
/// stops a shortcut can pass on (to "Next departures", a map, a message). Without a location it
/// looks where the device is.
struct StopsNearbyIntent: AppIntent {
    static var title: LocalizedStringResource = "Stops nearby"
    static var description = IntentDescription("Finds the stops within a radius you choose, nearest first. Pass them on to “Next departures” or use their name, distance and coordinates in your shortcut.")

    @Parameter(title: "Radius (m)", default: 500, inclusiveRange: (50, 3000))
    var radius: Int

    @Parameter(title: "Maximum number of stops", default: 10, inclusiveRange: (1, 50))
    var limit: Int

    @Parameter(title: "Location", description: "Leave empty to use where you are.")
    var location: CLPlacemark?

    static var parameterSummary: some ParameterSummary {
        Summary("Stops within \(\.$radius) m") {
            \.$limit
            \.$location
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[StopEntity]> & ProvidesDialog & ShowsSnippetView {
        let here: LatLon
        if let c = location?.location?.coordinate {
            here = LatLon(lat: c.latitude, lon: c.longitude)
        } else if let p = await OneShotLocator.locate(timeout: 10) {
            here = p
        } else {
            throw StopsNearbyError.noLocation
        }
        let stops = try await NearbyStops.load(at: here, radius: radius, limit: limit)
        let entities = stops.map {
            StopEntity(stopId: $0.stopId, name: $0.name, lat: $0.coordinate.lat, lon: $0.coordinate.lon,
                       distance: Int($0.distance.rounded()))
        }
        let text: String
        if let first = stops.first {
            text = L10n.f("Nearest stop: %@, %@ away.", first.name, Fmt.distance(meters: first.distance))
        } else {
            text = L10n.f("No stops within %@.", Fmt.distance(meters: Double(NearbyStops.clampedRadius(radius))))
        }
        return .result(value: entities, dialog: "\(text)", view: StopsNearbySnippet(stops: stops))
    }
}

enum StopsNearbyError: Error, CustomLocalizedStringResourceConvertible {
    case noLocation

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noLocation: return "Publit does not know where you are. Allow location in Settings or pass a location to the action."
        }
    }
}

private struct StopsNearbySnippet: View {
    let stops: [NearbyStop]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(stops.prefix(6), id: \.stopId) { s in
                HStack(spacing: 8) {
                    Image(systemName: ModeStyle.symbol(s.mainMode))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    Text(verbatim: s.name).lineLimit(1)
                    Spacer()
                    Text(verbatim: Fmt.distance(meters: s.distance))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .padding()
    }
}

/// "Departures near me": the next departures at the closest stop, spoken, without opening the app.
/// No stop to pick: Publit looks where you are, like the Nearby tab.
struct DeparturesNearbyIntent: AppIntent {
    static var title: LocalizedStringResource = "Departures nearby"
    static var description = IntentDescription("Tells you the next departures at the stop closest to you.")

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        guard let here = await OneShotLocator.locate(timeout: 10) else { throw StopsNearbyError.noLocation }
        guard let stop = try await NearbyStops.load(at: here, radius: 800, limit: 1).first else {
            let text = L10n.f("No stops within %@.", Fmt.distance(meters: 800))
            return .result(dialog: "\(text)", view: DeparturesSnippet(departures: []))
        }
        let res = try await TransitousClient.shared.departures(stopId: stop.stopId, count: 30,
                                                               radius: StopDeparturesView.stationRadius)
        let list = Array(StopTime.upcoming(res.stopTimes).prefix(4))
        var text = DepartureSpeech.sentence(list, stopName: stop.name)
        if let area = await Connectivity.shared.offlineArea {
            text = L10n.f("Offline. Times from the downloaded timetable (%@), without delays.", area.name()) + " " + text
        } else if let from = await Connectivity.shared.offlineDataFrom {
            text = L10n.f("Offline. Showing data from %@.", Fmt.time(from)) + " " + text
        }
        return .result(dialog: "\(text)", view: DeparturesSnippet(departures: list))
    }
}

/// "Take me home": opens Nearby with the best ways home, leaving now.
struct GoHomeIntent: AppIntent {
    static var title: LocalizedStringResource = "Route home"
    static var description = IntentDescription("Shows the best ways home from where you are, leaving now.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(DeepLink.go(.home).url)
        return .result()
    }
}

struct GoToWorkIntent: AppIntent {
    static var title: LocalizedStringResource = "Route to work"
    static var description = IntentDescription("Shows the best ways to work from where you are, leaving now.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(DeepLink.go(.work).url)
        return .result()
    }
}

/// "Route to the gym": routes from here to Home, Work, an own shortcut or any place, leaving now (#22).
struct GoToPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Route to a place"
    static var description = IntentDescription("Shows the best ways from where you are to one of your saved places, leaving now.")
    static var openAppWhenRun = true

    @Parameter(title: "Place")
    var place: ShortcutEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Route to \(\.$place)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(place.deepLink)
        return .result()
    }
}

/// "Show my ticket": opens the valid pass full screen at maximum brightness.
struct ShowTicketIntent: AppIntent {
    static var title: LocalizedStringResource = "Show ticket"
    static var description = IntentDescription("Opens your ticket full screen.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(DeepLink.ticket(nil).url)
        return .result()
    }
}

struct PublitShortcuts: AppShortcutsProvider {
    // Siri needs the app's name in every phrase; several wordings each, so "Route home with Publit",
    // "Take me home with Publit" and "Publit, way home" all work without setting anything up.
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GoHomeIntent(), phrases: [
            "Take me home with \(.applicationName)",
            "Route home in \(.applicationName)",
            "Route home with \(.applicationName)",
            "Route to home with \(.applicationName)",
            "Get me home with \(.applicationName)",
            "How do I get home with \(.applicationName)",
            "Way home with \(.applicationName)",
            "\(.applicationName) home",
        ], shortTitle: "Route home", systemImageName: "house")
        AppShortcut(intent: GoToWorkIntent(), phrases: [
            "Route to work in \(.applicationName)",
            "Route to work with \(.applicationName)",
            "Take me to work with \(.applicationName)",
            "How do I get to work with \(.applicationName)",
            "\(.applicationName) to work",
        ], shortTitle: "Route to work", systemImageName: "briefcase")
        AppShortcut(intent: GoToPlaceIntent(), phrases: [
            "Route to \(\.$place) in \(.applicationName)",
            "Take me to \(\.$place) with \(.applicationName)",
            "Route to \(\.$place) with \(.applicationName)",
            "How do I get to \(\.$place) with \(.applicationName)",
        ], shortTitle: "Route to a place", systemImageName: "star")
        AppShortcut(intent: DeparturesNearbyIntent(), phrases: [
            "Departures near me in \(.applicationName)",
            "Departures nearby in \(.applicationName)",
            "When is my next departure in \(.applicationName)",
        ], shortTitle: "Departures nearby", systemImageName: "location")
        AppShortcut(intent: NextDeparturesIntent(), phrases: [
            "Next departures in \(.applicationName)",
            "Next departures at \(\.$stop) in \(.applicationName)",
            "Departures at \(\.$stop) in \(.applicationName)",
        ], shortTitle: "Next departures", systemImageName: "tram")
        AppShortcut(intent: StopsNearbyIntent(), phrases: [
            "Stops near me in \(.applicationName)",
            "Stops nearby in \(.applicationName)",
        ], shortTitle: "Stops nearby", systemImageName: "mappin.and.ellipse")
        // "Show ticket" returns with the ticket feature (Features.tickets).
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What the map page hands over by navigating to a same-origin `/__gtapp/<kind>?…` path (or the legacy
/// `gtapp://<kind>?…`, which only a cached copy of the page sends). The rules are the MAUI app's
/// (`MapHandoffMatcher`, `RoutePrices`, `MapPage`), GetThere CLAUDE.md "One-way JavaScript→native handoff".
enum OurMapHandoff: Equatable {
    /// `journey?legs=`: the selected itinerary's legs as JSON (unescaped), for the trip screen.
    case journey(legsJSON: String)
    /// `prices?req=&keys=&itins=`: the planner's cards to price.
    case prices(OurMapPriceRequest)
    /// `stop?…`: the station star. `kind` is `dock` for a saved bike dock, otherwise `stop`.
    case stop(OurMapStopStar)
    /// `filters?state=`: the page's filter snapshot, kept in memory for the next load.
    case filters(state: String)
    /// `compare`: an old page's compare request. Cancelled; the caller decides what, if anything, opens.
    case compare
    /// `offlineboard?id=`: "Show offline schedule" on a failed board. There is no offline schedule in this app.
    case offlineBoard(stationID: String?)
    /// `report?id=&onestop=&name=`: feedback about a station.
    case report(OurMapStationReport)
    /// `session?reason=expired`: the page's data calls were refused for want of an app session.
    case session
    /// `location?reason=denied`: the locate button was refused.
    case location
    /// A same-origin sentinel this build does not know, or a payload out of the shape the page sends.
    /// It is cancelled (an uncancelled sentinel would replace the map with a 404) and nothing is done.
    case ignored(kind: String)
}

/// A station star (or a dock star) the rider tapped on the map.
struct OurMapStopStar: Equatable {
    let kind: String
    let id: String?
    let onestop: String?
    let name: String?
}

/// The feedback handoff's station.
struct OurMapStationReport: Equatable {
    let id: String?
    let onestop: String?
    let name: String?
}

/// What the web view does with a navigation. Cancelling a navigation is the handoff; the page itself stays on screen.
enum OurMapNavigationVerdict: Equatable {
    /// The map's own origin (the page, the session route, about:blank): the web view shows it.
    case allow
    /// A sentinel from the map's origin: cancel, then act on it.
    case handOff(OurMapHandoff)
    /// An https page of another site: it opens in Safari, and the web view stays on the map.
    case openInBrowser(URL)
    /// Anything else, including a sentinel from a page the app does not load.
    case cancel
}

/// Recognises the map page's handoffs. Pure (no UIKit, no network), so the tests pin the rules without a device.
struct OurMapHandoffParser {
    /// Longest journey or prices value, escaped, in characters (MAUI `MapHandoffMatcher.MaxPayloadChars`).
    static let maxPayloadChars = 256 * 1024
    /// Longest filter snapshot, escaped, in characters (MAUI `MapHandoffMatcher.MaxFilterChars`).
    static let maxFilterChars = 16 * 1024
    /// Most legs one itinerary may carry in a prices handoff (MAUI `MapHandoffMatcher.MaxLegs`).
    static let maxLegs = 50
    /// Most itineraries a prices handoff may carry (MAUI `MapHandoffMatcher.MaxItineraries`).
    static let maxItineraries = 20
    /// The highest card key: the page numbers its cards 0 to 19 (MAUI `RoutePricesRequest.MaxKey`).
    static let maxKey = 19

    private static let marker = "/__gtapp/"
    private static let legacyScheme = "gtapp://"

    /// The origin the map is loaded from (`AppConfig.mapBaseURL`). Only a sentinel from it is trusted.
    let trustedOrigin: URL

    /// What the web view does with `url`. The map's own pages are allowed; a sentinel is always cancelled.
    func verdict(for url: URL) -> OurMapNavigationVerdict {
        if let handoff = parse(url) { return .handOff(handoff) }
        if Self.isSentinelPath(url.absoluteString) { return .cancel }
        if url.scheme?.lowercased() == "about" { return .allow }
        if Self.sameOrigin(url, trustedOrigin) { return .allow }
        if url.scheme?.lowercased() == "https" { return .openInBrowser(url) }
        return .cancel
    }

    /// The handoff `url` is, or nil when it is not a sentinel from the map's origin (or the legacy scheme).
    func parse(_ url: URL) -> OurMapHandoff? {
        let (rawPath, rawQuery) = Self.split(url.absoluteString)
        let path = Self.trimTrailingSlashes(rawPath)

        let kind: String
        if path.lowercased().hasPrefix(Self.legacyScheme) {
            // gtapp://kind: the kind is the authority. Only a cached copy of the page sends it, and it has no origin to check.
            kind = String(path.dropFirst(Self.legacyScheme.count))
        } else {
            guard let range = path.range(of: Self.marker, options: [.caseInsensitive, .backwards]) else { return nil }
            guard Self.sameOrigin(url, trustedOrigin) else { return nil }
            kind = String(path[range.upperBound...])
        }
        guard !kind.isEmpty, !kind.contains("/") else { return nil }

        let query = OurMapQuery(rawQuery)
        switch kind.lowercased() {
        case "journey":
            guard let legs = query.rawValue("legs"), legs.count <= Self.maxPayloadChars,
                  let json = query.value("legs")
            else { return .ignored(kind: kind) }
            return .journey(legsJSON: json)

        case "prices":
            guard let req = query.value("req"), let keys = query.value("keys"), let itins = query.value("itins"),
                  (query.rawValue("itins") ?? "").count <= Self.maxPayloadChars,
                  let request = Self.pricesRequest(req: req, keys: keys, itinsJSON: itins)
            else { return .ignored(kind: kind) }
            return .prices(request)

        case "stop":
            return .stop(OurMapStopStar(
                kind: query.value("kind") ?? "stop",
                id: query.value("id"),
                onestop: query.value("onestop"),
                name: query.value("name")))

        case "filters":
            guard let raw = query.rawValue("state"), raw.count <= Self.maxFilterChars,
                  let state = query.value("state")
            else { return .ignored(kind: kind) }
            return .filters(state: state)

        case "compare":
            return .compare

        case "offlineboard":
            return .offlineBoard(stationID: query.value("id"))

        case "report":
            return .report(OurMapStationReport(id: query.value("id"), onestop: query.value("onestop"), name: query.value("name")))

        case "session":
            return .session

        case "location":
            return .location

        default:
            return .ignored(kind: kind)
        }
    }

    /// Reads a prices request the way MAUI's `RoutePricesRequest.TryParse` does. Nil for anything outside the
    /// shape the page sends: a request id of 1 to 40 lowercase letters, digits or hyphens; keys that are distinct
    /// integers from 0 to `maxKey`, one per itinerary; 1 to `maxItineraries` itineraries of 1 to `maxLegs` legs
    /// each; leg times and coordinates present. Times become UTC instants, as the server reads them.
    static func pricesRequest(req: String, keys: String, itinsJSON: String) -> OurMapPriceRequest? {
        guard req.range(of: "^[a-z0-9-]{1,40}$", options: .regularExpression) != nil else { return nil }

        var parsedKeys: [Int] = []
        for part in keys.split(separator: ",", omittingEmptySubsequences: false) {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let key = Int(part),
                  (0...maxKey).contains(key), !parsedKeys.contains(key)
            else { return nil }
            parsedKeys.append(key)
        }
        guard !parsedKeys.isEmpty, parsedKeys.count <= maxItineraries else { return nil }

        guard let data = itinsJSON.data(using: .utf8),
              let rawItineraries = try? JSONDecoder().decode([[OurMapRawLeg]].self, from: data),
              rawItineraries.count == parsedKeys.count
        else { return nil }

        var itineraries: [[OurMapPriceLeg]] = []
        for rawLegs in rawItineraries {
            guard !rawLegs.isEmpty, rawLegs.count <= maxLegs else { return nil }
            var legs: [OurMapPriceLeg] = []
            for rawLeg in rawLegs {
                guard let leg = OurMapPriceLeg(rawLeg) else { return nil }
                legs.append(leg)
            }
            itineraries.append(legs)
        }
        return OurMapPriceRequest(req: req, keys: parsedKeys, itineraries: itineraries)
    }

    /// True for a navigation whose path carries the sentinel marker. Such a navigation is always cancelled.
    static func isSentinelPath(_ raw: String) -> Bool {
        let (path, _) = split(raw)
        return path.range(of: marker, options: .caseInsensitive) != nil || path.lowercased().hasPrefix(legacyScheme)
    }

    /// Same scheme, host and port (https 443 and http 80 by default).
    static func sameOrigin(_ url: URL, _ base: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == base.scheme?.lowercased(),
              let host = url.host?.lowercased(), host == base.host?.lowercased()
        else { return false }
        return port(of: url) == port(of: base)
    }

    private static func port(of url: URL) -> Int? {
        if let port = url.port { return port }
        switch url.scheme?.lowercased() {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }

    /// The path and the query of a raw URL, with the fragment dropped (the page's own cut, as MAUI's matcher does).
    private static func split(_ raw: String) -> (path: String, query: String) {
        var rest = Substring(raw)
        if let hash = rest.firstIndex(of: "#") { rest = rest[..<hash] }
        guard let question = rest.firstIndex(of: "?") else { return (String(rest), "") }
        return (String(rest[..<question]), String(rest[rest.index(after: question)...]))
    }

    private static func trimTrailingSlashes(_ path: String) -> String {
        var trimmed = path
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }
}

/// A query string, read the way the app reads the page's values: keys compared case-insensitively, the first
/// value wins, and `+` is not a space (the page escapes with `encodeURIComponent`).
struct OurMapQuery {
    private let raw: [String: String]

    init(_ query: String) {
        var values: [String: String] = [:]
        for part in query.split(separator: "&", omittingEmptySubsequences: true) {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let key = String(part[..<equals]).lowercased()
            if values[key] == nil {
                values[key] = String(part[part.index(after: equals)...])
            }
        }
        raw = values
    }

    /// The value as the page escaped it, or nil when absent. Size checks read this, before any unescaping.
    func rawValue(_ key: String) -> String? { raw[key.lowercased()] }

    /// The unescaped value, or nil when absent.
    func value(_ key: String) -> String? {
        raw[key.lowercased()].map { $0.removingPercentEncoding ?? $0 }
    }
}

/// A prices request, as the page sent it and the parser checked it.
struct OurMapPriceRequest: Equatable {
    /// The page's request id; the page drops an answer whose id is not its current one.
    let req: String
    /// One card key per itinerary, aligned by index with `itineraries`.
    let keys: [Int]
    let itineraries: [[OurMapPriceLeg]]
}

/// One leg as the server's price request takes it (`PriceLegDto`, camelCase). Nil fields are left out of the JSON.
/// Times are UTC, written as ISO 8601 with a Z, because the server reads them as instants.
struct OurMapPriceLeg: Encodable, Equatable {
    let operatorGlobalId: String?
    let mode: String
    let isTransit: Bool
    let startTime: String
    let endTime: String
    let scheduledStartTime: String?
    let scheduledEndTime: String?
    let tripShortName: String?
    let fromLat: Double
    let fromLon: Double
    let toLat: Double
    let toLon: Double
    let routeShortName: String?
    let routeLongName: String?
    let fromName: String?
    let toName: String?
    let fromStopName: String?
    let toStopName: String?
    let fromStationGlobalId: String?
    let toStationGlobalId: String?
    let fromCountry: String?
    let toCountry: String?
    let fromTimeZone: String?
    let toTimeZone: String?

    /// Nil when a time or a coordinate is missing or unreadable: the whole request is then refused.
    init?(_ raw: OurMapRawLeg) {
        guard let rawStart = raw.startTime, let rawEnd = raw.endTime,
              let start = OurMapTime.date(rawStart), let end = OurMapTime.date(rawEnd),
              let fromLat = raw.fromLat, let fromLon = raw.fromLon, let toLat = raw.toLat, let toLon = raw.toLon
        else { return nil }

        var scheduledStart: String?
        if let text = raw.scheduledStartTime {
            guard let date = OurMapTime.date(text) else { return nil }
            scheduledStart = OurMapTime.utcString(date)
        }
        var scheduledEnd: String?
        if let text = raw.scheduledEndTime {
            guard let date = OurMapTime.date(text) else { return nil }
            scheduledEnd = OurMapTime.utcString(date)
        }

        operatorGlobalId = raw.operatorGlobalId
        mode = raw.mode ?? ""
        isTransit = raw.isTransit ?? false
        startTime = OurMapTime.utcString(start)
        endTime = OurMapTime.utcString(end)
        scheduledStartTime = scheduledStart
        scheduledEndTime = scheduledEnd
        tripShortName = raw.tripShortName
        self.fromLat = fromLat
        self.fromLon = fromLon
        self.toLat = toLat
        self.toLon = toLon
        routeShortName = raw.routeShortName
        routeLongName = raw.routeLongName
        fromName = raw.fromName
        toName = raw.toName
        fromStopName = raw.fromStopName
        toStopName = raw.toStopName
        fromStationGlobalId = raw.fromStationGlobalId
        toStationGlobalId = raw.toStationGlobalId
        fromCountry = raw.fromCountry
        toCountry = raw.toCountry
        fromTimeZone = raw.fromTimeZone
        toTimeZone = raw.toTimeZone
    }
}

/// One leg as the page's `compactLegList` writes it (planner.js). Only the fields a price needs are read.
struct OurMapRawLeg: Decodable {
    let operatorGlobalId: String?
    let mode: String?
    let isTransit: Bool?
    let startTime: String?
    let endTime: String?
    let scheduledStartTime: String?
    let scheduledEndTime: String?
    let tripShortName: String?
    let fromLat: Double?
    let fromLon: Double?
    let toLat: Double?
    let toLon: Double?
    let routeShortName: String?
    let routeLongName: String?
    let fromName: String?
    let toName: String?
    let fromStopName: String?
    let toStopName: String?
    let fromStationGlobalId: String?
    let toStationGlobalId: String?
    let fromCountry: String?
    let toCountry: String?
    let fromTimeZone: String?
    let toTimeZone: String?
}

/// The prices the page asks for: the request, the server's answer summarised for the page, and the one script
/// that hands the answer back (`gtSetPrices`, the only script the app runs in the page).
enum OurMapPrices {
    struct Total: Codable, Equatable {
        let currency: String
        let amount: Double
    }

    /// One card's answer: totals per currency, the parts with no price, the parts whose live check failed,
    /// and whether the whole request failed (so the page offers Retry).
    struct Item: Codable, Equatable {
        let key: Int
        let totals: [Total]
        let unknown: Int
        let unchecked: Int
        let failed: Bool
    }

    struct Answer: Codable, Equatable {
        let req: String
        let results: [Item]
    }

    /// One route's `fares/price` answer (`JourneyPriceResponse`); only the fields the page needs are read.
    struct Response: Decodable {
        let totals: [Total]?
        let tickets: [Ticket]?
        let unknownPriceCount: Int?
    }

    struct Ticket: Decodable {
        let priceState: String?
    }

    private struct Journey: Encodable {
        let legs: [OurMapPriceLeg]
    }

    private struct Body: Encodable {
        let journeys: [Journey]
    }

    /// `TicketPriceStates.LookupFailed`.
    static let lookupFailed = "LookupFailed"

    /// Prices every route of `request` in one call: `shop/price-routes` for a signed-in rider (live seller
    /// prices), `fares/price-many` otherwise. A failed call, or an answer that does not match the routes asked
    /// for, answers every card as failed. Never a price from anywhere else.
    static func answer(for request: OurMapPriceRequest, signedIn: Bool) async -> Answer {
        let body = Body(journeys: request.itineraries.map { Journey(legs: $0) })
        let path = signedIn ? "shop/price-routes" : "fares/price-many"
        do {
            let responses: [Response] = try await SherlaneClient.shared.post(path, body: body)
            guard responses.count == request.keys.count else { return failed(request) }
            let results = zip(request.keys, responses).map { pair in item(key: pair.0, response: pair.1) }
            return Answer(req: request.req, results: results)
        } catch {
            return failed(request)
        }
    }

    /// One card's summary. A failed live check is `unchecked` and is taken out of `unknown`, as MAUI's `RoutePrices.Summarize` does.
    static func item(key: Int, response: Response) -> Item {
        let unchecked = (response.tickets ?? []).filter { $0.priceState == lookupFailed }.count
        let totals = response.totals ?? []
        guard totals.allSatisfy(isWellFormed) else {
            return Item(key: key, totals: [], unknown: 0, unchecked: 0, failed: true)
        }
        return Item(key: key, totals: totals, unknown: max(0, (response.unknownPriceCount ?? 0) - unchecked), unchecked: unchecked, failed: false)
    }

    static func failed(_ request: OurMapPriceRequest) -> Answer {
        Answer(req: request.req, results: request.keys.map { Item(key: $0, totals: [], unknown: 0, unchecked: 0, failed: true) })
    }

    /// The script that delivers the answer. The JSON carries only the request id, keys, totals and counts.
    static func script(for answer: Answer) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(answer), let json = String(data: data, encoding: .utf8) else { return nil }
        return "window.gtSetPrices&&window.gtSetPrices(" + json + ")"
    }

    private static func isWellFormed(_ total: Total) -> Bool {
        total.currency.count == 3
            && total.currency.allSatisfy { $0 >= "A" && $0 <= "Z" }
            && total.amount.isFinite
    }
}

/// The session-refresh limit: the page's data calls can be refused for want of a session, and each refusal asks the
/// app for a new one. At most `maxRefreshes` in `window`; after that the map shows its error with Retry, never a loop
/// (MAUI `MapSessionRefreshGuard`).
struct OurMapRefreshGuard {
    static let maxRefreshes = 2
    static let window: TimeInterval = 60

    private var recent: [Date] = []

    /// True when one more refresh may start now (and counts it); false when the limit is reached.
    mutating func tryBegin(now: Date) -> Bool {
        recent.removeAll { now.timeIntervalSince($0) >= Self.window }
        guard recent.count < Self.maxRefreshes else { return false }
        recent.append(now)
        return true
    }

    /// The rider pressed Retry: a fresh start, not a loop.
    mutating func reset() {
        recent.removeAll()
    }
}

/// ISO 8601 times, as the page writes them (with an offset) and as the server reads them (UTC with a Z).
enum OurMapTime {
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let whole: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let utc: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return formatter
    }()

    static func date(_ text: String) -> Date? {
        fractional.date(from: text) ?? whole.date(from: text)
    }

    static func utcString(_ date: Date) -> String {
        utc.string(from: date)
    }
}

/// The map's own planner prefill: from and to, with their labels. Coordinates are checked before they go in the URL.
struct OurMapPlan: Equatable {
    var fromLat: Double
    var fromLon: Double
    var fromLabel: String
    var toLat: Double
    var toLon: Double
    var toLabel: String
    /// The first leg's start on its origin's wall clock, `yyyy-MM-ddTHH:mm` (offsetless). Nil to plan from now.
    var departAtLocal: String? = nil
    /// The planner trip ids of the route's transit legs, in order. Nil when any is missing.
    var pickTripIDs: [String]? = nil

    var isValid: Bool {
        [fromLat, toLat].allSatisfy { $0.isFinite && (-90...90).contains($0) }
            && [fromLon, toLon].allSatisfy { $0.isFinite && (-180...180).contains($0) }
    }
}

/// Everything that decides which page the web view loads. A change to it loads the page again (`.task(id:)`).
struct OurMapRequest: Equatable {
    var plan: OurMapPlan?
    var flaggedStopIDs: [String]
    var savedTripFragment: String?
}

/// Builds the map's URLs the way the MAUI app did (`ApiEndpoints.MapPageUrlForBase`, `WebSessionUrl`, `WithPlan`).
enum OurMapURL {
    /// RFC 3986 unreserved characters: what .NET's `Uri.EscapeDataString` leaves alone.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    /// `/map/public.html?…`, the page and its query. `host=app` says the app is hosting it, `askloc=1` and `prices=1`
    /// say this build handles those handoffs. Nothing else is sent to the page.
    static func pagePath(lang: String, flaggedStopIDs: [String], filters: String?, plan: OurMapPlan?) -> String {
        var parts = ["lang=\(escape(lang))", "host=app", "askloc=1", "prices=1"]
        let ids = flaggedStopIDs.filter { !$0.isEmpty }
        if !ids.isEmpty {
            parts.append("flagged=\(escape(ids.joined(separator: ",")))")
        }
        if let filters, !filters.isEmpty {
            parts.append("filters=\(escape(filters))")
        }
        if let plan, plan.isValid {
            parts += planParts(plan)
        }
        return "/map/public.html?" + parts.joined(separator: "&")
    }

    /// `app/session/web?ticket=…&next=<page>`, plus the saved trip's fragment after it (a browser keeps a fragment
    /// through the redirect). Nil when the base is not https, or the ticket is empty.
    static func webSession(base: URL, ticket: String, pagePath: String, fragment: String?) -> URL? {
        guard !ticket.isEmpty, base.scheme?.lowercased() == "https", let host = base.host else { return nil }
        let port = base.port.map { ":\($0)" } ?? ""
        var text = "https://\(host)\(port)/app/session/web?ticket=\(escape(ticket))&next=\(escape(pagePath))"
        if let fragment, fragment.hasPrefix("#gttrip=") {
            text += fragment
        }
        return URL(string: text)
    }

    private static func planParts(_ plan: OurMapPlan) -> [String] {
        var parts = [
            "planfrom=\(coordinate(plan.fromLat, plan.fromLon))",
            "planfromlabel=\(escape(plan.fromLabel))",
            "planto=\(coordinate(plan.toLat, plan.toLon))",
            "plantolabel=\(escape(plan.toLabel))",
        ]
        if let departAt = plan.departAtLocal,
           departAt.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$", options: .regularExpression) != nil {
            parts.append("planat=\(departAt)")
        }
        if let pick = pickValue(plan.pickTripIDs) {
            parts.append("planpick=\(pick)")
        }
        return parts
    }

    private static func coordinate(_ lat: Double, _ lon: Double) -> String {
        String(format: "%.6f,%.6f", lat, lon)
    }

    /// The trip ids escaped and comma-joined, or nil to leave the parameter out: none, any empty or with a comma,
    /// more than 12, or longer than 1500 characters. The page then says so.
    private static func pickValue(_ ids: [String]?) -> String? {
        guard let ids, !ids.isEmpty, ids.count <= 12 else { return nil }
        guard ids.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.contains(",") }) else { return nil }
        let joined = ids.map { escape($0) }.joined(separator: ",")
        return joined.count <= 1500 ? joined : nil
    }
}

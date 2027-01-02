// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Publit account: the same one as on tickets.publit.eu (e-mail and password, Google, Apple).
/// Optional: the app works the same without it. With it, tickets bought in Publit are in the account
/// (also on the website and on another phone), and, when switched on, saved places and routes too.
/// This file holds what does not need iOS (wire format, client, the mapping for sync), so it is tested on Linux.
enum PublitAccount {
    /// The ticket service, from Info.plist (`PublitAccountURL`), else Publit's own.
    static var baseURL: URL {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "PublitAccountURL") as? String)?.trimmingCharacters(in: .whitespaces)
        if let raw, !raw.hasPrefix("$("), let url = URL(string: raw), url.scheme == "https", url.host?.isEmpty == false { return url }
        return URL(string: "https://tickets.publit.eu")!
    }

    /// The account page on the website (tickets, saved routes and places, settings).
    static var webAccountURL: URL { URL(string: baseURL.absoluteString + "/#/konto")! }
    static var webForgotURL: URL { URL(string: baseURL.absoluteString + "/#/vergessen")! }

    /// Where the app signs in: only the website's sign-in, which then hands a one-time code back to `publit://auth/oidc`
    /// (POST /v1/auth/app/handoff in Publit-core). `bind` is the SHA-256 (hex) of a secret only the app keeps.
    static func webSignInURL(bind: String, register: Bool = false, language: String = "en") -> URL {
        URL(string: baseURL.absoluteString + "/?app=\(bind)&lang=\(language == "de" ? "de" : "en")#/\(register ? "registrieren" : "anmelden")")!
    }

    /// The way back into the app after a sign-in or a payment in the browser sheet.
    static let callbackScheme = "publit"
}

// MARK: - Wire format (Publit-core, /v1/auth and /v1/account)

struct AccountUser: Codable, Hashable, Sendable {
    let id: String
    var email: String?
    var name: String?
    var emailVerified: Bool?

    /// What the app shows: the name, else the address.
    var shownName: String { (name?.isEmpty == false ? name : nil) ?? email ?? "" }
}

struct AccountSecurity: Codable, Hashable, Sendable {
    struct Identity: Codable, Hashable, Sendable {
        let provider: String
        let email: String?
    }
    var password: Bool
    var identities: [Identity]?
}

/// Signing in ends in a session, or with two-factor switched on in a ticket that a code turns into one.
struct AccountSignIn: Decodable, Sendable {
    let token: String?
    let user: AccountUser?
    let mfa: Bool?
    let ticket: String?
}

struct AccountMe: Decodable, Sendable {
    let user: AccountUser
    let security: AccountSecurity?
}

/// Text the service sends in German and English; other languages show the English one.
struct TwoLanguages: Codable, Hashable, Sendable {
    let de: String?
    let en: String?

    var text: String {
        let german = Locale.current.language.languageCode?.identifier == "de"
        return (german ? de : en) ?? en ?? de ?? ""
    }
}

struct AccountTicket: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let token: String
    let status: String
    let productId: String
    let name: TwoLanguages
    let `operator`: String
    let validFrom: Date
    let validUntil: Date
    let amount: Int?
    let currency: String?
    /// The code has to be shown live by the phone it is bound to (no screenshots).
    let live: Bool?
    /// What the checking device reads, and how it is drawn.
    let code: String?
    let format: String?
    let symbology: String?
    let description: TwoLanguages?

    var test: Bool? = nil
    var isRevoked: Bool { status == "revoked" }
    func isCurrent(at now: Date = .now) -> Bool { status == "valid" && validUntil >= now }

    /// The phone key named inside the signed ticket (`dk`), when it is bound to one.
    var deviceKey: String? { LiveTicketCode.deviceKey(inToken: token) }
}

struct AccountTicketEntry: Codable, Hashable, Sendable, Identifiable {
    let orderId: String
    let secret: String
    let ticket: AccountTicket
    var id: String { ticket.id }
}

struct AccountTicketList: Decodable, Sendable {
    let tickets: [AccountTicketEntry]
}

struct MovedTicket: Decodable, Sendable {
    let ticket: AccountTicket
}

// MARK: Buying

struct TicketPrice: Codable, Hashable, Sendable {
    let amount: Int
    let currency: String
}

struct OfferStop: Codable, Hashable, Sendable {
    let id: String?
    let name: String?
}

/// The cheapest ticket on sale for a ride (POST /v1/coverage).
struct TicketOffer: Codable, Hashable, Sendable, Identifiable {
    struct Between: Codable, Hashable, Sendable {
        let from: OfferStop
        let to: OfferStop
    }
    let productId: String
    let name: TwoLanguages
    let `operator`: String
    let price: TicketPrice
    let od: Between?
    var id: String { productId + (od.map { "\($0.from.id ?? $0.from.name ?? "")>\($0.to.id ?? $0.to.name ?? "")" } ?? "") }
}

struct CoverageAnswer: Decodable, Sendable {
    struct Journey: Decodable, Sendable {
        struct Coverage: Decodable, Sendable {
            struct LegCover: Decodable, Sendable {
                let index: Int
                let offer: TicketOffer?
            }
            let legs: [LegCover]
            let extra: TicketPrice?
        }
        let index: Int
        let coverage: Coverage?
    }
    let journeys: [Journey]
}

/// What a ticket needs before it can be bought (GET /v1/products/{id}).
struct TicketProduct: Decodable, Sendable {
    struct Validity: Decodable, Sendable {
        struct Time: Decodable, Sendable { let type: String? }
        let time: Time?
        let group: AnyGroup?
        struct AnyGroup: Decodable, Sendable { let max: Int? }
    }
    let id: String
    let name: TwoLanguages
    let price: TicketPrice
    /// "purchase" (starts when bought) or "chosen".
    let start: String?
    let needs: [String]
    let validity: Validity?
    let description: TwoLanguages?

    var needsHolder: Bool { needs.contains("holder") }
    var needsRoute: Bool { needs.contains("od") }
    var isGroup: Bool { validity?.group != nil }
    var wholeDays: Bool { validity?.time?.type == "calendar" }
}

struct ProductAnswer: Decodable, Sendable { let product: TicketProduct }

struct OrderRequest: Encodable, Sendable {
    struct Holder: Encodable, Sendable { let name: String; let birthYear: Int }
    struct Stop: Encodable, Sendable { let id: String?; let name: String? }
    struct Between: Encodable, Sendable { let from: Stop; let to: Stop }
    let productId: String
    let travellers: Int
    let start: Date?
    let od: Between?
    let holder: Holder?
    let deviceKey: String?
    let locale: String
    let app = true
}

struct OrderAnswer: Decodable, Sendable {
    struct Order: Decodable, Sendable {
        let id: String
        let secret: String
        let amount: Int
        let currency: String
    }
    struct Payment: Decodable, Sendable {
        /// "stripe", "demo" or "free".
        let kind: String
        let url: URL?
    }
    let order: Order
    let payment: Payment
}

struct PaidAnswer: Decodable, Sendable {
    let ticket: AccountTicket
}

// MARK: Sync of saved places and routes

struct SyncPoint: Codable, Hashable, Sendable {
    var name: String?
    var address: String?
    var stopId: String?
    var lat: Double?
    var lon: Double?
}

struct SyncPlace: Codable, Hashable, Sendable, Identifiable {
    let id: String
    var name: String
    var address: String?
    var lat: Double
    var lon: Double
    var stopId: String? = nil
    /// "home", "work", "stop" or "place".
    var kind: String
    var updatedAt: Date?
    var device: String?
}

struct SyncLeg: Codable, Hashable, Sendable {
    var mode: String
    var line: String?
    var color: String?
    var `operator`: String?
    var headsign: String?
    var from: SyncPoint?
    var to: SyncPoint?
    var departure: Date?
    var arrival: Date?
}

struct SyncRoute: Codable, Hashable, Sendable, Identifiable {
    let id: String
    var name: String?
    var from: SyncPoint
    var to: SyncPoint
    var departure: Date?
    var arrival: Date?
    var duration: Int?
    var transfers: Int?
    var legs: [SyncLeg]?
    var updatedAt: Date?
    var device: String?
}

struct SyncRemoval: Codable, Hashable, Sendable {
    let id: String
    let at: Date
}

struct SyncUpload: Encodable, Sendable {
    let places: [SyncPlace]
    let routes: [SyncRoute]
    let removed: [SyncRemoval]
}

struct SyncState: Decodable, Sendable {
    let enabled: Bool
    let updatedAt: Date?
    let places: [SyncPlace]
    let routes: [SyncRoute]
    var removed: [SyncRemoval]? = nil
}

struct SyncAnswer: Decodable, Sendable { let sync: SyncState }

/// Saved places, connections and trips as the account keeps them, in both directions. The ids come from what an
/// item is (a stop, or a place rounded to about 10 m, plus Home or Work), not from how a phone stores it, so the same
/// place saved on an iPhone and on an Android phone is one entry. `sent` remembers per id a fingerprint of the item
/// and when it last changed ("fingerprint@seconds"): unchanged items are not sent again, and an edit made on another
/// phone wins only when it is newer.
enum AccountSyncMapper {
    private static func sha(_ s: String) -> String { String(SHA1.hex(Data(s.utf8)).prefix(20)) }
    static func coordKey(_ lat: Double, _ lon: Double) -> String {
        String(format: "%.4f,%.4f", locale: Locale(identifier: "en_US_POSIX"), lat, lon)
    }
    static func placeId(_ p: SavedPlace) -> String {
        "place-" + sha((p.role?.rawValue ?? "") + "|" + (p.stopId ?? coordKey(p.lat, p.lon)))
    }
    static func connectionId(_ c: SavedConnection) -> String {
        "conn-" + sha(coordKey(c.from.lat, c.from.lon) + ">" + coordKey(c.to.lat, c.to.lon))
    }
    static func tripId(_ t: SavedTrip) -> String {
        let clean = t.id.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return "trip-" + (clean.isEmpty ? sha(t.id) : String(clean.prefix(60)))
    }

    static func place(_ p: SavedPlace, device: String?) -> SyncPlace {
        let kind: String = switch p.role {
        case .home: "home"
        case .work: "work"
        case nil: p.isStop ? "stop" : "place"
        }
        return SyncPlace(id: placeId(p), name: p.name, address: p.subtitle, lat: p.lat, lon: p.lon, stopId: p.stopId,
                         kind: kind, updatedAt: nil, device: device)
    }

    static func point(_ p: SavedPlace) -> SyncPoint {
        SyncPoint(name: p.name, address: p.subtitle, stopId: p.stopId, lat: p.lat, lon: p.lon)
    }

    static func connection(_ c: SavedConnection, device: String?) -> SyncRoute {
        SyncRoute(id: connectionId(c), name: nil, from: point(c.from), to: point(c.to), device: device)
    }

    static func trip(_ t: SavedTrip, device: String?) -> SyncRoute {
        let it = t.itinerary
        let legs = it.legs.map { l in
            SyncLeg(mode: l.mode, line: l.isTransit ? (l.routeShortName ?? l.displayName) : nil, color: l.routeColor,
                    operator: l.agencyName, headsign: l.headsign,
                    from: SyncPoint(name: l.from.name, stopId: l.from.stopId, lat: l.from.lat, lon: l.from.lon),
                    to: SyncPoint(name: l.to.name, stopId: l.to.stopId, lat: l.to.lat, lon: l.to.lon),
                    departure: l.startTime, arrival: l.endTime)
        }
        let first = it.legs.first?.from
        let last = it.legs.last?.to
        return SyncRoute(id: tripId(t), name: nil,
                         from: SyncPoint(name: t.fromName, stopId: first?.stopId, lat: first?.lat, lon: first?.lon),
                         to: SyncPoint(name: t.toName, stopId: last?.stopId, lat: last?.lat, lon: last?.lon),
                         departure: it.startTime, arrival: it.endTime, duration: it.duration, transfers: it.transfers,
                         legs: Array(legs.prefix(30)), device: device)
    }

    // Fingerprints leave out the device and the time, so an item reads the same from every phone.
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    static func print(_ p: SyncPlace) -> String {
        var q = p; q.device = nil; q.updatedAt = nil
        return SHA1.hex((try? encoder.encode(q)) ?? Data())
    }
    static func print(_ r: SyncRoute) -> String {
        var q = r; q.device = nil; q.updatedAt = nil
        return SHA1.hex((try? encoder.encode(q)) ?? Data())
    }
    static func stamp(_ entry: String?) -> Date? {
        guard let entry, let at = entry.split(separator: "@").last.flatMap({ Double($0) }) else { return nil }
        return Date(timeIntervalSince1970: at)
    }
    private static func entry(_ print: String, _ at: Date) -> String { "\(print)@\(at.timeIntervalSince1970)" }

    /// What this phone sends: only items that are new or changed since `previous`, and what is gone since then.
    static func upload(places: [SavedPlace], connections: [SavedConnection], trips: [SavedTrip], device: String,
                       previous: [String: String], now: Date = .now) -> (upload: SyncUpload, sent: [String: String]) {
        var sent: [String: String] = [:]
        func at(_ id: String, _ fp: String) -> Date {
            if let old = previous[id], old.hasPrefix(fp + "@"), let t = stamp(old) { return t }
            return now
        }
        var outPlaces: [SyncPlace] = []
        for p in places {
            var item = place(p, device: device)
            guard sent[item.id] == nil else { continue } // the same place saved twice is one entry
            let fp = print(item)
            item.updatedAt = at(item.id, fp)
            sent[item.id] = entry(fp, item.updatedAt!)
            if previous[item.id] != sent[item.id] { outPlaces.append(item) }
        }
        var outRoutes: [SyncRoute] = []
        for var item in connections.map({ connection($0, device: device) }) + trips.map({ trip($0, device: device) }) {
            guard sent[item.id] == nil else { continue }
            let fp = print(item)
            item.updatedAt = at(item.id, fp)
            sent[item.id] = entry(fp, item.updatedAt!)
            if previous[item.id] != sent[item.id] { outRoutes.append(item) }
        }
        let removed = previous.keys.filter { sent[$0] == nil }.sorted().map { SyncRemoval(id: $0, at: now) }
        return (SyncUpload(places: Array(outPlaces.prefix(500)), routes: Array(outRoutes.prefix(500)), removed: removed), sent)
    }

    struct Download {
        var places: [SavedPlace]
        var connections: [SavedConnection]
        var trips: [SavedTrip]
        var sent: [String: String]
        var changed = false
    }

    /// What another phone (or the website) changed since the last sync, applied to this phone's lists: new items come
    /// in, newer edits replace older ones, and what was deleted there goes here too. An item deleted on this phone
    /// since the last sync is not brought back; that deletion is sent with the next upload.
    static func download(_ remote: SyncState, places: [SavedPlace], connections: [SavedConnection], trips: [SavedTrip],
                         previous: [String: String]) -> Download {
        var out = Download(places: [], connections: [], trips: [], sent: previous)
        let gone = Dictionary((remote.removed ?? []).map { ($0.id, $0.at) }, uniquingKeysWith: { max($0, $1) })
        func deletedThere(_ id: String) -> Bool {
            guard let at = gone[id], let mine = stamp(previous[id]) else { return false }
            return at >= mine
        }
        func newerThere(_ id: String, _ when: Date?) -> Bool {
            guard let when, let mine = stamp(previous[id]) else { return false }
            return when > mine
        }

        // Places
        let remotePlaces = Dictionary(remote.places.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in places {
            let id = placeId(p)
            if let r = remotePlaces[id] {
                if newerThere(id, r.updatedAt), print(r) != print(place(p, device: nil)) {
                    var q = p
                    q.name = r.name
                    q.subtitle = r.address
                    out.places.append(q)
                    out.sent[id] = entry(print(place(q, device: nil)), r.updatedAt!)
                    out.changed = true
                    continue
                }
            } else if deletedThere(id) {
                out.sent[id] = nil
                out.changed = true
                continue
            }
            out.places.append(p)
        }
        let localPlaceIds = Set(out.places.map(placeId))
        for r in remote.places where !localPlaceIds.contains(r.id) && previous[r.id] == nil {
            let role: PlaceRole? = r.kind == "home" ? .home : r.kind == "work" ? .work : nil
            if let role, let i = out.places.firstIndex(where: { $0.role == role }) {
                // Home or Work set on two phones: the later one counts.
                guard let when = r.updatedAt, when > (stamp(previous[placeId(out.places[i])]) ?? .distantFuture) else { continue }
                out.places[i].role = nil
            }
            var q = SavedPlace(id: r.stopId ?? "sync:" + r.id, name: r.name, subtitle: r.address, lat: r.lat, lon: r.lon, stopId: r.stopId)
            q.role = role
            if out.places.contains(where: { $0.id == q.id }) { q.id = "sync:" + r.id }
            guard placeId(q) == r.id else { continue }
            out.places.append(q)
            out.sent[r.id] = entry(print(place(q, device: nil)), r.updatedAt ?? .now)
            out.changed = true
        }

        // Connections and trips
        let remoteRoutes = Dictionary(remote.routes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for c in connections {
            let id = connectionId(c)
            if let r = remoteRoutes[id] {
                if newerThere(id, r.updatedAt), print(r) != print(connection(c, device: nil)), let q = connection(from: r) {
                    out.connections.append(q)
                    out.sent[id] = entry(print(connection(q, device: nil)), r.updatedAt!)
                    out.changed = true
                    continue
                }
            } else if deletedThere(id) {
                out.sent[id] = nil
                out.changed = true
                continue
            }
            out.connections.append(c)
        }
        for t in trips {
            let id = tripId(t)
            if remoteRoutes[id] == nil, deletedThere(id) {
                out.sent[id] = nil
                out.changed = true
                continue
            }
            out.trips.append(t)
        }
        let localRouteIds = Set(out.connections.map(connectionId) + out.trips.map(tripId))
        for r in remote.routes where !localRouteIds.contains(r.id) && previous[r.id] == nil {
            if r.id.hasPrefix("conn-"), let c = connection(from: r), connectionId(c) == r.id {
                out.connections.append(c)
                out.sent[r.id] = entry(print(connection(c, device: nil)), r.updatedAt ?? .now)
                out.changed = true
            } else if r.id.hasPrefix("trip-"), let t = trip(from: r), tripId(t) == r.id {
                out.trips.append(t)
                out.sent[r.id] = entry(print(trip(t, device: nil)), r.updatedAt ?? .now)
                out.changed = true
            }
        }
        return out
    }

    private static func savedPlace(_ p: SyncPoint) -> SavedPlace? {
        guard let lat = p.lat, let lon = p.lon else { return nil }
        let name = p.name ?? coordKey(lat, lon)
        return SavedPlace(id: p.stopId ?? coordKey(lat, lon), name: name, subtitle: p.address, lat: lat, lon: lon, stopId: p.stopId)
    }

    static func connection(from r: SyncRoute) -> SavedConnection? {
        guard let from = savedPlace(r.from), let to = savedPlace(r.to) else { return nil }
        return SavedConnection(from: from, to: to)
    }

    /// A trip saved on another phone, rebuilt from its rides and walks (no map line; the trip screen fetches live data).
    static func trip(from r: SyncRoute) -> SavedTrip? {
        guard let legs = r.legs, !legs.isEmpty else { return nil }
        var built: [Leg] = []
        let decoder = TransitousClient.makeDecoder()
        for l in legs {
            guard let dep = l.departure, let arr = l.arrival, let from = l.from, let to = l.to,
                  let fLat = from.lat, let fLon = from.lon, let tLat = to.lat, let tLon = to.lon else { return nil }
            var object: [String: Any] = [
                "mode": l.mode, "duration": max(0, Int(arr.timeIntervalSince(dep))),
                "startTime": DateParsing.format(dep), "endTime": DateParsing.format(arr),
                "scheduledStartTime": DateParsing.format(dep), "scheduledEndTime": DateParsing.format(arr), "realTime": false,
                "from": ["name": from.name ?? "", "lat": fLat, "lon": fLon].merging(from.stopId.map { ["stopId": $0] } ?? [:]) { a, _ in a },
                "to": ["name": to.name ?? "", "lat": tLat, "lon": tLon].merging(to.stopId.map { ["stopId": $0] } ?? [:]) { a, _ in a },
                "legGeometry": ["points": "", "precision": 6, "length": 0],
            ]
            if let line = l.line { object["routeShortName"] = line }
            if let color = l.color { object["routeColor"] = color.replacingOccurrences(of: "#", with: "") }
            if let op = l.operator { object["agencyName"] = op }
            if let headsign = l.headsign { object["headsign"] = headsign }
            guard let data = try? JSONSerialization.data(withJSONObject: object),
                  let leg = try? decoder.decode(Leg.self, from: data) else { return nil }
            built.append(leg)
        }
        let start = r.departure ?? built[0].startTime
        let end = r.arrival ?? built[built.count - 1].endTime
        let itinerary = Itinerary(id: r.id, duration: r.duration ?? Int(end.timeIntervalSince(start)), startTime: start, endTime: end,
                                  transfers: r.transfers ?? max(0, built.filter(\.isTransit).count - 1), legs: built)
        return SavedTrip(id: String(r.id.dropFirst(5)), itinerary: itinerary, fromName: r.from.name ?? "", toName: r.to.name ?? "",
                         savedAt: r.updatedAt ?? .now)
    }
}

// MARK: - The signed ticket and its live code

/// A Publit ticket is `PT1.<payload>.<signature>`. Bound to a phone, the phone shows it with a fresh proof:
/// `<ticket>~<seconds>.<signature by the phone's key>`, renewed every few seconds, so a screenshot stops working.
enum LiveTicketCode {
    static func payload(ofToken token: String) -> [String: Any]? {
        let parts = token.split(separator: "~", maxSplits: 1).first?.split(separator: ".") ?? []
        guard parts.count == 3, parts[0] == "PT1", let data = base64URLDecode(String(parts[1])),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    static func deviceKey(inToken token: String) -> String? { payload(ofToken: token)?["dk"] as? String }

    /// The text signed by the phone for this moment.
    static func signedPart(token: String, at date: Date) -> String {
        "\(token)~\(Int(date.timeIntervalSince1970))"
    }

    /// The full live code from the phone's raw signature (r‖s, 64 bytes).
    static func present(token: String, at date: Date, signature: Data) -> String {
        "\(signedPart(token: token, at: date)).\(base64URL(signature))"
    }

    /// The phone's public key as the ticket carries it: the raw point x‖y, base64url.
    static func deviceKey(rawPublicKey xy: Data) -> String { base64URL(xy) }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

// MARK: - Coverage request: which rides of a route Publit has a ticket for

enum TicketCoverage {
    struct Stop: Encodable, Sendable {
        let name: String
        let lat: Double
        let lon: Double
        let stopId: String?
    }
    struct Leg: Encodable, Sendable {
        let mode: String
        let startTime: Date
        let endTime: Date
        let from: Stop
        let to: Stop
        let intermediateStops: [Stop]?
        let agencyName: String?
        let routeShortName: String?
    }
    struct Journey: Encodable, Sendable { let legs: [Leg] }
    struct Request: Encodable, Sendable {
        let journeys: [Journey]
        let offers = true
    }

    static func stop(_ p: Place) -> Stop { Stop(name: p.name, lat: p.lat, lon: p.lon, stopId: p.stopId) }

    static func request(for itinerary: Itinerary) -> Request {
        let legs = itinerary.legs.prefix(16).map { l in
            Leg(mode: l.mode, startTime: l.startTime, endTime: l.endTime, from: stop(l.from), to: stop(l.to),
                intermediateStops: l.intermediateStops?.map(stop), agencyName: l.agencyName, routeShortName: l.routeShortName)
        }
        return Request(journeys: [Journey(legs: Array(legs))])
    }

    /// One offer per ticket (the same ticket for two rides is bought once), and the total when every ride is covered.
    static func offers(_ answer: CoverageAnswer) -> (offers: [TicketOffer], total: TicketPrice?) {
        guard let coverage = answer.journeys.first?.coverage else { return ([], nil) }
        var seen = Set<String>()
        let list = coverage.legs.compactMap(\.offer).filter { seen.insert($0.id).inserted }
        return (list, coverage.extra)
    }
}

// MARK: - Client

struct AccountError: LocalizedError, Decodable, Sendable {
    let error: String
    let message: String?
    var status: Int? = nil

    enum CodingKeys: String, CodingKey { case error, message }

    var errorDescription: String? {
        switch error {
        case "wrong_login": return L10n.t("The e-mail address or the password is not right.")
        case "exists": return L10n.t("There is already an account with this e-mail address. Please sign in.")
        case "weak_password", "invalid": return message.map { L10n.t("Please check your entry.") + " (\($0))" } ?? L10n.t("Please check your entry.")
        case "wrong_code": return L10n.t("This code is not right.")
        case "locked", "too_many_attempts": return L10n.t("Too many attempts. Please wait a moment and try again.")
        case "sign_in_first": return L10n.t("Please sign in with your password first and connect this sign-in on the website.")
        case "cancelled": return L10n.t("Sign-in was cancelled.")
        case "payment_pending": return L10n.t("The payment has not arrived yet.")
        case "no_payment": return L10n.t("Tickets cannot be bought right now. Please try again later.")
        case "unauthorized": return L10n.t("Please sign in again.")
        case "offline": return L10n.t("No connection to the Publit account. Please try again later.")
        default: return message ?? L10n.t("Something went wrong. Please try again later.")
        }
    }
}

struct AccountClient: Sendable {
    var baseURL: URL = PublitAccount.baseURL
    var session: URLSession = .shared

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let fraction = ISO8601DateFormatter()
            fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fraction.date(from: text) ?? ISO8601DateFormatter().date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Date \(text)"))
        }
        return d
    }

    static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var c = encoder.singleValueContainer()
            try c.encode(f.string(from: date))
        }
        return e
    }

    func get<T: Decodable>(_ path: String, token: String? = nil, as type: T.Type) async throws -> T {
        try await send("GET", path, body: Optional<[String: String]>.none, token: token, as: type)
    }

    func post<B: Encodable, T: Decodable>(_ path: String, _ body: B, token: String? = nil, attempt: String = UUID().uuidString, as type: T.Type) async throws -> T {
        try await send("POST", path, body: body, token: token, attempt: attempt, as: type)
    }

    private func send<B: Encodable, T: Decodable>(_ method: String, _ path: String, body: B?, token: String?, attempt: String? = nil, as: T.Type) async throws -> T {
        var request = URLRequest(url: URL(string: baseURL.absoluteString + path)!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let attempt { request.setValue(attempt, forHTTPHeaderField: "Idempotency-Key") }
        if let body { request.httpBody = try Self.makeEncoder().encode(body) }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AccountError(error: "offline", message: nil)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var failure = (try? Self.makeDecoder().decode(AccountError.self, from: data)) ?? AccountError(error: "http", message: nil)
            failure.status = status
            throw failure
        }
        return try Self.makeDecoder().decode(T.self, from: data)
    }
}

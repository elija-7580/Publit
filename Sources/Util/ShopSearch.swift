// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A shop search with start, destination and departure filled in, so the shop opens on the user's connections
/// instead of its start page. Checked by hand in November 2026: bahn.de (station names are enough). The FlixBus
/// shop needs its own city IDs, which only FlixBus's server knows; Publit asks no server but the map's, so a
/// FlixBus ride opens the shop's start page.
struct ShopSearch: Hashable, Sendable {
    enum Shop: String, Sendable { case db, flix }

    let shop: Shop
    let fromName: String
    let toName: String
    let from: LatLon
    let to: LatLon
    /// Scheduled departure of the first ride with this operator.
    let departure: Date
    /// Time zone of the departure stop (the shops expect local time).
    let timeZone: TimeZone

    /// The shop that can be searched for an operator, or nil.
    static func shop(for operatorName: String) -> Shop? {
        let key = TicketLinks.operatorKey(operatorName)
        let words = Set(key.split(separator: " ").map(String.init))
        if words.contains("db") || key.contains("deutsche bahn") { return .db }
        if words.contains(where: { $0.hasPrefix("flixbus") || $0.hasPrefix("flixtrain") }) { return .flix }
        return nil
    }

    init?(operatorName: String, from: Place, to: Place, departure: Date) {
        guard let shop = Self.shop(for: operatorName), !from.name.isEmpty, !to.name.isEmpty else { return nil }
        self.shop = shop
        fromName = from.name
        toName = to.name
        self.from = from.coordinate
        self.to = to.coordinate
        self.departure = departure
        timeZone = from.tz.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Berlin")!
    }

    /// The shop's start page, used when the search cannot be built (always for FlixBus).
    var startPage: URL {
        switch shop {
        case .db: return URL(string: "https://www.bahn.de")!
        case .flix: return URL(string: "https://www.flixbus.com")!
        }
    }

    private func format(_ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = pattern
        return f.string(from: departure)
    }

    /// bahn.de connection search, one adult, 2nd class, connections from the departure time on.
    var dbURL: URL? {
        guard shop == .db else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        func id(_ name: String) -> String { enc("A=1@O=\(name)@") }
        let fragment = [
            "sts=true", "so=\(enc(fromName))", "zo=\(enc(toName))", "kl=2", "r=13:16:KLASSENLOS:1",
            "soid=\(id(fromName))", "zoid=\(id(toName))", "sot=ST", "zot=ST",
            "hd=\(format("yyyy-MM-dd'T'HH:mm")):00", "hza=D", "ar=false", "s=false", "d=false", "fm=false", "bp=false",
        ].joined(separator: "&")
        return URL(string: "https://www.bahn.de/buchung/fahrplan/suche#" + fragment)
    }
}

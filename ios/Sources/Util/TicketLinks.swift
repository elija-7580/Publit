import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where to buy a ticket for each operator of a route.
///
/// Order: the app or page the user linked for this operator, a prefilled shop search (DB, FlixBus), the feed's
/// booking link (iOS, then web), the operator's fare page from the feed, the operator's shop from
/// `TicketShopDirectory`, the city network's ticket page (`TransitRegion`), the operator's website, and for
/// trains the national railway. Without any of these the route says so and offers a web search (#90).
struct TicketLink: Hashable, Identifiable, Sendable {
    enum Source: String, Sendable { case userLinked, booking, fares, shop, network, nationalRail, website }
    let operatorName: String
    let url: URL
    let source: Source
    /// The link goes through a partner program (Publit may get a commission).
    var isPartner = false
    /// A shop search with start, destination and date; `url` is the shop's start page until it is resolved.
    var search: ShopSearch? = nil
    /// Who sells the ticket when it is not the operator itself ("MVV" for "DB Regio AG S-Bahn München").
    var seller: String? = nil

    var id: String { operatorName + "|" + url.absoluteString }
    var title: String {
        let name = seller ?? operatorName
        switch source {
        case .userLinked: return L10n.f("Open your %@ app", operatorName)
        case .booking: return L10n.f("Buy ticket: %@", name)
        case .fares, .shop, .network, .nationalRail: return L10n.f("Fares and tickets: %@", name)
        case .website: return L10n.f("%@ website", name)
        }
    }
}

enum TicketLinks {
    /// Key used to link an operator to the user's own ticket app.
    static func operatorKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A link saved for "DB" also applies to "DB Regio AG Bayern"; the most specific entry wins.
    static func userLink(for operatorName: String, in linked: [String: String]) -> String? {
        let words = Set(operatorKey(operatorName).split(separator: " "))
        return linked.filter { key, _ in
            let k = Set(key.split(separator: " "))
            return !k.isEmpty && k.isSubset(of: words)
        }.max { $0.key.count < $1.key.count }?.value
    }

    static func url(_ s: String?) -> URL? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let withScheme = s.contains("://") ? s : "https://" + s
        guard let u = URL(string: withScheme), let scheme = u.scheme, !scheme.isEmpty else { return nil }
        if scheme == "http" || scheme == "https" { return u.host?.isEmpty == false ? u : nil }
        return u // custom app scheme, e.g. a ticket app the user linked
    }

    /// Links that come from feeds (alerts, booking links) open only as web pages. A custom scheme
    /// from third-party data could otherwise start a call, a message or another app.
    static func webURL(_ s: String?) -> URL? {
        guard let u = url(s), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return u
    }

    /// `to`: where the user leaves this operator (the last stop of its last ride), for a search over several rides.
    static func link(for leg: Leg, userLinked: [String: String] = [:], to: Place? = nil) -> TicketLink? {
        guard leg.isTransit else { return nil }
        let name = operatorName(leg)
        if let u = url(userLink(for: name, in: userLinked)) { return TicketLink(operatorName: name, url: u, source: .userLinked) }
        let known = TicketShopDirectory.shop(forOperator: name)
        // A local network's own shop (e.g. MVV for "DB Regio AG S-Bahn München") beats a DB search.
        let local = known.map { $0.name != "DB" && $0.name != "FlixBus" } ?? false
        if !local, let search = ShopSearch(operatorName: name, from: leg.from, to: to ?? leg.to, departure: leg.scheduledStartTime) {
            var link = shop(name, search.dbURL ?? search.startPage, .booking)
            link.search = search
            return link
        }
        if let u = webURL(leg.ticketUrls?.ios) ?? webURL(leg.ticketUrls?.web) { return shop(name, u, .booking) }
        if let u = webURL(leg.agencyFareUrl) { return shop(name, u, .fares) }
        if let known, let u = webURL(known.url) { return shop(name, u, .shop, seller: known.name) }
        if let region = network(for: leg), let u = region.link { return shop(name, u, .network, seller: region.network) }
        if let u = webURL(leg.agencyUrl) { return shop(name, u, .website) }
        if let rail = TicketShopDirectory.nationalRail(for: leg), let u = webURL(rail.url) {
            return shop(name, u, .nationalRail, seller: rail.name)
        }
        return nil
    }

    /// The city network a ride belongs to, unless it is a long-distance train or the operator says it is not
    /// part of the network ("Nicht in MVV integriert").
    static func network(for leg: Leg) -> TransitRegion? {
        guard !OwnTicket.isLongDistance(leg), !TicketShopDirectory.isOutsideNetwork(operatorName(leg)) else { return nil }
        return TransitRegion.at(leg.from.coordinate) ?? TransitRegion.at(leg.to.coordinate)
    }

    /// A shop link, sent through the shop's partner program when Publit has one.
    /// The user's own linked apps are never changed.
    private static func shop(_ name: String, _ u: URL, _ source: TicketLink.Source, seller: String? = nil) -> TicketLink {
        if let p = PartnerLinks.wrap(u) { return TicketLink(operatorName: name, url: p, source: source, isPartner: true, seller: seller) }
        return TicketLink(operatorName: name, url: u, source: source, seller: seller)
    }

    /// One link per operator, in the order the operators are used; operators that share a shop (all of a
    /// city's network) get it once.
    static func links(for itinerary: Itinerary, userLinked: [String: String] = [:]) -> [TicketLink] {
        var seen = Set<String>()
        var urls = Set<URL>()
        let legs = itinerary.transitLegs
        return legs.compactMap { leg -> TicketLink? in
            let key = operatorKey(operatorName(leg))
            guard !seen.contains(key) else { return nil }
            let last = legs.last { operatorKey(operatorName($0)) == key }
            guard let l = link(for: leg, userLinked: userLinked, to: last?.to) else { return nil }
            seen.insert(operatorKey(l.operatorName))
            return urls.insert(l.url).inserted ? l : nil
        }
    }

    /// Operators of a route Publit knows no shop for, each once; the route offers a web search for them.
    static func operatorsWithoutShop(_ itinerary: Itinerary, userLinked: [String: String] = [:]) -> [String] {
        var seen = Set<String>()
        return itinerary.transitLegs.compactMap { leg -> String? in
            guard link(for: leg, userLinked: userLinked) == nil else { return nil }
            let name = operatorName(leg)
            guard !name.isEmpty else { return nil }
            return seen.insert(operatorKey(name)).inserted ? name : nil
        }
    }

    /// The operator a ride's ticket is bought from: the agency, else the line.
    static func operatorName(_ leg: Leg) -> String {
        leg.agencyName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? leg.lineName
    }

    /// The link to open: for a shop search the finished search (through the partner program when there is one),
    /// else the link itself. Falls back to the shop's start page when the search cannot be built.
    static func resolve(_ link: TicketLink, session: URLSession = .shared) async -> URL {
        guard let search = link.search, search.shop != .db else { return link.url }
        guard let u = await search.resolve(session: session) else { return link.url }
        return PartnerLinks.wrap(u) ?? u
    }
}

/// A ticket shop's affiliate program. `template` is the program's tracking link with `{url}` where the
/// shop link goes (percent-encoded). An empty template means the program is off.
struct PartnerProgram: Codable, Sendable {
    let name: String
    /// Hosts of the shop; subdomains match too ("bahn.de" covers "int.bahn.de").
    let hosts: [String]
    let template: String
}

/// Partner links for ticket shops, so a ticket bought through Publit can earn a commission.
/// The app records nothing about the user: the network only sees the click, as with any web link.
/// Templates are filled in once the program has accepted Publit; until then every link stays as it was.
/// The ticket-link service (Publit-core/services/ticket-shop, `GET /v1/partners`) can switch programs on without an app update.
enum PartnerLinks {
    /// The programs in use: the ones last loaded from the ticket-link service, else the built-in list.
    static var programs: [PartnerProgram] {
        lock.lock(); defer { lock.unlock() }
        if remote == nil { remote = cached() }
        return remote ?? builtIn
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var remote: [PartnerProgram]?
    private static let cacheKey = "partnerPrograms"

    static let builtIn: [PartnerProgram] = [
        // Awin:       https://www.awin1.com/cread.php?awinmid=<advertiser id>&awinaffid=<publisher id>&ued={url}
        PartnerProgram(name: "Deutsche Bahn", hosts: ["bahn.de", "bahn.com"], template: ""),
        PartnerProgram(name: "FlixBus", hosts: ["flixbus.de", "flixbus.com", "flixbus.at", "flixbus.ch", "flixbus.fr", "flixbus.it",
                                                "flixbus.es", "flixbus.nl", "flixbus.pl", "flixbus.se", "flixbus.cz", "flixbus.co.uk",
                                                "flixtrain.de", "flixtrain.com"], template: ""),
        // Partnerize: https://prf.hn/click/camref:<camref>/destination:{url}
        PartnerProgram(name: "Trainline", hosts: ["thetrainline.com", "trainline.eu", "trainline.de", "trainline.fr", "trainline.it",
                                                  "trainline.es"], template: ""),
        // Impact:     https://<brand>.sjv.io/c/<publisher id>/<ad id>/<campaign id>?u={url}
        PartnerProgram(name: "Omio", hosts: ["omio.com", "omio.de", "omio.at", "omio.ch", "omio.fr", "omio.it", "omio.es", "omio.nl",
                                             "omio.pl", "omio.se", "omio.co.uk"], template: ""),
        PartnerProgram(name: "SNCF Connect", hosts: ["sncf-connect.com"], template: ""),
        PartnerProgram(name: "Eurostar", hosts: ["eurostar.com"], template: ""),
    ]

    /// The ticket-link service: `PublitTicketLinksURL`, else the ticket shop's address. Nil: built-in list only.
    static var serviceURL: URL? {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "PublitTicketLinksURL") as? String)?.trimmingCharacters(in: .whitespaces)
        return TicketShop.validURL(raw) ?? TicketShop.configuredURL
    }

    struct Response: Decodable { let programs: [PartnerProgram] }

    /// Programs from a service answer, keeping only https templates with one {url}. Nil when the answer is unusable.
    static func decode(_ data: Data) -> [PartnerProgram]? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return response.programs.filter { p in
            !p.hosts.isEmpty && p.template.hasPrefix("https://") && p.template.components(separatedBy: "{url}").count == 2
        }
    }

    /// Loads the current programs (one small request, no user data). Keeps the last list when offline.
    static func refresh(session: URLSession = .shared) async {
        guard let base = serviceURL else { return }
        var request = URLRequest(url: base.appendingPathComponent("v1/partners"), timeoutInterval: 10)
        request.cachePolicy = .reloadRevalidatingCacheData
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let list = decode(data) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
        set(list)
    }

    static func set(_ list: [PartnerProgram]?) {
        lock.lock(); defer { lock.unlock() }
        remote = list
    }

    private static func cached() -> [PartnerProgram]? {
        UserDefaults.standard.data(forKey: cacheKey).flatMap(decode)
    }

    static func program(for url: URL, in programs: [PartnerProgram] = PartnerLinks.programs) -> PartnerProgram? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else { return nil }
        return programs.first { p in
            !p.template.isEmpty && p.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    /// The partner link for a shop link, or nil when the shop has no active program.
    static func wrap(_ url: URL, in programs: [PartnerProgram] = PartnerLinks.programs) -> URL? {
        guard let p = program(for: url, in: programs) else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let wrapped = URL(string: p.template.replacingOccurrences(of: "{url}", with: encoded))
        return wrapped?.scheme?.lowercased() == "https" ? wrapped : nil
    }
}

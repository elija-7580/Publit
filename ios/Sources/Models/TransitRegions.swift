import Foundation

/// A rectangle on the map, in degrees (moved here from the removed third-party live sources).
struct GeoBox: Sendable {
    let minLat: Double, maxLat: Double, minLon: Double, maxLon: Double
    func contains(_ p: LatLon) -> Bool { p.lat >= minLat && p.lat <= maxLat && p.lon >= minLon && p.lon <= maxLon }
}

/// The city and its transport network for a route ("Venice · ACTV"), with where tickets are sold.
/// A rough box per network is enough: it only labels a route, it never routes.
struct TransitRegion: Sendable, Equatable {
    /// English city name, translated for display.
    let city: String
    /// Network or tariff association, as it calls itself.
    let network: String
    let box: GeoBox
    /// The network's own ticket app.
    let app: String?
    let notes: [Note]
    let url: String

    enum Note: Sendable, Equatable { case contactless, deutschlandticket, validate, zones }

    static func == (a: TransitRegion, b: TransitRegion) -> Bool { a.network == b.network && a.city == b.city }

    /// "Venice · ACTV".
    var title: String { "\(L10n.t(city)) · \(network)" }

    /// One line on buying a ticket here.
    var ticketText: String {
        var parts: [String] = [app.map { L10n.f("Tickets in the %@ app or at ticket machines.", $0) } ?? L10n.t("Tickets at ticket machines and sales points.")]
        for n in notes {
            switch n {
            case .contactless: parts.append(L10n.t("You can also pay by contactless card."))
            case .deutschlandticket: parts.append(L10n.t("The Deutschlandticket is valid."))
            case .validate: parts.append(L10n.t("Validate paper tickets before boarding."))
            case .zones: parts.append(L10n.t("The price depends on the zones you cross."))
            }
        }
        return parts.joined(separator: " ")
    }

    var link: URL? { URL(string: url) }

    /// A box of ±`dLat`/±`dLon` degrees around a city centre.
    private static func around(_ lat: Double, _ lon: Double, _ dLat: Double, _ dLon: Double) -> GeoBox {
        GeoBox(minLat: lat - dLat, maxLat: lat + dLat, minLon: lon - dLon, maxLon: lon + dLon)
    }

    /// The first box that contains a stop wins, so nearby cities must not overlap. Ticket pages checked with curl
    /// on 29 November 2026 (see `TicketShopDirectory`); the 404s of ACTV, ATM, GVB and ZVV were replaced.
    static let all: [TransitRegion] = [
        .init(city: "Venice", network: "ACTV", box: .init(minLat: 45.20, maxLat: 45.62, minLon: 12.10, maxLon: 12.62),
              app: "AVM Venezia", notes: [.validate], url: "https://www.veneziaunica.it/en/e-commerce/services"),
        .init(city: "Vienna", network: "Wiener Linien", box: .init(minLat: 48.11, maxLat: 48.33, minLon: 16.18, maxLon: 16.58),
              app: "WienMobil", notes: [], url: "https://shop.wienerlinien.at/"),
        .init(city: "Munich", network: "MVV", box: .init(minLat: 47.90, maxLat: 48.40, minLon: 11.20, maxLon: 11.90),
              app: "MVGO", notes: [.deutschlandticket, .zones],
              url: "https://www.mvv-muenchen.de/tickets-abos-preise/rund-um-tickets/ticket-und-preisuebersicht/"),
        .init(city: "Berlin", network: "VBB", box: .init(minLat: 52.33, maxLat: 52.68, minLon: 13.08, maxLon: 13.77),
              app: "BVG Tickets", notes: [.deutschlandticket, .zones], url: "https://www.vbb.de/en/tickets/"),
        .init(city: "Hamburg", network: "HVV", box: .init(minLat: 53.39, maxLat: 53.74, minLon: 9.73, maxLon: 10.33),
              app: "HVV switch", notes: [.deutschlandticket], url: "https://www.hvv.de/en"),
        .init(city: "Zurich", network: "ZVV", box: .init(minLat: 47.32, maxLat: 47.46, minLon: 8.44, maxLon: 8.63),
              app: "SBB Mobile", notes: [.zones], url: "https://www.zvv.ch/en/travelcards-and-tickets.html"),
        .init(city: "Stockholm", network: "SL", box: .init(minLat: 59.20, maxLat: 59.46, minLon: 17.75, maxLon: 18.25),
              app: "SL", notes: [.contactless], url: "https://sl.se/en/in-english/fares--tickets"),
        .init(city: "London", network: "TfL", box: .init(minLat: 51.28, maxLat: 51.70, minLon: -0.52, maxLon: 0.34),
              app: nil, notes: [.contactless], url: "https://tfl.gov.uk/fares"),
        // Bot check: Cloudflare answers curl with a challenge, browsers open the page.
        .init(city: "Paris", network: "Île-de-France Mobilités", box: .init(minLat: 48.70, maxLat: 49.02, minLon: 2.15, maxLon: 2.60),
              app: "Bonjour RATP", notes: [], url: "https://www.iledefrance-mobilites.fr/en/tickets-fares"),
        .init(city: "Prague", network: "PID", box: .init(minLat: 49.94, maxLat: 50.18, minLon: 14.22, maxLon: 14.71),
              app: "PID Lítačka", notes: [.validate], url: "https://pid.cz/en/tickets-and-fare/"),
        .init(city: "Milan", network: "ATM", box: .init(minLat: 45.38, maxLat: 45.56, minLon: 9.04, maxLon: 9.28),
              app: "ATM Milano", notes: [.contactless], url: "https://nuovosistematariffario.atm.it/en/"),
        // Bot check (Radware): browsers open the page.
        .init(city: "Rome", network: "ATAC", box: .init(minLat: 41.79, maxLat: 41.99, minLon: 12.37, maxLon: 12.62),
              app: "Roma Mobile", notes: [.contactless, .validate], url: "https://www.atac.roma.it/en/tickets"),
        .init(city: "Amsterdam", network: "GVB", box: .init(minLat: 52.30, maxLat: 52.43, minLon: 4.75, maxLon: 5.02),
              app: "GVB", notes: [.contactless], url: "https://www.gvb.nl/en/travel-products"),
        .init(city: "Copenhagen", network: "DOT", box: .init(minLat: 55.60, maxLat: 55.74, minLon: 12.45, maxLon: 12.66),
              app: "DOT Tickets", notes: [.zones], url: "https://dinoffentligetransport.dk/en"),
        // Germany
        .init(city: "Frankfurt", network: "RMV", box: around(50.11, 8.68, 0.22, 0.35), app: "RMVgo",
              notes: [.deutschlandticket, .zones], url: "https://www.rmv.de/c/en/homepage"),
        .init(city: "Cologne", network: "VRS", box: .init(minLat: 50.62, maxLat: 51.05, minLon: 6.70, maxLon: 7.35), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vrs.de/en"),
        .init(city: "Düsseldorf", network: "VRR", box: .init(minLat: 51.10, maxLat: 51.65, minLon: 6.55, maxLon: 7.75), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vrr.de/en/"),
        .init(city: "Stuttgart", network: "VVS", box: around(48.78, 9.18, 0.18, 0.28), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vvs.de/en/"),
        .init(city: "Nuremberg", network: "VGN", box: around(49.45, 11.08, 0.15, 0.25), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vgn.de/en/"),
        .init(city: "Leipzig", network: "MDV", box: around(51.34, 12.37, 0.13, 0.22), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.mdv.de/"),
        .init(city: "Dresden", network: "VVO", box: around(51.05, 13.74, 0.13, 0.22), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vvo-online.de/en/"),
        .init(city: "Hanover", network: "GVH", box: around(52.37, 9.74, 0.13, 0.22), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.gvh.de/"),
        .init(city: "Bremen", network: "VBN", box: around(53.08, 8.80, 0.12, 0.2), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vbn.de/en/"),
        .init(city: "Karlsruhe", network: "KVV", box: around(49.01, 8.40, 0.1, 0.18), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.kvv.de/en/"),
        .init(city: "Mannheim", network: "VRN", box: around(49.45, 8.55, 0.13, 0.22), app: nil,
              notes: [.deutschlandticket, .zones], url: "https://www.vrn.de/"),
        // Austria and Switzerland
        .init(city: "Graz", network: "Verbund Linie", box: around(47.07, 15.44, 0.1, 0.16), app: nil, notes: [.zones],
              url: "https://www.verbundlinie.at/en/"),
        .init(city: "Linz", network: "OÖVV", box: around(48.30, 14.29, 0.09, 0.14), app: nil, notes: [.zones],
              url: "https://www.ooevv.at/en/"),
        .init(city: "Salzburg", network: "Salzburg Verkehr", box: around(47.80, 13.04, 0.08, 0.13), app: nil, notes: [.zones],
              url: "https://salzburg-verkehr.at/en/"),
        .init(city: "Innsbruck", network: "VVT", box: around(47.27, 11.39, 0.07, 0.14), app: nil, notes: [.zones],
              url: "https://www.vvt.at/"),
        .init(city: "Geneva", network: "unireso", box: around(46.20, 6.14, 0.09, 0.14), app: nil, notes: [.zones],
              url: "https://www.unireso.com/"),
        .init(city: "Basel", network: "TNW", box: around(47.56, 7.59, 0.07, 0.11), app: nil, notes: [.zones],
              url: "https://www.tnw.ch/"),
        .init(city: "Bern", network: "Bernmobil", box: around(46.95, 7.44, 0.06, 0.1), app: nil, notes: [.zones],
              url: "https://www.bernmobil.ch/en"),
        .init(city: "Lausanne", network: "tl", box: around(46.52, 6.63, 0.05, 0.09), app: nil, notes: [.zones],
              url: "https://www.t-l.ch/en/"),
        // Benelux
        .init(city: "Brussels", network: "STIB", box: around(50.85, 4.36, 0.08, 0.12), app: nil, notes: [.contactless],
              url: "https://www.stib-mivb.be/home"),
        .init(city: "Antwerp", network: "De Lijn", box: around(51.22, 4.40, 0.09, 0.14), app: nil, notes: [],
              url: "https://www.delijn.be/en/"),
        .init(city: "Rotterdam", network: "RET", box: around(51.92, 4.48, 0.07, 0.15), app: nil, notes: [.contactless],
              url: "https://www.ret.nl/en/"),
        .init(city: "The Hague", network: "HTM", box: around(52.07, 4.30, 0.05, 0.1), app: nil, notes: [.contactless],
              url: "https://www.htm.nl/en/"),
        .init(city: "Luxembourg", network: "mobiliteit.lu", box: around(49.61, 6.13, 0.06, 0.1), app: nil, notes: [],
              url: "https://www.mobiliteit.lu/en/"),
        // Iberia
        .init(city: "Barcelona", network: "TMB", box: around(41.39, 2.17, 0.1, 0.15), app: nil, notes: [.zones],
              url: "https://www.tmb.cat/en/barcelona-fares-metro-bus"),
        .init(city: "Madrid", network: "CRTM", box: around(40.42, -3.70, 0.2, 0.3), app: nil, notes: [.zones],
              url: "https://www.crtm.es/"),
        .init(city: "Valencia", network: "Metrovalencia", box: around(39.47, -0.38, 0.1, 0.14), app: nil, notes: [.zones],
              url: "https://www.fgv.es/"),
        .init(city: "Lisbon", network: "navegante", box: around(38.74, -9.14, 0.12, 0.2), app: nil, notes: [],
              url: "https://www.navegante.pt/en"),
        .init(city: "Porto", network: "Metro do Porto", box: around(41.16, -8.61, 0.08, 0.12), app: nil, notes: [.zones],
              url: "https://www.metrodoporto.pt/"),
        // France (TCL, Ilévia and Lignes d'Azur: bot check, browsers open the page)
        .init(city: "Lyon", network: "TCL", box: around(45.76, 4.84, 0.12, 0.18), app: nil, notes: [],
              url: "https://www.tcl.fr/"),
        .init(city: "Marseille", network: "RTM", box: around(43.30, 5.38, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.rtm.fr/en"),
        .init(city: "Toulouse", network: "Tisséo", box: around(43.60, 1.44, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.tisseo.fr/"),
        .init(city: "Lille", network: "Ilévia", box: around(50.63, 3.06, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.ilevia.fr/"),
        .init(city: "Bordeaux", network: "TBM", box: around(44.84, -0.58, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.infotbm.com/en"),
        .init(city: "Strasbourg", network: "CTS", box: around(48.58, 7.75, 0.07, 0.1), app: nil, notes: [],
              url: "https://www.cts-strasbourg.eu/en/"),
        .init(city: "Nice", network: "Lignes d'Azur", box: around(43.70, 7.26, 0.06, 0.12), app: nil, notes: [],
              url: "https://www.lignesdazur.com/"),
        // Italy
        .init(city: "Naples", network: "ANM", box: around(40.85, 14.26, 0.08, 0.12), app: nil, notes: [.validate],
              url: "https://www.anm.it/"),
        .init(city: "Turin", network: "GTT", box: around(45.07, 7.68, 0.1, 0.15), app: nil, notes: [.validate],
              url: "https://www.gtt.to.it/cms/en/"),
        .init(city: "Bologna", network: "TPER", box: around(44.49, 11.34, 0.08, 0.12), app: nil, notes: [.validate],
              url: "https://www.tper.it/en"),
        .init(city: "Florence", network: "Autolinee Toscane", box: around(43.77, 11.25, 0.08, 0.12), app: nil, notes: [.validate],
              url: "https://www.at-bus.it/en"),
        // Central and Eastern Europe
        .init(city: "Budapest", network: "BKK", box: around(47.50, 19.05, 0.12, 0.2), app: nil, notes: [.validate],
              url: "https://bkk.hu/en/"),
        .init(city: "Warsaw", network: "ZTM Warszawa", box: around(52.23, 21.01, 0.15, 0.25), app: nil, notes: [.zones],
              url: "https://www.wtp.waw.pl/en/"),
        .init(city: "Kraków", network: "MPK Kraków", box: around(50.06, 19.94, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.mpk.krakow.pl/"),
        .init(city: "Bratislava", network: "DPB", box: around(48.15, 17.11, 0.08, 0.12), app: nil, notes: [.validate],
              url: "https://dpb.sk/en"),
        .init(city: "Ljubljana", network: "LPP", box: around(46.05, 14.51, 0.06, 0.1), app: nil, notes: [],
              url: "https://www.lpp.si/en"),
        .init(city: "Zagreb", network: "ZET", box: around(45.81, 15.98, 0.08, 0.12), app: nil, notes: [.validate],
              url: "https://www.zet.hr/en"),
        .init(city: "Sofia", network: "Sofia Urban Mobility", box: around(42.70, 23.32, 0.1, 0.15), app: nil, notes: [.validate],
              url: "https://www.sofiatraffic.bg/en"),
        .init(city: "Athens", network: "OASA", box: around(37.98, 23.73, 0.15, 0.2), app: nil, notes: [.validate],
              url: "https://www.oasa.gr/en/"),
        // Nordics (HSL: bot check, browsers open the page)
        .init(city: "Oslo", network: "Ruter", box: around(59.91, 10.75, 0.15, 0.25), app: "Ruter", notes: [.zones],
              url: "https://ruter.no/en/"),
        .init(city: "Helsinki", network: "HSL", box: around(60.19, 24.94, 0.15, 0.3), app: "HSL", notes: [.zones],
              url: "https://www.hsl.fi/en"),
        .init(city: "Gothenburg", network: "Västtrafik", box: around(57.71, 11.97, 0.12, 0.2), app: "Västtrafik To Go", notes: [],
              url: "https://www.vasttrafik.se/en/"),
        .init(city: "Malmö", network: "Skånetrafiken", box: around(55.60, 13.00, 0.1, 0.13), app: "Skånetrafiken", notes: [],
              url: "https://www.skanetrafiken.se/"),
        // Ireland and Great Britain
        .init(city: "Dublin", network: "TFI", box: around(53.35, -6.26, 0.12, 0.2), app: "TFI Leap Top-Up", notes: [],
              url: "https://www.transportforireland.ie/fares/"),
        .init(city: "Manchester", network: "TfGM", box: around(53.48, -2.24, 0.12, 0.2), app: nil, notes: [.contactless],
              url: "https://tfgm.com/tickets-and-passes"),
        .init(city: "Edinburgh", network: "Lothian", box: around(55.95, -3.19, 0.07, 0.12), app: nil, notes: [.contactless],
              url: "https://www.lothianbuses.com/tickets/"),
        .init(city: "Glasgow", network: "SPT", box: around(55.86, -4.25, 0.1, 0.15), app: nil, notes: [],
              url: "https://www.spt.co.uk/"),
        .init(city: "Birmingham", network: "TfWM", box: around(52.48, -1.90, 0.1, 0.18), app: nil, notes: [.contactless],
              url: "https://www.tfwm.org.uk/tickets-and-passes/"),
    ]

    static func at(_ p: LatLon) -> TransitRegion? { all.first { $0.box.contains(p) } }

    /// Networks a route rides in, in order, each once (walks alone do not count).
    static func along(_ it: Itinerary) -> [TransitRegion] {
        var out: [TransitRegion] = []
        for leg in it.legs where leg.isTransit {
            for p in [leg.from.coordinate, leg.to.coordinate] {
                if let r = at(p), !out.contains(r) { out.append(r) }
            }
        }
        return out
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// An operator's own ticket shop or ticket page.
struct OperatorShop: Sendable, Equatable {
    /// The name the operator uses for itself ("ÖBB", "SNCF Connect").
    let name: String
    /// Official page on the operator's own domain, never an affiliate or reseller.
    let url: String
    /// Agency names that mean this operator, as words (see `TicketShopDirectory.words`).
    let aliases: [String]

    init(_ name: String, _ url: String, _ aliases: [String]) {
        self.name = name
        self.url = url
        self.aliases = aliases
    }
}

/// Where to buy tickets when the feed publishes no booking link (#90, step 1: send people to the right shop).
/// Every address was opened from the Mac with curl on 29 November 2026. Most answered 200; the ones marked
/// "bot check" sit behind Cloudflare, DataDome or Radware, which stop curl with a 403 challenge but open in a
/// browser. Only official operator and network domains; partner programs stay in `PartnerLinks`.
enum TicketShopDirectory {
    /// Railways and other operators, matched by the agency name of a ride.
    static let operators: [OperatorShop] = [
        // Long-distance and national railways
        .init("DB", "https://int.bahn.de/", ["db", "deutsche bahn"]),
        .init("ÖBB", "https://tickets.oebb.at/", ["obb", "osterreichische bundesbahnen", "nightjet"]), // bot check
        .init("WESTbahn", "https://westbahn.at/", ["westbahn"]),
        .init("SBB", "https://www.sbb.ch/en/tickets-offers/buy.html", ["sbb", "cff", "ffs", "schweizerische bundesbahnen"]),
        .init("BLS", "https://www.bls.ch/en", ["bls"]),
        .init("RhB", "https://www.rhb.ch/en/", ["rhb", "rhatische bahn"]),
        .init("Trenitalia", "https://www.trenitalia.com/en.html", ["trenitalia"]),
        .init("Italo", "https://www.italotreno.com/en", ["italo", "italotreno", "nuovo trasporto viaggiatori"]),
        .init("Trenord", "https://www.trenord.it/", ["trenord"]),
        .init("SNCF Connect", "https://www.sncf-connect.com/", ["sncf", "ter", "intercites", "tgv inoui"]), // bot check
        .init("OUIGO", "https://www.ouigo.com/", ["ouigo"]),
        .init("Renfe", "https://www.renfe.com/es/en", ["renfe"]),
        .init("iryo", "https://iryo.eu/", ["iryo"]), // bot check
        .init("CP", "https://www.cp.pt/passageiros/en", ["cp", "comboios de portugal"]),
        .init("NS", "https://www.ns.nl/en/tickets", ["ns", "nederlandse spoorwegen"]),
        .init("SNCB", "https://www.belgiantrain.be/", ["sncb", "nmbs"]), // bot check
        .init("CFL", "https://www.cfl.lu/en-gb/", ["cfl"]),
        .init("Iarnród Éireann", "https://www.irishrail.ie/en-ie/", ["irish rail", "iarnrod eireann"]),
        .init("DSB", "https://www.dsb.dk/en/", ["dsb"]),
        .init("SJ", "https://www.sj.se/en", ["sj"]),
        .init("Vy", "https://www.vy.no/en", ["vy"]),
        .init("VR", "https://www.vr.fi/en", ["vr"]),
        .init("PKP Intercity", "https://www.intercity.pl/en/", ["pkp intercity"]),
        .init("Polregio", "https://polregio.pl/pl/", ["polregio"]),
        .init("České dráhy", "https://www.cd.cz/en/", ["cd", "ceske drahy"]),
        .init("RegioJet", "https://regiojet.com/", ["regiojet"]),
        .init("Leo Express", "https://www.leoexpress.com/en", ["leo express"]),
        .init("ZSSK", "https://www.zssk.sk/en/", ["zssk", "zeleznicna spolocnost slovensko"]),
        .init("MÁV", "https://jegy.mav.hu/", ["mav"]),
        .init("Slovenske železnice", "https://potniski.sz.si/", ["slovenske zeleznice"]), // bot check
        .init("HŽPP", "https://www.hzpp.hr/en", ["hzpp", "hz putnicki prijevoz"]),
        .init("CFR Călători", "https://www.cfrcalatori.ro/en/", ["cfr calatori"]),
        .init("Hellenic Train", "https://www.hellenictrain.gr/en", ["hellenic train"]),
        .init("Srbijavoz", "https://srbijavoz.rs/", ["srbijavoz"]),
        .init("Elron", "https://elron.ee/en", ["elron"]),
        .init("Vivi", "https://www.vivi.lv/en/", ["vivi", "pasazieru vilciens"]),
        .init("LTG Link", "https://ltglink.lt/en", ["ltg link", "ltg"]),
        .init("Eurostar", "https://www.eurostar.com/", ["eurostar", "thalys"]),
        .init("FlixBus", "https://www.flixbus.com/", ["flixbus", "flixtrain"]),
        // City operators whose agency name says nothing about the network
        .init("Wiener Linien", "https://shop.wienerlinien.at/", ["wiener linien"]),
        .init("MVG", "https://www.mvg.de/abos-tickets.html", ["u bahn munchen", "munchner verkehrsgesellschaft"]),
        .init("MVV", "https://www.mvv-muenchen.de/tickets-abos-preise/rund-um-tickets/ticket-und-preisuebersicht/", ["mvv", "s bahn munchen"]),
        .init("BVG", "https://www.bvg.de/en/subscriptions-and-tickets", ["bvg", "berliner verkehrsbetriebe"]),
        .init("HVV", "https://www.hvv.de/en", ["hvv", "hochbahn"]),
        .init("KVB", "https://www.kvb.koeln/", ["kolner verkehrs betriebe"]),
        .init("Rheinbahn", "https://www.rheinbahn.de/", ["rheinbahn"]),
        .init("SSB", "https://www.ssb-ag.de/", ["stuttgarter strassenbahnen"]),
        .init("DVB", "https://www.dvb.de/de-de/", ["dresdner verkehrsbetriebe"]),
        .init("BSAG", "https://www.bsag.de/", ["bsag", "bremer strassenbahn"]),
        .init("ÜSTRA", "https://www.uestra.de/", ["ustra"]),
        .init("Linz AG", "https://www.linzag.at/portal/de/home", ["linz ag"]),
        .init("IVB", "https://www.ivb.at/", ["innsbrucker verkehrsbetriebe"]),
        .init("ZVV", "https://www.zvv.ch/en/travelcards-and-tickets.html", ["zvv", "vbz", "verkehrsbetriebe zurich"]),
        .init("BVB", "https://www.bvb.ch/de/", ["basler verkehrs betriebe"]),
        .init("Bernmobil", "https://www.bernmobil.ch/en", ["bernmobil"]),
        .init("tl", "https://www.t-l.ch/en/", ["transports publics de la region lausannoise"]),
        .init("TfL", "https://tfl.gov.uk/fares", ["tfl", "london underground", "transport for london"]),
        .init("TMB", "https://www.tmb.cat/en/barcelona-fares-metro-bus", ["tmb", "transports metropolitans de barcelona"]),
        .init("Metro de Madrid", "https://www.metromadrid.es/es", ["metro de madrid"]),
        .init("STIB", "https://www.stib-mivb.be/home", ["stib", "mivb"]),
        .init("De Lijn", "https://www.delijn.be/en/", ["de lijn"]),
        .init("GVB", "https://www.gvb.nl/en/travel-products", ["gvb"]),
        .init("RET", "https://www.ret.nl/en/", ["ret", "rotterdamse elektrische tram"]),
        .init("HTM", "https://www.htm.nl/en/", ["htm", "haagsche tramweg maatschappij"]),
        .init("SL", "https://sl.se/en/in-english/fares--tickets", ["storstockholms lokaltrafik"]),
        .init("Ruter", "https://ruter.no/en/", ["ruter"]),
        .init("HSL", "https://www.hsl.fi/en", ["helsingin seudun liikenne"]), // bot check
        .init("Västtrafik", "https://www.vasttrafik.se/en/", ["vasttrafik"]),
        .init("Skånetrafiken", "https://www.skanetrafiken.se/", ["skanetrafiken"]),
        .init("DPP", "https://pid.cz/en/tickets-and-fare/", ["dpp", "dopravni podnik hl m prahy"]),
        .init("BKK", "https://bkk.hu/en/", ["bkk", "budapesti kozlekedesi kozpont", "bkv"]),
        .init("ZTM Warszawa", "https://www.wtp.waw.pl/en/", ["ztm warszawa", "metro warszawskie"]),
        .init("MPK Kraków", "https://www.mpk.krakow.pl/", ["mpk krakow"]),
        .init("DPB", "https://dpb.sk/en", ["dopravny podnik bratislava"]),
        .init("LPP", "https://www.lpp.si/en", ["ljubljanski potniski promet"]),
        .init("ZET", "https://www.zet.hr/en", ["zagrebacki elektricni tramvaj"]),
        .init("ATM", "https://nuovosistematariffario.atm.it/en/", ["azienda trasporti milanesi"]),
        .init("ATAC", "https://www.atac.roma.it/en/tickets", ["atac"]), // bot check
        .init("ACTV", "https://www.veneziaunica.it/en/e-commerce/services", ["actv"]),
        .init("GTT", "https://www.gtt.to.it/cms/en/", ["gruppo torinese trasporti"]),
        .init("ANM", "https://www.anm.it/", ["azienda napoletana mobilita"]),
        .init("TPER", "https://www.tper.it/en", ["tper", "trasporto passeggeri emilia romagna"]),
        .init("Autolinee Toscane", "https://www.at-bus.it/en", ["autolinee toscane"]),
        .init("RTM", "https://www.rtm.fr/en", ["regie des transports metropolitains"]),
        .init("Tisséo", "https://www.tisseo.fr/", ["tisseo"]),
        .init("TBM", "https://www.infotbm.com/en", ["transports bordeaux metropole"]),
        .init("CTS", "https://www.cts-strasbourg.eu/en/", ["compagnie des transports strasbourgeois"]),
        .init("Metro Lisboa", "https://www.metrolisboa.pt/en/", ["metropolitano de lisboa", "metro lisboa"]),
        .init("Metro do Porto", "https://www.metrodoporto.pt/", ["metro do porto"]),
        .init("OASA", "https://www.oasa.gr/en/", ["oasa", "stasy"]),
        .init("Sofia Urban Mobility", "https://www.sofiatraffic.bg/en", ["sofia urban mobility", "sofiatraffic"]),
        .init("Dublin Bus", "https://www.dublinbus.ie/", ["dublin bus"]),
        .init("TFI", "https://www.transportforireland.ie/fares/", ["luas", "transport for ireland"]),
        .init("TfGM", "https://tfgm.com/tickets-and-passes", ["tfgm", "metrolink"]),
        .init("Lothian", "https://www.lothianbuses.com/tickets/", ["lothian"]),
        .init("SPT", "https://www.spt.co.uk/", ["strathclyde partnership for transport", "glasgow subway"]),
        .init("TfWM", "https://www.tfwm.org.uk/tickets-and-passes/", ["tfwm", "west midlands metro"]),
    ]

    /// The national railway of a country (ISO code, lower case): a train with an unknown operator goes here.
    static let nationalRail: [String: String] = [
        "at": "ÖBB", "de": "DB", "ch": "SBB", "li": "SBB", "it": "Trenitalia", "fr": "SNCF Connect", "es": "Renfe",
        "pt": "CP", "nl": "NS", "be": "SNCB", "lu": "CFL", "ie": "Iarnród Éireann", "dk": "DSB", "se": "SJ",
        "no": "Vy", "fi": "VR", "pl": "PKP Intercity", "cz": "České dráhy", "sk": "ZSSK", "hu": "MÁV",
        "si": "Slovenske železnice", "hr": "HŽPP", "ro": "CFR Călători", "gr": "Hellenic Train", "rs": "Srbijavoz",
        "ee": "Elron", "lv": "Vivi", "lt": "LTG Link",
    ]

    /// Great Britain has no single railway: National Rail's ticket page lists every train company.
    static let britishRail = OperatorShop("National Rail", "https://www.nationalrail.co.uk/tickets-railcards-and-offers/", [])

    /// The country of each European time zone, for stops whose ID names no country.
    static let countryOfTimeZone: [String: String] = [
        "Europe/Vienna": "at", "Europe/Berlin": "de", "Europe/Busingen": "de", "Europe/Zurich": "ch", "Europe/Vaduz": "li",
        "Europe/Rome": "it", "Europe/Paris": "fr", "Europe/Madrid": "es", "Europe/Lisbon": "pt", "Europe/Amsterdam": "nl",
        "Europe/Brussels": "be", "Europe/Luxembourg": "lu", "Europe/London": "gb", "Europe/Dublin": "ie",
        "Europe/Copenhagen": "dk", "Europe/Stockholm": "se", "Europe/Oslo": "no", "Europe/Helsinki": "fi",
        "Europe/Warsaw": "pl", "Europe/Prague": "cz", "Europe/Bratislava": "sk", "Europe/Budapest": "hu",
        "Europe/Ljubljana": "si", "Europe/Zagreb": "hr", "Europe/Bucharest": "ro", "Europe/Athens": "gr",
        "Europe/Belgrade": "rs", "Europe/Tallinn": "ee", "Europe/Riga": "lv", "Europe/Vilnius": "lt",
    ]

    /// Lower-case words without accents: "ÖBB-Personenverkehr AG" → ["obb", "personenverkehr", "ag"].
    static func words(_ name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// "Nicht in MVV integriert", "not in the network": the network's tickets do not apply.
    static func isOutsideNetwork(_ agency: String) -> Bool {
        let w = Set(words(agency))
        return w.contains("nicht") || w.contains("not")
    }

    /// The operator an agency name belongs to. The most specific alias wins, so "DB Regio AG S-Bahn München"
    /// is MVV and not DB.
    static func shop(forOperator agency: String) -> OperatorShop? {
        guard !isOutsideNetwork(agency) else { return nil }
        let agencyWords = Set(words(agency))
        guard !agencyWords.isEmpty else { return nil }
        var best: (shop: OperatorShop, score: Int)?
        for shop in operators {
            for alias in shop.aliases {
                let a = words(alias)
                guard !a.isEmpty, Set(a).isSubset(of: agencyWords) else { continue }
                let score = a.count * 1000 + alias.count
                if score > (best?.score ?? -1) { best = (shop, score) }
            }
        }
        return best?.shop
    }

    static func named(_ name: String) -> OperatorShop? { operators.first { $0.name == name } }

    /// The country a ride starts in: from the stop ID (national ID or feed name), else from its time zone.
    static func country(of leg: Leg) -> String? {
        for place in [leg.from, leg.to] {
            if let area = StopArea(stopId: place.stopId) { return area.country }
        }
        return leg.from.tz.flatMap { countryOfTimeZone[$0] }
    }

    /// The national railway for a train whose operator is unknown; nil for buses, trams and other modes.
    static func nationalRail(for leg: Leg) -> OperatorShop? {
        guard ModeGroup.of(leg.mode) == .train || leg.mode == "SUBURBAN", let country = country(of: leg) else { return nil }
        if country == "gb" { return britishRail }
        return nationalRail[country].flatMap(named)
    }

    /// A web search for the operator's tickets, for operators Publit does not know. Only the operator's name
    /// goes to the search engine, and only when the user taps.
    static func searchURL(forOperator name: String) -> URL? {
        var c = URLComponents(string: "https://duckduckgo.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: "\(name) tickets")]
        return c.url
    }
}

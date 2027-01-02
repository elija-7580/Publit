import Foundation

/// Shared line styling data for legs and departures. Colour types live in RouteStyle.swift (SwiftUI).
protocol RouteStyled {
    var mode: String { get }
    var routeColor: String? { get }
    var routeTextColor: String? { get }
    var routeShortName: String? { get }
    var displayName: String? { get }
    /// Long route name; some feeds keep the train category only there ("rjx 66").
    var routeLongName: String? { get }
    /// GTFS route ID; some feeds encode the public line only there (see `TransitLabels.line(fromRouteId:)`).
    var routeId: String? { get }
    /// GTFS `trip_short_name`: the train's own number in many rail feeds ("RE_6 - 2625" at Trenord).
    var tripShortName: String? { get }
    /// Operator of the line, for its own colours when the feed has none (`TrainBrand`).
    /// Own names, so a type's non-optional `tripId` is never shadowed by a protocol default.
    var brandAgency: String? { get }
    /// MOTIS trip ID; it names the feed ("…_at-Railway-…"), so the country of a train without colours.
    var brandTripId: String? { get }
    /// Where the line runs, for a city network's colour when the data names no operator (live map, #434).
    var brandPoint: LatLon? { get }
}

extension RouteStyled {
    var brandPoint: LatLon? { nil }
    /// The compact, operator-defined line identifier. Never use a destination as a line name.
    var routeLongName: String? { nil }
    var routeId: String? { nil }
    var tripShortName: String? { nil }
    var brandAgency: String? { nil }
    var brandTripId: String? { nil }

    var lineName: String {
        if let line = TransitLabels.line(fromRouteId: routeId) { return line }
        if VehicleKind.railModes.contains(mode),
           let train = TransitLabels.trainName(short: routeShortName, display: displayName, longName: routeLongName) {
            return train
        }
        return TransitLabels.lineName(TransitLabels.clean(routeShortName) ?? TransitLabels.clean(displayName), mode: mode)
            ?? ModeStyle.label(mode)
    }

    /// Additional service identity (e.g. ICE 615), retained separately from the line badge.
    var serviceDetail: String? {
        guard let display = TransitLabels.clean(displayName),
              TransitLabels.identity(display) != TransitLabels.identity(lineName) else { return tripNumberDetail }
        // "xpress 66" under "RJX 66": the same train, written worse.
        if let n = TransitLabels.trainNumber(display), n == TransitLabels.trainNumber(lineName) { return nil }
        return display
    }

    /// The train number next to the line ("RE6" · "RE 2625"): in Italy riders find their train on the
    /// station board by this number. Trenord's badge only says the line, the number is in
    /// `trip_short_name` ("RE_6 - 2625"). Nil off the rails and when the badge already shows it.
    var tripNumberDetail: String? {
        guard let number = tripNumber else { return nil }
        let code = String((TransitLabels.clean(tripShortName) ?? "").prefix { $0.isLetter }).uppercased()
        return VehicleKind.categories[code] != nil ? "\(code) \(number)" : number
    }

    /// Just the number of `tripNumberDetail` ("2625"), for "RE6 · 2625".
    var tripNumber: String? {
        guard VehicleKind.railModes.contains(mode),
              let short = TransitLabels.clean(tripShortName?.replacingOccurrences(of: "_", with: " ")),
              let number = TransitLabels.trainNumber(short), number.count >= 3 else { return nil }
        if TransitLabels.trainNumber(lineName) == number { return nil }
        if let display = TransitLabels.clean(displayName), TransitLabels.trainNumber(display) == number { return nil }
        return number
    }

    /// Feeds without route colours (e.g. many Italian operators) still get a clear colour per mode.
    /// Trains without an operator colour get one by their kind (wish #40): the Dutch feed files
    /// Sprinters and Intercitys alike as REGIONAL_RAIL without colours, so both were the same orange,
    /// close to the orange of a delay.
    var lineColors: LineColors.Pair {
        LineColors.resolve(routeColor: routeColor, routeTextColor: routeTextColor,
                           fallback: ModeStyle.fallbackHex(self))
    }

}

enum ModeStyle {
    private static let streetModes: Set<String> = [
        "WALK", "BIKE", "RENTAL", "CAR", "HGV", "CAR_PARKING", "CAR_DROPOFF"
    ]

    static func isTransit(_ mode: String) -> Bool { !streetModes.contains(mode) }

    static func symbol(_ mode: String) -> String {
        switch mode {
        case "WALK": return "figure.walk"
        case "BIKE", "RENTAL": return "bicycle"
        case "CAR", "CAR_PARKING", "CAR_DROPOFF", "ODM", "RIDE_SHARING", "HGV": return "car.fill"
        case "BUS", "COACH", "FLEX": return "bus.fill"
        case "TRAM": return "tram.fill"
        case "SUBWAY": return "tram.fill.tunnel"
        // The S-Bahn as in the mode chips (`ModeGroup.suburban`); it was drawn as a mainline train.
        // "METRO" is the S-Bahn's old MOTIS name (API before v5).
        case "SUBURBAN", "METRO": return "lightrail.fill"
        case "FERRY": return "ferry.fill"
        case "AIRPLANE": return "airplane"
        case "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR": return "cablecar.fill"
        default: return "train.side.front.car"
        }
    }

    static func label(_ mode: String) -> String {
        switch mode {
        case "WALK": return L10n.t("Walk")
        case "BIKE": return L10n.t("Bike")
        case "RENTAL": return L10n.t("Rental")
        case "CAR": return L10n.t("Car")
        case "BUS": return L10n.t("Bus")
        case "COACH": return L10n.t("Coach")
        case "FLEX": return L10n.t("Bus")
        case "TRAM": return L10n.t("Tram")
        case "SUBWAY": return L10n.t("Metro")
        case "FERRY": return L10n.t("Ferry")
        case "AIRPLANE": return L10n.t("Flight")
        case "SUBURBAN", "METRO": return L10n.t("S-Bahn")
        // On-demand rides and whatever a feed files as "other" (monorails, lifts) are no trains.
        case "ODM", "RIDE_SHARING", "OTHER": return L10n.t("Other")
        case "HIGHSPEED_RAIL": return L10n.t("High-speed")
        case "NIGHT_RAIL": return L10n.t("Night train")
        case "FUNICULAR": return L10n.t("Funicular")
        case "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR": return L10n.t("Cable car")
        default: return L10n.t("Train")
        }
    }

    /// How a stretch without a line is covered. Its sentence follows from this: until build 135 every
    /// such stretch said "Walk to …", also under the symbol of a bicycle or a car (#308).
    enum StreetMove: Equatable, Sendable { case walk, cycle, drive, ride }

    /// A hired vehicle counts as what it is: a bike is cycled, a car driven, a scooter or moped ridden.
    static func streetMove(_ mode: String, rental: RentalKind? = nil) -> StreetMove {
        switch mode {
        case "BIKE": return .cycle
        case "CAR", "CAR_PARKING", "CAR_DROPOFF", "HGV": return .drive
        case "RENTAL":
            switch rental {
            case .bicycle?, .cargoBicycle?: return .cycle
            case .car?: return .drive
            default: return .ride
            }
        default: return .walk
        }
    }

    /// "Walk to Karlsplatz", "Cycle to Karlsplatz", "Drive to Karlsplatz", "Ride to Karlsplatz".
    static func goTo(_ target: String, mode: String, rental: RentalKind? = nil) -> String {
        switch streetMove(mode, rental: rental) {
        case .walk: return L10n.f("Walk to %@", target)
        case .cycle: return L10n.f("Cycle to %@", target)
        case .drive: return L10n.f("Drive to %@", target)
        case .ride: return L10n.f("Ride to %@", target)
        }
    }

    /// The stretch with how long it takes: "Walk 5 min", otherwise the vehicle, "Bike 12 min", "Car 4 min",
    /// "E-scooter 6 min". `duration` comes formatted, so this file needs no formatter in the widgets.
    static func streetText(_ mode: String, rental: RentalKind? = nil, duration: String) -> String {
        if streetMove(mode, rental: rental) == .walk { return L10n.f("Walk %@", duration) }
        let vehicle = mode == "RENTAL" ? (rental ?? .other).title : label(mode)
        return "\(vehicle) \(duration)"
    }

    /// The symbol of a stretch without a line: the hired vehicle's own, else the mode's.
    static func streetSymbol(_ mode: String, rental: RentalKind? = nil) -> String {
        mode == "RENTAL" ? (rental ?? .other).symbol : symbol(mode)
    }

    /// How far a train goes, from its category ("Intercity", "IC 3037", "ICE 615", "Sprinter"), for its
    /// colour when the feed has none (wish #40).
    enum RailTier: Equatable, Sendable { case highSpeed, intercity, night, regional }

    private static let highSpeedCodes: Set<String> = ["ICE", "ECE", "RJ", "RJX", "TGV", "INOUI", "OUIGO", "FR", "FA",
                                                      "AVE", "EST", "ES", "THA", "EUROSTAR", "RAILJET", "FRECCIAROSSA"]
    private static let intercityCodes: Set<String> = ["IC", "ICD", "INTERCITY", "EC", "IR", "IRE", "INTERREGIO", "WB",
                                                      "FLX", "FB", "ALVIA", "SC", "EX", "ICN", "ICL", "EIC", "TLK", "IC DIRECT"]
    private static let nightCodes: Set<String> = ["NJ", "EN", "NIGHTJET", "EURONIGHT"]

    /// The tier of a train from its mode and the names it carries; nil off the rails and for S-Bahn.
    static func railTier(_ s: RouteStyled) -> RailTier? {
        switch s.mode {
        case "HIGHSPEED_RAIL": return .highSpeed
        case "NIGHT_RAIL": return .night
        case "SUBURBAN", "METRO": return nil
        default: break
        }
        guard VehicleKind.railModes.contains(s.mode) || s.mode == "RAIL" else { return nil }
        for value in [s.routeShortName, s.displayName, s.tripShortName] {
            guard let value = TransitLabels.clean(value) else { continue }
            let word = String(value.prefix { $0.isLetter }).uppercased()
            if highSpeedCodes.contains(word) { return .highSpeed }
            if nightCodes.contains(word) { return .night }
            if intercityCodes.contains(word) { return .intercity }
        }
        return s.mode == "LONG_DISTANCE" ? .intercity : .regional
    }

    /// The colour for a line without its own: by train tier on the rails, else by mode.
    static func fallbackHex(_ s: RouteStyled) -> String {
        if let brand = TrainBrand.hex(mode: s.mode, line: s.lineName, routeId: s.routeId, tripId: s.brandTripId, agency: s.brandAgency, at: s.brandPoint) {
            return brand
        }
        switch railTier(s) {
        case .highSpeed: return "9E1B32"
        case .intercity: return "1D3F8F"
        case .night: return "33308C"
        case .regional: return "17707F"
        case nil: return defaultHex(s.mode)
        }
    }

    /// Fallback line colour when the feed has none.
    static func defaultHex(_ mode: String) -> String {
        switch mode {
        case "BUS", "COACH", "FLEX": return "2973CC"
        case "TRAM": return "CC2633"
        case "SUBWAY": return "5940B3"
        case "FERRY": return "0D8CA6"
        case "SUBURBAN", "METRO": return "1A8C4D"
        case "HIGHSPEED_RAIL": return "9E1B32"
        // Intercity blue (wish #40): long-distance trains are no longer the high-speed red.
        case "LONG_DISTANCE": return "1D3F8F"
        case "NIGHT_RAIL": return "33308C"
        case "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR": return "A15C0F"
        case "AIRPLANE": return "1F6FA8"
        case "ODM", "RIDE_SHARING": return "7A3DB8"
        case "WALK", "BIKE", "RENTAL", "CAR", "CAR_PARKING", "CAR_DROPOFF", "HGV": return "8E8E93"
        // Regional and other rail: teal, not orange, which stands for delays (wish #40).
        default: return "17707F"
        }
    }
}

/// The word for where a vehicle leaves from (tester feedback 12.12.2026: "Steig → Gleis?"). Some
/// languages have two: in German a train, S-Bahn or U-Bahn leaves from a "Gleis", a bus or tram from a
/// "Steig". The catalog's texts use the general word ("Platform", German "Steig"); for a ride on
/// rails it is swapped for the rail word ("Platform (train)", German "Gleis"). Where a language
/// has one word for both, the two entries are the same and nothing changes.
enum PlatformWord {
    static func isRail(_ mode: String?) -> Bool {
        guard let mode else { return false }
        return mode.contains("RAIL") || ["SUBURBAN", "SUBWAY", "METRO", "LONG_DISTANCE"].contains(mode)
    }

    /// A finished text about a platform, in the words of the ride's kind.
    static func fit(_ text: String, mode: String?) -> String {
        guard isRail(mode) else { return text }
        return swap(text, general: L10n.t("Platform"), rail: L10n.t("Platform (train)"))
    }

    /// A catalog text with arguments: the word is swapped in the text itself, before line, stop and
    /// direction names are filled in, so a train towards "Steigerwald" keeps its name.
    static func f(_ key: String, _ args: Any..., mode: String?) -> String {
        L10n.filled(fit(L10n.t(key), mode: mode), args)
    }

    /// Only for texts without names in them (catalog texts before their arguments are filled in).
    static func swap(_ text: String, general: String, rail: String) -> String {
        guard general != rail, !general.isEmpty, !rail.isEmpty, rail != "Platform (train)" else { return text }
        return text.replacingOccurrences(of: general, with: rail)
    }

    /// "Platform 5" ("Gleis 5", "Steig 5").
    static func long(_ track: String, mode: String?) -> String { f("Platform %@", track, mode: mode) }
    /// "Pl. 5".
    static func short(_ track: String, mode: String?) -> String { f("Pl. %@", track, mode: mode) }
}

/// A headsign describes the vehicle's actual advertised direction, not the passenger's alighting stop.
enum TransitLabels {
    /// The Austrian rail feed puts the train number in `route_short_name` ("R 6046", "REX 2248"),
    /// while the public line ("R 44", "REX 3", as on station boards and in the ÖBB app) is only
    /// part of the route ID: `at-Railway-…_3-R44-N-j26-1…`, `…_2-RX3-W-j26-1…`.
    /// S-Bahn routes already have the line as short name; long-distance codes (A13, WB1) are internal.
    static func line(fromRouteId routeId: String?) -> String? {
        guard let routeId, routeId.hasPrefix("at-Railway-"),
              let underscore = routeId.firstIndex(of: "_") else { return nil }
        let parts = routeId[routeId.index(after: underscore)...].split(separator: "-", maxSplits: 2)
        guard parts.count == 3, parts[0].allSatisfy(\.isNumber) else { return nil }
        let token = parts[1]
        for (code, label) in [("RX", "REX"), ("R", "R")] where token.hasPrefix(code) {
            let number = token.dropFirst(code.count)
            guard !number.isEmpty, number.count <= 3, number.allSatisfy(\.isNumber) else { return nil }
            return "\(label) \(number)"
        }
        return nil
    }

    static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    static func identity(_ value: String) -> String {
        value.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The same platform in two spellings. One source names the sections a train stops at ("9 D-G"), another
    /// only the platform ("9"); two different sections ("9 A-C", "9 D-G") stay different.
    static func samePlatform(_ a: String, _ b: String) -> Bool {
        if identity(a) == identity(b) { return true }
        let (x, y) = (sections(a), sections(b))
        return x.platform == y.platform && x.named != y.named
    }

    /// "9 D-G" → platform "9" with its sections named; "9", "1a" and "9 Süd" have none.
    private static func sections(_ value: String) -> (platform: String, named: Bool) {
        let words = value.uppercased().split(whereSeparator: \.isWhitespace)
        guard words.count > 1, words[0].allSatisfy(\.isNumber),
              words.dropFirst().joined().allSatisfy({ ("A"..."I").contains($0) || $0 == "-" }) else { return (identity(value), false) }
        return (String(words[0]), true)
    }

    /// The line name as riders know it. Paris publishes its two short metro lines as "3B" and "7B";
    /// on the platforms and maps they are "3bis" and "7bis".
    static func lineName(_ raw: String?, mode: String) -> String? {
        guard let raw else { return nil }
        if mode == "SUBWAY" || mode == "METRO", raw.count >= 2, raw.hasSuffix("B"),
           raw.dropLast().allSatisfy(\.isNumber) {
            return raw.dropLast() + "bis"
        }
        return raw
    }

    /// A train's name as on the departure board, from feeds that each fill the fields differently:
    /// - DB puts an internal line number in the short name ("29") and the train in the display name ("ICE 1006");
    /// - MÁV leaves the short name empty and writes "xpress 66" with the category in the long name ("rjx 66").
    /// Nil when the short name is already right ("RJX 161", "RE1", "S26").
    static func trainName(short: String?, display: String?, longName: String?) -> String? {
        let short = clean(short), display = clean(display)
        guard let display else { return nil }
        let number = trainNumber(display)
        // The category from the long name when the display name's own word is not a category.
        if let number, VehicleKind.categoryName(display) == nil,
           let code = clean(longName)?.split(separator: " ").first.map({ String($0).uppercased() }),
           VehicleKind.categories[code] != nil {
            return "\(code) \(number)"
        }
        guard let short else { return display }
        // "29" next to "ICE 1006": an internal number, not what is written on the train. The badge
        // shows the category like other feeds ("ICE"), the train itself stays beside it.
        if short.allSatisfy(\.isNumber), display.contains(where: \.isLetter), number != nil, short != number {
            let code = String(display.prefix { $0.isLetter }).uppercased()
            return VehicleKind.categories[code] != nil ? code : display
        }
        return nil
    }

    /// The train number at the end of a name ("ICE 1006" → "1006"); nil without one.
    static func trainNumber(_ value: String) -> String? {
        let last = value.split(separator: " ").last.map(String.init) ?? value
        let digits = String(last.reversed().prefix { $0.isNumber }.reversed())
        return digits.count >= 2 ? digits : nil
    }

    /// The direction to show. Some feeds put an internal service code in the headsign instead of a
    /// destination (Paris RER: "ZEMA", "NEGE", "PEZZ"); then the trip's last stop says where it goes.
    static func direction(headsign: String?, tripEnd: String?) -> String? {
        // No headsign stays no direction: guessing one has misled before (see TransitEnhancementTests).
        guard let h = clean(headsign), let end = clean(tripEnd) else { return clean(headsign) }
        return isServiceCode(h) && identity(h) != identity(end) ? end : h
    }

    /// Three to five capital letters and nothing else: a mission code, not a place name.
    static func isServiceCode(_ value: String) -> Bool {
        (3...5).contains(value.count) && value.allSatisfy { $0.isASCII && $0.isUppercase && $0.isLetter }
    }
}

/// What kind of vehicle a ride is. For someone in a wheelchair a Railjet and an old regional train
/// are different trips, so the category and the vehicle's own step-free flag are shown with the ride.
struct VehicleKind: Equatable, Sendable {
    enum Access: Equatable, Sendable { case accessible, notAccessible, unknown }

    /// Train category as printed on timetables ("Railjet Xpress", "Intercity"), nil when not known.
    let category: String?
    /// The mode in words ("Regional train", "Metro").
    let modeLabel: String
    let access: Access

    /// Category codes at the start of a train number ("RJX 161", "REX 9563", "ICE615").
    static let categories: [String: String] = [
        "RJX": "Railjet Xpress", "RJ": "Railjet", "ICE": "ICE", "ECE": "EuroCity-Express", "IC": "Intercity",
        "EC": "EuroCity", "EN": "EuroNight", "NJ": "Nightjet", "CJX": "Cityjet Xpress", "REX": "Regionalexpress",
        "RE": "Regional-Express", "RB": "Regionalbahn", "WB": "Westbahn", "FLX": "Flixtrain", "TGV": "TGV",
        "OUIGO": "OUIGO", "IRE": "Interregio-Express", "IR": "InterRegio", "FR": "Frecciarossa", "FA": "Frecciargento",
        "FB": "Frecciabianca", "RV": "Regionale Veloce", "AVE": "AVE", "ALVIA": "Alvia", "EST": "Eurostar",
        "TER": "TER", "INTERCITY": "Intercity", "INOUI": "TGV INOUI", "TL": "Transilien", "SC": "SuperCity", "EX": "Express", "RR": "Rychlík", "OS": "Osobní vlak",
    ]

    static let railModes: Set<String> = ["HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL",
                                         "NIGHT_RAIL", "RAIL", "SUBURBAN"]

    static func of(_ leg: Leg) -> VehicleKind {
        let access: Access
        switch leg.wheelchairAccessible {
        case "ACCESSIBLE": access = .accessible
        case "NOT_ACCESSIBLE": access = .notAccessible
        default: access = .unknown
        }
        let category = railModes.contains(leg.mode)
            ? [leg.lineName, leg.tripShortName, leg.displayName, leg.routeShortName].lazy.compactMap(categoryName).first
            : nil
        return VehicleKind(category: category, modeLabel: label(leg.mode), access: access)
    }

    /// "RJX 161" → "Railjet Xpress"; nil for plain numbers, line names ("S7" stays a line) and unknown codes.
    static func categoryName(_ value: String?) -> String? {
        guard let value = TransitLabels.clean(value) else { return nil }
        let code = String(value.prefix { $0.isLetter }).uppercased()
        guard !code.isEmpty, code.count < value.count || categories[code] != nil else { return nil }
        return categories[code]
    }

    static func label(_ mode: String) -> String {
        switch mode {
        case "HIGHSPEED_RAIL": return L10n.t("High-speed train")
        case "LONG_DISTANCE": return L10n.t("Long-distance train")
        case "REGIONAL_RAIL", "REGIONAL_FAST_RAIL": return L10n.t("Regional train")
        default: return ModeStyle.label(mode)
        }
    }

    /// "Railjet Xpress · High-speed train", or just the mode.
    var summary: String {
        guard let category, TransitLabels.identity(category) != TransitLabels.identity(modeLabel) else { return modeLabel }
        return "\(category) · \(modeLabel)"
    }

    var accessText: String? {
        switch access {
        case .accessible: return L10n.t("Wheelchair accessible")
        case .notAccessible: return L10n.t("Not wheelchair accessible")
        case .unknown: return nil
        }
    }
}

/// The colours riders know trains by, for feeds that give none: the Austrian rail feed has no colours at
/// all, so the S-Bahn Wien was drawn in the German S-Bahn green and the Railjet in a generic red (Dec 2026).
/// Operators' own sign and map colours; a colour in the feed always wins.
enum TrainBrand {
    /// ÖBB S-Bahn sign blue, as on Apple's transit map of Vienna.
    static let austrianSBahn = "0067B3"
    /// S45 (Vorortelinie): light green on the Vienna network maps of ÖBB and Wiener Linien.
    static let viennaS45 = "6CB33F"
    /// ÖBB red: Railjet and Railjet Xpress.
    static let oebbRed = "E2002A"
    /// ÖBB Nightjet blue.
    static let nightjet = "1B2A5B"
    /// DB S-Bahn green.
    static let germanSBahn = "008D4F"

    /// "S45", "S 7", "S2A".
    static func isSLine(_ compact: String) -> Bool {
        guard compact.hasPrefix("S"), compact.count >= 2, compact.count <= 5 else { return false }
        let rest = compact.dropFirst()
        guard let first = rest.first, first.isNumber else { return false }
        return rest.allSatisfy { $0.isNumber || ($0.isLetter && $0 == rest.last) }
    }

    /// Country of a train from its feed, as MOTIS names it in route and trip IDs ("at-Railway-…",
    /// "20261205_06:12_at-Railway-…", "de-DELFI_…").
    static func country(routeId: String?, tripId: String?) -> String? {
        for id in [routeId, tripId].compactMap({ $0 }) {
            for part in id.split(separator: "_") {
                let p = part.split(separator: "-", maxSplits: 1)
                if p.count == 2, p[0].count == 2, p[0].allSatisfy({ $0.isLetter && $0.isLowercase }) { return String(p[0]) }
            }
        }
        return nil
    }

    static func isOebb(_ agency: String?) -> Bool {
        let w = (agency ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return w.contains("oebb") || w.contains("obb") || (w.contains("osterreichische") && w.contains("bundesbahnen"))
    }

    /// Vienna U-Bahn, as in Wiener Linien's own open timetable. The Austrian feed carried these until the
    /// 2027 timetable (U1 `e3000f`, U4 `319f49`); since 12.12.2026 it has no line colours at all and
    /// every U-Bahn line came out in the fallback purple.
    static let viennaUBahn: [String: String] = [
        "U1": "E3000F", "U2": "A862A4", "U3": "EF7C00", "U4": "319F49", "U5": "008F95", "U6": "9D6830",
    ]

    /// Wiener Linien tram red and bus blue, and the Badner Bahn (Wiener Lokalbahnen), from the
    /// route colours in Wiener Linien's own open timetable (wienerlinien.at/ogd_realtime, CC BY 4.0,
    /// read 12.12.2026). Night buses ("N25") have no colour there and keep the usual fallback.
    static let viennaTram = "C00808"
    static let viennaBus = "0A295D"

    /// One row per city network (#434): its operator, where it runs, which lines, which colour. A new city is a
    /// row here, taken only from an official source (operator timetable or network map with stated values).
    struct Network: Sendable {
        let operatorWords: [String]
        /// Where the network runs: lines without an operator name (the live map has none) count here only.
        let minLat: Double, minLon: Double, maxLat: Double, maxLon: Double
        let modes: Set<String>
        /// The colour of a line with the operator named in the data.
        let hex: @Sendable (String) -> String?
        /// The colour without it, inside the area: stricter, so regional lines of other operators keep their colour.
        let hexWithoutOperator: @Sendable (String) -> String?

        /// One colour for all lines of a mode.
        init(operatorWords: [String], minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, mode: String, hex: String,
             line: @escaping @Sendable (String) -> Bool, lineWithoutOperator: @escaping @Sendable (String) -> Bool) {
            self.operatorWords = operatorWords
            (self.minLat, self.minLon, self.maxLat, self.maxLon) = (minLat, minLon, maxLat, maxLon)
            modes = [mode]
            self.hex = { line($0) ? hex : nil }
            hexWithoutOperator = { lineWithoutOperator($0) ? hex : nil }
        }

        /// A colour per line; a line not in `colors` keeps the usual fallback.
        init(operatorWords: [String], minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, modes: Set<String>,
             colors: [String: String]) {
            self.operatorWords = operatorWords
            (self.minLat, self.minLon, self.maxLat, self.maxLon) = (minLat, minLon, maxLat, maxLon)
            self.modes = modes
            hex = { colors[$0.uppercased().replacingOccurrences(of: " ", with: "")] }
            hexWithoutOperator = hex
        }

        func contains(_ p: LatLon) -> Bool { p.lat >= minLat && p.lat <= maxLat && p.lon >= minLon && p.lon <= maxLon }
    }

    /// LINZ AG LINIEN, from their own "Verkehrslinienplan" valid from January 2027 (day and night map, vector PDF in
    /// sRGB, linzag.at/media/dokumente/linien_1/infomaterial_1/linien-linienfahrplan.pdf and …-nacht.pdf, read
    /// 02.01.2027): the fill of each line's badge.
    static let linzLines: [String: String] = [
        "1": "E52F75", "2": "CC80B0", "3": "A5027D", "4": "C1004C", "50": "008035", "N82": "C77DB5",
        "N84": "C40453", "11": "EE7F00", "12": "008C43", "17": "EE7F00", "18": "0087C9", "19": "ED87B2",
        "25": "C9920B", "26": "0087C9", "27": "AFC551", "33": "D09DA4", "33A": "D09DA4", "38": "EE7F00",
        "41": "CD071E", "43": "5EC5ED", "45": "CD071E", "46": "5EC5ED", "N83": "0095DA", "70": "944B24",
        "71": "944B24", "72": "944B24", "73": "944B24", "77": "944B24", "101": "E0B229", "102": "56AB27",
        "103": "56AB27", "104": "E0B229", "105": "56AB27", "106": "56AB27", "107": "E0B229", "108": "E0B229",
        "150": "E0B229", "191": "56AB27", "192": "E0B229", "194": "56AB27",
    ]

    /// Innsbrucker Verkehrsbetriebe and Stubaitalbahn, from the RGB values of IVB's own line overview, valid from
    /// 13.12.2026 (ivb.at/fahrgast/linien/linienuebersicht, read 02.01.2027).
    static let innsbruckLines: [String: String] = [
        "1": "EDACAF", "2": "CA455F", "2A": "CA455F", "3": "D26F7A", "5": "8C4A5C", "6": "0B6D38",
        "STB": "640016", "HBB": "EE88BA", "A": "0073A2", "C": "89CEEA", "D": "F8A500", "F": "8B13AB", "FX": "8B13AB",
        "J": "B457B4", "K": "DBB3E5", "M": "DB8A48", "R": "EE6700", "T": "7FC700", "W": "00A759",
        "N1": "004572", "N2": "004572", "N3": "004572", "N7": "004572", "N8": "004572",
    ]

    /// Klagenfurt Mobil (KMG), from the colours of the line signs on KMG's own timetable page
    /// (klagenfurtmobil.at/fahrplaene/fahrplaene-linien-standplaetze, read 02.01.2027).
    static let klagenfurtLines: [String: String] = [
        "A": "1D724A", "B": "89C1CA", "C": "E6331C", "1": "A8A8A7", "2": "F18702", "3": "81412B",
        "4": "96B522", "5": "8B559D", "6": "034486", "7": "BC6364", "8": "CFB01A", "9": "766F35",
        "10": "016589", "20": "3491AC", "66": "5B4300",
    ]

    /// Vienna's city buses are "13A", "59B"; the regional buses of other operators there are numbers ("200").
    private static func isViennaCityBus(_ line: String) -> Bool {
        let u = line.uppercased().replacingOccurrences(of: " ", with: "")
        guard let last = u.last, last.isLetter, u.count >= 2, u.count <= 3 else { return false }
        return u.dropLast().allSatisfy(\.isNumber)
    }

    private static func isBadnerBahn(_ line: String) -> Bool {
        let u = line.uppercased()
        return u == "WLB" || u.contains("BADNER")
    }

    static let networks: [Network] = [
        // Wiener Linien trams, red; the Badner Bahn runs on their tracks but is its own line.
        Network(operatorWords: ["wiener linien"], minLat: 48.10, minLon: 16.17, maxLat: 48.33, maxLon: 16.58, mode: "TRAM", hex: viennaTram,
                line: { !isBadnerBahn($0) }, lineWithoutOperator: { !isBadnerBahn($0) }),
        // Wiener Linien buses, blue; night buses ("N25") have no colour in their timetable.
        Network(operatorWords: ["wiener linien"], minLat: 48.10, minLon: 16.17, maxLat: 48.33, maxLon: 16.58, mode: "BUS", hex: viennaBus,
                line: { !$0.uppercased().hasPrefix("N") }, lineWithoutOperator: isViennaCityBus),
        // Badner Bahn (Wiener Lokalbahnen), Vienna Oper to Baden.
        Network(operatorWords: ["wiener lokalbahnen"], minLat: 47.98, minLon: 16.17, maxLat: 48.33, maxLon: 16.58, mode: "TRAM", hex: viennaBus,
                line: { _ in true }, lineWithoutOperator: isBadnerBahn),
        Network(operatorWords: ["linz linien"], minLat: 48.20, minLon: 14.17, maxLat: 48.37, maxLon: 14.40, modes: ["TRAM", "BUS"], colors: linzLines),
        // With the Stubaitalbahn down to Fulpmes.
        Network(operatorWords: ["ivb und stubaitalbahn"], minLat: 47.14, minLon: 11.30, maxLat: 47.30, maxLon: 11.47, modes: ["TRAM", "BUS", "FUNICULAR"], colors: innsbruckLines),
        Network(operatorWords: ["klagenfurt mobil"], minLat: 46.56, minLon: 14.22, maxLat: 46.68, maxLon: 14.40, modes: ["BUS"], colors: klagenfurtLines),
        // Graz: its feed has line colours again (2027 timetable). Salzburg: the official maps are CMYK print files
        // without a colour profile, so they state no screen colour; no row until there is a source with values.
    ]

    /// A city network's colour: by its operator, or, where the data names none (the live map), by an
    /// Austrian line inside the network's area (#434).
    static func cityNetwork(mode: String, line: String, agency: String?, country: String? = nil, at point: LatLon? = nil) -> String? {
        let a = (agency ?? "").lowercased()
        for n in networks where n.modes.contains(mode) {
            if !a.isEmpty {
                if n.operatorWords.contains(where: a.contains), let hex = n.hex(line) { return hex }
            } else if country == "at", let point, n.contains(point), let hex = n.hexWithoutOperator(line) {
                return hex
            }
        }
        return nil
    }

    /// Nil: no brand colour known, the usual fallback by train tier or mode applies.
    static func hex(mode: String, line: String, routeId: String?, tripId: String?, agency: String?, at point: LatLon? = nil) -> String? {
        if mode == "SUBWAY" {
            guard country(routeId: routeId, tripId: tripId) == "at" else { return nil }
            return viennaUBahn[line.uppercased().replacingOccurrences(of: " ", with: "")]
        }
        if let network = cityNetwork(mode: mode, line: line, agency: agency,
                                       country: point == nil ? nil : country(routeId: routeId, tripId: tripId), at: point) { return network }
        guard VehicleKind.railModes.contains(mode) || mode == "RAIL" || mode == "SUBURBAN" || mode == "METRO" else { return nil }
        let country = country(routeId: routeId, tripId: tripId)
        let compact = line.uppercased().replacingOccurrences(of: " ", with: "")
        let isS = mode == "SUBURBAN" || mode == "METRO" || isSLine(compact)
        if country == "at" || isOebb(agency) {
            if isS { return compact == "S45" ? viennaS45 : austrianSBahn }
            let word = String(compact.prefix { $0.isLetter })
            if word == "RJ" || word == "RJX" { return oebbRed }
            if word == "NJ" || word == "EN" || mode == "NIGHT_RAIL" { return nightjet }
            return nil
        }
        if country == "de", isS { return germanSBahn }
        return nil
    }
}

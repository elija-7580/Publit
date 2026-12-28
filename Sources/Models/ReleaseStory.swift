import Foundation

/// The interactive "What's new" after a bigger update: a short story of cards, each with a small
/// live demo of the feature and a way to try it (concept: Notion "Update-Screen – Konzept & Standard").
/// Builds without a story fall back to the plain note from `WhatsNew.entries`.
/// All texts are catalog keys (English source) and translated in Localizable.xcstrings.
struct ReleaseStory: Sendable, Identifiable {
    /// Who asked for a card: shown as its chip.
    enum Credit: String, Sendable, Hashable {
        /// Asked for by users (Reddit, the wish list, mail).
        case community
        /// Asked for by TestFlight testers.
        case testers
        /// New, without a recorded request.
        case new
    }

    /// The small live demo on a card. Sample names stay as they are; they are not translated.
    enum Demo: Sendable, Hashable {
        /// A query types itself, then the matching address appears on top.
        case typing(query: String, result: String, detail: String)
        /// Drag a handle between the old and the new layout.
        case beforeAfter
        /// Turn left or right; the beam on the map turns with you.
        case compass
        /// Tap a pass; rides it does not cover disappear from the list.
        case tickets
        /// A vehicle moves along the line and the alert comes one stop early.
        case getOff
        /// Place names change, the app stays the same.
        case places([String])
        /// Stops in between appear one after the other, each section with its own ride. `overnight` marks
        /// the stop (index) you stay the night at, `arriveBy` the time to be at the last stop.
        case sections(stops: [String], rides: [String], overnight: Int? = nil, arriveBy: String? = nil)
        /// Long-distance trains move along their lines across borders.
        case europe(trains: [String])
        /// Three departures tonight; the last one is marked as the last connection.
        case lastConnection(line: String, times: [String], destination: String)
        /// The live trip's stage card: the platform that counts now and a line saying how fresh the times are.
        case liveGlance(line: String, platform: String, stop: String)
        /// Routes on two days: the date on the first of each day and the weekday's colour on every row.
        case days(times: [String])
        /// The Plan form's three option tiles; "Anywhere nearby" lights up.
        case tiles
        /// A radius around the destination and the stop to be picked up at.
        case radius(stop: String, distance: String, place: String)
        /// The same on a real map around where you are now, with a real stop nearby; `radius` without a location.
        case liveRadius(stop: String, distance: String, place: String)
        /// The train's three parts; the hint moves, "Not right?" picks another part and it is remembered.
        case boarding
        /// Your own cycling speed from the health app makes the bike ride shorter.
        case cyclingSpeed
        /// The live trip as tiles (ride, change, next ride) that swipe on by themselves; minutes count down.
        case liveTiles
        /// Route options as a grid of tiles that light up and can be tapped.
        case routeTiles
        /// A drawn city map: metro and tram lines, every bus fading in, a mode bar, an area without data.
        case cityBuses
        /// Line badges, each drawing its line in the same colour.
        case lineColours
        /// A saved commute: "Leave in" counts down, then a delay comes in and the time to leave moves with it.
        case commute
        /// A ride ahead is cancelled and a better way from the next stop appears.
        case reroute
        /// Your own numbers count up and the months grow as bars.
        case statistics
        /// The vehicles around you; the one you sit in is picked and "Where to now?" follows.
        case onBoard
        /// A country downloads, airplane mode goes on and a route still comes in from the phone.
        case offline
        /// A flight comes in, the time to be at the airport follows and the latest connection lights up.
        case flight
    }

    /// Where "Try it" leads.
    enum Target: String, Sendable, Hashable {
        case nearby, plan
    }

    struct Card: Sendable, Hashable, Identifiable {
        let id: String
        let symbol: String
        let credit: Credit
        let title: String
        let text: String
        let demo: Demo
        let target: Target?
    }

    let version: String
    /// The chip on the intro ("The first update").
    let badge: String
    /// The story belongs to the builds `firstBuild...lastBuild`.
    let firstBuild: Int
    let lastBuild: Int
    let headline: String
    let thanks: String
    /// Bugs fixed in these builds (the list below shows the ones people noticed most).
    let fixCount: Int
    let cards: [Card]
    let fixes: [String]
    /// Smaller new things without their own card, listed above the fixes.
    var alsoNew: [String] = []

    var id: String { version }

    /// Everything new: the cards and the smaller things listed with the fixes.
    var newCount: Int { cards.count + alsoNew.count }

    /// Cards that came from requests (chip "You asked" or "Testers asked").
    var requestedCount: Int { cards.filter { $0.credit != .new }.count }

    /// The story to show after updating from `seen` to `current`: the newest one with a build
    /// that was not seen yet. Nil on a downgrade, the same build, or when no story covers it.
    static func story(seen: Int, current: Int) -> ReleaseStory? {
        guard current > seen else { return nil }
        return all
            .filter { $0.lastBuild > seen && $0.firstBuild <= current }
            .max { $0.lastBuild < $1.lastBuild }
    }

    /// Newest first.
    static let all: [ReleaseStory] = [
        ReleaseStory(
            // Covers all TestFlight builds of 1.3 (the stable release, Elijá 06.12.2026); App Store users come from 1.2 (build 126).
            // Rebuilt for the store release with build 177 (Elijá 20.12.2026: "really only the new features"): every card is a
            // feature 1.2 did not have, no redesigns (tiles, colours) and nothing 1.2 already had (stops in between).
            // Build 179: "every bus on the map" left the story too (Elijá 20.12.2026).
            // Build 187: offline timetables lead the story, "To my flight" gets a card, "Already on board?" moves
            // to "Also new" (Elijá 27.12.2026: resubmit with the offline mode, make the update screen great).
            // At most five cards (concept "Update-Screen"); the rest is listed under "Also new".
            version: "1.3", badge: "The stable update", firstBuild: 127, lastBuild: 187,
            headline: "Ready, even offline.",
            thanks: "Timetables for 36 countries on your phone, commutes that warn you early and a better way when plans change. Most of it came from your feedback. Thank you.",
            fixCount: 33,
            cards: [
                Card(id: "offline", symbol: "wifi.slash", credit: .new,
                     title: "Routes without a network.",
                     text: "Download a country once: routes, departures and stop search then work in 36 countries, even in airplane mode.",
                     demo: .offline, target: .plan),
                Card(id: "commute", symbol: "calendar", credit: .community,
                     title: "Your commute, watched.",
                     text: "Make any route a commute, by when you leave or arrive and on your line: Publit tells you when to go and warns you early about delays.",
                     demo: .commute, target: nil),
                Card(id: "flight", symbol: "airplane", credit: .community,
                     title: "On time for your flight.",
                     text: "Going to the airport? Enter your flight, and Publit tells you when to leave to be there in good time.",
                     demo: .flight, target: .plan),
                Card(id: "reroute", symbol: "arrow.triangle.branch", credit: .community,
                     title: "A better way, in time.",
                     text: "If a ride is cancelled or a change won't work, the live trip offers a better way from the stops ahead.",
                     demo: .reroute, target: nil),
                Card(id: "statistics", symbol: "chart.bar.xaxis", credit: .community,
                     title: "Your own statistics.",
                     text: "Trips, kilometres, the time delays cost you and your year in review, only on your phone.",
                     demo: .statistics, target: nil),
            ],
            fixes: [
                "Platforms, cancellations and live times stay right, also on the watch.",
                "Routes no longer load forever now and then.",
                "Late trains: the live trip stays with you on board.",
                "Vienna's metro lines show their own colours again.",
                "Line colours on the map match the badges again.",
                "A saved trip without rides no longer closes the app.",
            ],
            alsoNew: [
                "Station plans with platforms, lifts and stairs, floor by floor.",
                "Changes include the walk to the platform of your next train.",
                "Caught an earlier train? Pick it during the trip.",
                "Already on board? Tap the tram next to “Where to now?”.",
                "Publit now also speaks Chinese, Japanese, Korean, Arabic and Thai.",
                "Publit in CarPlay, and iCloud keeps your devices in sync.",
            ]),
        ReleaseStory(
            // Only what is new since the last TestFlight builds (feedback on build 118: "not everything in
            // the update screen is new"); stops in between, the lock screen, last connection and own
            // tickets are in the release notes. At most five cards (concept "Update-Screen"); the rest
            // is listed under "Also new".
            version: "1.2", badge: "The big update", firstBuild: 86, lastBuild: 126,
            headline: "Europe, at a glance.",
            thanks: "The rail network on one map, your trip at a glance and dates you can't mix up. Much of it came from your feedback. Thank you.",
            fixCount: 8,
            cards: [
                Card(id: "europe-map", symbol: "globe.europe.africa", credit: .new,
                     title: "All of Europe on one map.",
                     text: "Zoom out to see the rail network and long-distance trains live across borders. Settings → Map turns lines or vehicles off.",
                     demo: .europe(trains: ["RJX 162 · Wien → Zürich", "ICE 29 · München → Wien", "FR 9541 · Milano → Paris"]),
                     target: .nearby),
                Card(id: "live-glance", symbol: "tram.fill", credit: .testers,
                     title: "Your trip at a glance.",
                     text: "The live trip shows your platform, and a line tells you how fresh the times are.",
                     demo: .liveGlance(line: "RJX 162", platform: "4", stop: "Salzburg Hbf"), target: nil),
                Card(id: "anywhere-nearby", symbol: "scope", credit: .community,
                     title: "Picked up nearby.",
                     text: "Choose a radius around your destination, and Publit finds the stop where you can be picked up.",
                     demo: .liveRadius(stop: "Aying", distance: "3.1 km", place: "Hofolding"), target: .plan),
                Card(id: "boarding", symbol: "train.side.front.car", credit: .new,
                     title: "Board in the right spot.",
                     text: "At a change, Publit says where to board. Not right? Tap to correct it.",
                     demo: .boarding, target: .plan),
                Card(id: "cycling-speed", symbol: "bicycle", credit: .community,
                     title: "Your own cycling speed.",
                     text: "Bike routes plan at your pace, taken from Apple Health if you like.",
                     demo: .cyclingSpeed, target: nil),
            ],
            fixes: [
                "Live times update every 30 seconds while you ride.",
                "You can see when live times are out of date.",
                "Routes that have already left are marked.",
                "A route's time is no longer shown twice.",
                "Anywhere nearby opens reliably.",
                "The station map opens reliably again.",
                "\"Arrive by\" no longer swaps where you board and get off.",
                "Areas without timetable data are hatched instead of grey.",
            ],
            alsoNew: [
                "Stops nearby in Shortcuts and Siri, with a radius you choose.",
                "Ask Siri for the route home with Publit.",
                "A guided tour through the app: Settings → Community.",
                "Routes on another day show their date and the weekday's colour.",
                "Route options, Anywhere nearby and Plan in sections sit side by side.",
            ]),
        ReleaseStory(
            version: "0.1.1", badge: "The first update", firstBuild: 66, lastBuild: 85,
            headline: "Built by you.",
            thanks: "Almost everything in this update started as a message, a vote or a bug report. Thank you.",
            fixCount: 32,
            cards: [
                Card(id: "address", symbol: "magnifyingglass", credit: .community,
                     title: "Your address, found.",
                     text: "Street and house number, the way you'd tell a taxi driver.",
                     demo: .typing(query: "Mariahilfer Str 48", result: "Mariahilfer Straße 48", detail: "1070 Wien"),
                     target: .plan),
                Card(id: "search-button", symbol: "hand.tap", credit: .testers,
                     title: "Search where your thumb is.",
                     text: "One big button at the bottom, and routes in timetable order. Drag to compare.",
                     demo: .beforeAfter, target: .plan),
                Card(id: "nearby-map", symbol: "map", credit: .new,
                     title: "Nearby is a map.",
                     text: "Stations around you, and a beam that shows which way you're facing.",
                     demo: .compass, target: .nearby),
                Card(id: "tickets", symbol: "ticket", credit: .new,
                     title: "Routes for your ticket.",
                     text: "Tap a pass: Publit hides the rides it doesn't cover.",
                     demo: .tickets, target: .plan),
                Card(id: "get-off", symbol: "bell.badge", credit: .new,
                     title: "Get off on time.",
                     text: "Publit follows your ride and alerts you one stop before yours.",
                     demo: .getOff, target: nil),
                Card(id: "abroad", symbol: "globe.europe.africa", credit: .new,
                     title: "Same app abroad.",
                     text: "Wherever there's open timetable data, Publit works like at home. Where data is missing, it says so.",
                     demo: .places(["Wien", "Venezia", "Lyon", "Ljubljana", "Praha"]), target: .nearby),
            ],
            fixes: [
                "Home addresses with a house number are found.",
                "Setting Work no longer removes Home.",
                "Routes are in timetable order, the next day is marked.",
                "No walk to the stop you start at or are standing at.",
                "Austrian regional trains show their line, like \"R 44\".",
                "A busy server no longer empties the route list.",
                "Park & Ride no longer drives almost all the way.",
                "With a Deutschlandticket you get all regional routes.",
                "Countdowns are on time after the phone wakes up.",
                "Saved walks keep their path instead of a straight line.",
                "No second vehicle next to you on the live map.",
                "Swipe actions are readable in dark mode.",
            ]),
    ]
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A country whose timetable can be downloaded, as the app knows it without asking anyone: `OfflineAreas.json` comes
/// with the app (`tools/offline/app_list.py` writes it from the published list). So Plan can offer the country you are
/// in, and the list on GitHub is only read once you tap.
struct OfflineSuggestion: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let country: String
    let name: String
    /// Size of the download when the app was built.
    let bytes: Int
    /// Departures per quarter of a degree of latitude and longitude (Vienna: "192,65"): the file that knows most about a place is its country's.
    let near: [String: Int]

    /// The country in the user's language.
    func title(_ locale: Locale = .current) -> String { locale.localizedString(forRegionCode: country) ?? name }

    func departures(near p: LatLon) -> Int {
        guard p.isValidCoordinate else { return 0 }
        return near["\(Int((p.lat * 4).rounded(.down))),\(Int((p.lon * 4).rounded(.down)))"] ?? 0
    }

    static let all: [OfflineSuggestion] = {
        guard let url = ReleaseNotes.defaultBundle.url(forResource: "OfflineAreas", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([OfflineSuggestion].self, from: data)) ?? []
    }()

    /// The country to offer: where you are, or without a position the phone's region. At a border two files know the
    /// place (Bregenz, Konstanz, Maastricht): there the phone's region decides, if it is one of them. Nil when it is on the phone
    /// already, when its card was closed, and where there is no timetable.
    static func pick(at here: LatLon?, region: String?, installed: Set<String>, closed: Set<String>,
                     from list: [OfflineSuggestion] = all) -> OfflineSuggestion? {
        let found: OfflineSuggestion?
        if let here {
            let around = list.map { (area: $0, count: $0.departures(near: here)) }.filter { $0.count > 0 }
            found = around.first { $0.area.country == region }?.area ?? around.max { $0.count < $1.count }?.area
        } else {
            found = list.first { $0.country == region }
        }
        guard let found, !installed.contains(found.id), !closed.contains(found.id) else { return nil }
        return found
    }
}

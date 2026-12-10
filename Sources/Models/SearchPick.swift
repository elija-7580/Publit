// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A rider's pick of a row the map's search found (`POST search/pick` on the map, `RecordSearchPickRequest`): the text that
/// was typed and the place that was picked. The search learns from these counts. Nothing in it names the rider: no account,
/// no install id, no position but the picked place's own. Only rows of the map's own search are sent (`searchKind` is set
/// only by `TransitGraphMapping.geocodes`); an address, an Apple Maps row, a recent or a saved place is never sent.
struct SearchPick: Encodable, Equatable, Sendable {
    let text: String
    let kind: String
    let label: String
    let area: String?
    let category: String?
    let lat: Double
    let lon: Double
    let onestopIds: [String]?
    let caller: String?

    /// The server's length caps (`RecordSearchPickRequest`). A field past its cap answers 400, so every field is cut here.
    enum Cap {
        static let text = 200
        static let label = 300
        static let area = 300
        static let category = 64
        static let onestopIds = 50
        static let onestopId = 100
    }

    /// The kinds the server counts; an address (or anything else) is never sent.
    static let countedKinds: Set<String> = ["station", "settlement", "poi"]

    /// The pick of `match` found by typing `typed`, or nil when it is not sent: no text, a row the map's search did not give,
    /// an address, an unusable position or no label.
    static func of(_ match: GeocodeMatch, typed: String, caller: String? = SearchPickCaller.current) -> SearchPick? {
        let text = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Cap.text))
        guard !text.isEmpty, let kind = match.searchKind, countedKinds.contains(kind) else { return nil }
        guard match.lat.isFinite, match.lon.isFinite, abs(match.lat) <= 90, abs(match.lon) <= 180 else { return nil }
        let label = String(match.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Cap.label))
        guard !label.isEmpty else { return nil }
        let area = (match.areas.first(where: { $0.default == true }) ?? match.areas.first)?.name
        // An id past its cap would name another stop if it were cut: it is left out instead.
        let ids = (match.onestopIds ?? []).filter { !$0.isEmpty && $0.count <= Cap.onestopId }.prefix(Cap.onestopIds)
        return SearchPick(
            text: text, kind: kind, label: label,
            area: area.map { String($0.prefix(Cap.area)) }.flatMap { $0.isEmpty ? nil : $0 },
            category: match.category.map { String($0.prefix(Cap.category)) }.flatMap { $0.isEmpty ? nil : $0 },
            lat: match.lat, lon: match.lon,
            onestopIds: kind == "station" && !ids.isEmpty ? Array(ids) : nil,
            caller: caller.flatMap { SearchPickCaller.isValid($0) ? $0 : nil })
    }
}

/// The search caller (owner, 2026-12-09): a random value made once each time the app starts and held in memory only. It is
/// never stored, never logged and never sent anywhere but with a search pick, so the map can count distinct callers without
/// knowing who they are (it keeps only a keyed hash, at most 30 days).
enum SearchPickCaller {
    static let minLength = 16
    static let maxLength = 64
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// This run's caller: made on first use, gone when the app ends.
    static let current: String = make()

    /// A new random caller of 32 characters (letters, digits, '-' and '_').
    static func make(length: Int = 32) -> String {
        var generator = SystemRandomNumberGenerator()
        let count = min(max(length, minLength), maxLength)
        return String((0..<count).map { _ in alphabet.randomElement(using: &generator)! })
    }

    /// The shape the map accepts: 16 to 64 letters, digits, '-' and '_'.
    static func isValid(_ caller: String) -> Bool {
        (minLength...maxLength).contains(caller.count)
            && caller.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }
}

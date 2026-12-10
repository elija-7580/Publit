// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One country of the map's offline catalogue (`GET map/packs`), as the server sends it (camelCase). A country lists its map
/// file (`{id}.pmtiles`) and, when `scheduleEnabled`, its timetable (`schedule.sqlite`). Built times are event times (UTC); the
/// server may send them without a zone, which is read as UTC, and a country whose pack was never built sends the year 1.
struct MapPackEntry: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var displayName: String = ""
    var sizeBytes: Int64? = nil
    var builtUtc: String? = nil
    var packVersion: Int? = nil
    var mapEnabled: Bool = false
    var hasRouting: Bool = false
    var scheduleEnabled: Bool = false
    var scheduleSizeBytes: Int64? = nil
    var scheduleBuiltUtc: String? = nil
    var scheduleSha256: String? = nil
    var countryId: Int? = nil

    init(id: String, displayName: String = "", sizeBytes: Int64? = nil, builtUtc: String? = nil, packVersion: Int? = nil,
         mapEnabled: Bool = false, hasRouting: Bool = false, scheduleEnabled: Bool = false, scheduleSizeBytes: Int64? = nil,
         scheduleBuiltUtc: String? = nil, scheduleSha256: String? = nil, countryId: Int? = nil) {
        self.id = id; self.displayName = displayName; self.sizeBytes = sizeBytes; self.builtUtc = builtUtc
        self.packVersion = packVersion; self.mapEnabled = mapEnabled; self.hasRouting = hasRouting
        self.scheduleEnabled = scheduleEnabled; self.scheduleSizeBytes = scheduleSizeBytes
        self.scheduleBuiltUtc = scheduleBuiltUtc; self.scheduleSha256 = scheduleSha256; self.countryId = countryId
    }

    /// Lenient: a missing or null field takes its default; unknown fields are ignored.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        displayName = (try? c.decodeIfPresent(String.self, forKey: .displayName)) ?? ""
        sizeBytes = try? c.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        builtUtc = try? c.decodeIfPresent(String.self, forKey: .builtUtc)
        packVersion = try? c.decodeIfPresent(Int.self, forKey: .packVersion)
        mapEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .mapEnabled)) ?? false
        hasRouting = (try? c.decodeIfPresent(Bool.self, forKey: .hasRouting)) ?? false
        scheduleEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .scheduleEnabled)) ?? false
        scheduleSizeBytes = try? c.decodeIfPresent(Int64.self, forKey: .scheduleSizeBytes)
        scheduleBuiltUtc = try? c.decodeIfPresent(String.self, forKey: .scheduleBuiltUtc)
        scheduleSha256 = try? c.decodeIfPresent(String.self, forKey: .scheduleSha256)
        countryId = try? c.decodeIfPresent(Int.self, forKey: .countryId)
    }

    var mapBuilt: Date? { MapPacks.instant(builtUtc) }
    var scheduleBuilt: Date? { MapPacks.instant(scheduleBuiltUtc) }

    /// The map file can be fetched: switched on, built, and in a container layout this build reads.
    var mapDownloadable: Bool {
        mapEnabled && (sizeBytes ?? 0) > 0 && packVersion == MapPacks.supportedPackVersion && mapBuilt != nil
    }

    /// The timetable can be fetched: switched on and built.
    var scheduleDownloadable: Bool { scheduleEnabled && (scheduleSizeBytes ?? 0) > 0 && scheduleBuilt != nil }
}

/// The server's short-lived download link (`map/packs/{id}/link`, `…/schedule-link`).
struct MapPackLink: Decodable, Sendable {
    let url: String
    let expiresUtc: String?
}

/// What is on the phone for one country (`pack.json` beside the files). The built times and the hash are the catalogue's,
/// copied at install, so an update is the catalogue saying something newer.
struct InstalledPack: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var displayName: String
    var packVersion: Int? = nil
    var mapBuiltUtc: String? = nil
    var mapSizeBytes: Int64? = nil
    var scheduleBuiltUtc: String? = nil
    var scheduleSizeBytes: Int64? = nil
    var scheduleSha256: String? = nil

    var hasMap: Bool { mapSizeBytes != nil }
    var hasSchedule: Bool { scheduleSizeBytes != nil }
    var mapBuilt: Date? { MapPacks.instant(mapBuiltUtc) }
    var scheduleBuilt: Date? { MapPacks.instant(scheduleBuiltUtc) }
    var bytes: Int64 { (mapSizeBytes ?? 0) + (scheduleSizeBytes ?? 0) }
}

enum PackPart: Hashable, Sendable { case map, schedule }

/// Where a country stands on this phone, for its row on the Offline maps screen.
enum PackStatus: Sendable { case notAvailable, available, installed, updateAvailable }

/// The catalogue, update detection and the install rules, as pure functions.
enum MapPacks {
    /// The only container layout this build reads; a newer one is offered as "not available", never misread.
    static let supportedPackVersion = 1

    /// The iPhone app draws its maps with Apple's MapKit, which cannot show the packs' vector tiles: it downloads the
    /// timetables only (open question for the owner, 10.12.2026).
    static let downloadsMap = false

    /// The catalogue's JSON (a bare list). Anything else throws: the screen then says the list could not be loaded.
    static func parseCatalogue(_ data: Data) throws -> [MapPackEntry] {
        try JSONDecoder().decode([MapPackEntry].self, from: data).filter { safeId($0.id) }
    }

    /// A server time as a date: with a zone as given, without one as UTC; the year-1 "never built" and junk are nil.
    static func instant(_ text: String?) -> Date? {
        guard var t = text?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        let hasZone = t.hasSuffix("Z") || t.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil
        if !hasZone { t += "Z" }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = plain.date(from: t) ?? fractional.date(from: t) else { return nil }
        return date > Date(timeIntervalSince1970: 946_684_800) ? date : nil // after 2000-01-01
    }

    /// A pack id is a folder and a file name: lower-case letters, digits, '-' and '_' only, never a path.
    static func safeId(_ id: String) -> Bool {
        id.range(of: #"^[a-z0-9][a-z0-9_-]{0,63}$"#, options: .regularExpression) != nil
    }

    /// The parts to download now. The map when this platform shows maps and the phone has none, an older build or another
    /// container version. The timetable when offered and the phone has none, or the hashes differ (both known), or, without a
    /// hash to compare, the catalogue's is built later.
    static func partsToDownload(_ entry: MapPackEntry, installed: InstalledPack?, wantsMap: Bool = downloadsMap) -> Set<PackPart> {
        var parts: Set<PackPart> = []
        if wantsMap, entry.mapDownloadable {
            let have = installed?.hasMap == true ? installed : nil
            if let have, let built = have.mapBuilt, let newer = entry.mapBuilt, built >= newer, have.packVersion == entry.packVersion {
            } else {
                parts.insert(.map)
            }
        }
        if entry.scheduleDownloadable {
            let have = installed?.hasSchedule == true ? installed : nil
            let newHash = entry.scheduleSha256?.trimmingCharacters(in: .whitespaces).nonEmpty
            let oldHash = have?.scheduleSha256?.trimmingCharacters(in: .whitespaces).nonEmpty
            let needed: Bool
            if have == nil {
                needed = true
            } else if let newHash, let oldHash {
                needed = newHash.lowercased() != oldHash.lowercased()
            } else if let built = have?.scheduleBuilt, let newer = entry.scheduleBuilt {
                needed = built < newer
            } else {
                needed = true
            }
            if needed { parts.insert(.schedule) }
        }
        return parts
    }

    /// A country's row: not installed (offered or not), installed, or installed with something newer in the catalogue.
    static func status(_ entry: MapPackEntry?, installed: InstalledPack?, wantsMap: Bool = downloadsMap) -> PackStatus {
        switch (entry, installed) {
        case (nil, nil): return .notAvailable
        case (let e?, nil): return (wantsMap && e.mapDownloadable) || e.scheduleDownloadable ? .available : .notAvailable
        case (nil, _?): return .installed
        case (let e?, let i?): return partsToDownload(e, installed: i, wantsMap: wantsMap).isEmpty ? .installed : .updateAvailable
        }
    }

    /// The bytes a download of `parts` brings, from the catalogue.
    static func downloadBytes(_ entry: MapPackEntry, parts: Set<PackPart>) -> Int64 {
        (parts.contains(.map) ? entry.sizeBytes ?? 0 : 0) + (parts.contains(.schedule) ? entry.scheduleSizeBytes ?? 0 : 0)
    }

    /// What is installed after a download of `parts`: the downloaded parts take the catalogue's facts, the others keep the phone's.
    static func installed(_ entry: MapPackEntry, old: InstalledPack?, parts: Set<PackPart>) -> InstalledPack {
        let map = parts.contains(.map)
        let schedule = parts.contains(.schedule)
        return InstalledPack(
            id: entry.id,
            displayName: entry.displayName.isEmpty ? (old?.displayName ?? entry.id) : entry.displayName,
            packVersion: map ? entry.packVersion : old?.packVersion,
            mapBuiltUtc: map ? entry.builtUtc : old?.mapBuiltUtc,
            mapSizeBytes: map ? entry.sizeBytes : old?.mapSizeBytes,
            scheduleBuiltUtc: schedule ? entry.scheduleBuiltUtc : old?.scheduleBuiltUtc,
            scheduleSizeBytes: schedule ? entry.scheduleSizeBytes : old?.scheduleSizeBytes,
            scheduleSha256: schedule ? entry.scheduleSha256 : old?.scheduleSha256)
    }
}

/// The result of checking a finished download.
enum PackCheck: Sendable { case ok, incomplete, damaged }

/// Checks of a downloaded file before it is moved into place. A file that fails is never shown as installed.
enum MapPackValidation {
    /// The size must be the catalogue's; a catalogue without a size cannot be checked here.
    static func size(_ actual: Int64, expected: Int64?) -> PackCheck {
        guard let expected, expected > 0 else { return .ok }
        return actual == expected ? .ok : .incomplete
    }

    /// The SHA-256 (hex) must be the catalogue's when it gives one; case is ignored.
    static func sha256(_ actualHex: String, expected: String?) -> PackCheck {
        guard let want = expected?.trimmingCharacters(in: .whitespaces), !want.isEmpty else { return .ok }
        return actualHex.trimmingCharacters(in: .whitespaces).lowercased() == want.lowercased() ? .ok : .damaged
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
}

/// Which downloaded timetable a board came from, for its note ("Offline timetable from …, no live data.").
struct OfflinePackSource: Codable, Hashable, Sendable {
    let packName: String
    let built: Date?
}

/// The boards the downloaded packs can give when the map cannot be reached. `TransitousClient` asks only after a request got
/// no answer, and these answer only when the phone is really offline (`deviceOffline`); see `OfflineDecision`.
protocol OfflineBoards: Sendable {
    func deviceOffline() async -> Bool
    /// A stop's timetable, or nil when no pack holds the stop. Throws `APIError` when the pack cannot answer.
    func board(stopId: String, from: Date, count: Int, window: Int?) async throws -> StopTimesResponse?
    /// The stops within `radius` metres and their timetables, or nil when no pack covers the point.
    func nearby(center: LatLon, radius: Int, count: Int) async throws -> StopTimesResponse?
}

/// When the downloaded packs are used. Only when the phone is really offline: a failed request alone is not proof (the server
/// may be down, or one call may have timed out), so then the error is shown with Retry, never the pack. Offline, a stop the
/// packs hold is read from them, and one they do not hold says so, never an empty list.
enum OfflineDecision {
    enum Board: Equatable, Sendable { case showError, usePack, noPack }

    static func board(failedWithoutAnswer: Bool, deviceOffline: Bool, packHolds: Bool) -> Board {
        guard failedWithoutAnswer, deviceOffline else { return .showError }
        return packHolds ? .usePack : .noPack
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

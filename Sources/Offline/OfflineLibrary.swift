// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// An area in the catalogue: what the timetable file says about itself, and how to get it.
struct OfflineArea: Codable, Hashable, Identifiable, Sendable {
    let info: OfflinePack.Info
    /// File name next to the catalogue.
    let file: String
    let format: Int
    /// Size of the download and of the timetable on the phone.
    let bytes: Int
    let unpacked: Int
    /// Of the unpacked file.
    let sha256: String

    var id: String { info.id }

    /// For this app, and named so that it stays in its folder, here and on the server: id and file name come from the
    /// downloaded list and become part of a path and an address.
    var isUsable: Bool {
        format == Int(OfflinePack.version) && id.wholeMatch(of: #/[a-z][a-z0-9-]{1,15}/#) != nil
            && file.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9_-]*\.pot/#) != nil
    }

    private enum CodingKeys: String, CodingKey { case file, format, bytes, unpacked, sha256 }

    init(info: OfflinePack.Info, file: String, format: Int, bytes: Int, unpacked: Int, sha256: String) {
        self.info = info; self.file = file; self.format = format; self.bytes = bytes; self.unpacked = unpacked; self.sha256 = sha256
    }

    init(from decoder: Decoder) throws {
        info = try OfflinePack.Info(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        file = try c.decode(String.self, forKey: .file)
        format = try c.decode(Int.self, forKey: .format)
        bytes = try c.decode(Int.self, forKey: .bytes)
        unpacked = try c.decode(Int.self, forKey: .unpacked)
        sha256 = try c.decode(String.self, forKey: .sha256)
    }

    func encode(to encoder: Encoder) throws {
        try info.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(file, forKey: .file)
        try c.encode(format, forKey: .format)
        try c.encode(bytes, forKey: .bytes)
        try c.encode(unpacked, forKey: .unpacked)
        try c.encode(sha256, forKey: .sha256)
    }

    /// The country in the user's language.
    func name(_ locale: Locale = .current) -> String { locale.localizedString(forRegionCode: info.country) ?? info.name }
}

/// The areas on this phone, and answers from them. Files: `<id>.timetable` with its catalogue entry `<id>.json`.
final class OfflineLibrary: @unchecked Sendable {
    static let shared = OfflineLibrary()

    let directory: URL
    private let lock = NSLock()
    private var list: [OfflineArea]?
    private var packs: [String: OfflinePack] = [:]

    init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("Publit/OfflineTimetables", isDirectory: true)
    }

    func fileURL(_ id: String) -> URL { directory.appendingPathComponent("\(id).timetable") }
    private func entryURL(_ id: String) -> URL { directory.appendingPathComponent("\(id).json") }

    var installed: [OfflineArea] {
        lock.lock(); defer { lock.unlock() }
        return loaded()
    }

    /// Call with the lock held.
    private func loaded() -> [OfflineArea] {
        if let list { return list }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let found = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(OfflineArea.self, from: Data(contentsOf: $0)) }
            .filter { $0.isUsable && size(fileURL($0.id)) == $0.unpacked }.sorted { $0.id < $1.id }
        list = found
        return found
    }

    private func size(_ file: URL) -> Int? { try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize }

    private func pack(_ id: String) -> OfflinePack? {
        lock.lock(); defer { lock.unlock() }
        if let pack = packs[id] { return pack }
        guard loaded().contains(where: { $0.id == id }), let pack = try? OfflinePack(url: fileURL(id)) else { return nil }
        packs[id] = pack
        return pack
    }

    /// Puts an unpacked, checked timetable in place of the one there. It is opened first: a file the app cannot read
    /// never replaces one it can. `wanted` is asked last, when no `remove` can come in between any more.
    func install(_ area: OfflineArea, from file: URL, wanted: () -> Bool = { true }) throws {
        let pack = try OfflinePack(url: file)
        guard area.isUsable, pack.info.id == area.id else { throw OfflinePack.Failure.damaged }
        try pack.check()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // It can be downloaded again any time: it does not belong in the phone's backup.
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        lock.lock(); defer { lock.unlock() }
        guard wanted() else { throw CancellationError() }
        let target = fileURL(area.id)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: file, to: target)
        try JSONEncoder().encode(area).write(to: entryURL(area.id), options: .atomic)
        packs[area.id] = nil
        list = nil
    }

    func remove(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        packs[id] = nil
        list = nil
        try? FileManager.default.removeItem(at: entryURL(id))
        try? FileManager.default.removeItem(at: fileURL(id))
    }

    // MARK: Answers

    struct Answer: @unchecked Sendable {
        /// A response model (value types only).
        let value: Any
        let area: OfflineArea
    }

    /// The request, when an area on this phone may answer it.
    func request(_ url: URL) -> OfflineAnswers.Request? {
        guard !installed.isEmpty, let r = OfflineAnswers.Request(url), r.isAnswerable else { return nil }
        return r
    }

    /// The answer of the first area that has one. A stop search asks every area.
    func answer(_ r: OfflineAnswers.Request, now: Date = Date()) -> Answer? {
        let areas = installed
        if r.kind == .geocode {
            let hits = areas.compactMap { area in pack(area.id).flatMap { OfflineAnswers(pack: $0).answer(r, now: now) as? [GeocodeMatch] }.map { (area, $0) } }
            guard let first = hits.first(where: { !$0.1.isEmpty }) ?? hits.first else { return nil }
            // The best of each area in turn.
            let longest = hits.map(\.1.count).max() ?? 0
            let mixed = (0..<longest).flatMap { i in hits.compactMap { i < $0.1.count ? $0.1[i] : nil } }
            return Answer(value: mixed, area: first.0)
        }
        // An area's box reaches into its neighbours: one that knows the places but has no route there is the last choice.
        var empty: Answer?
        for area in areas {
            guard let pack = pack(area.id), let value = OfflineAnswers(pack: pack).answer(r, now: now) else { continue }
            let answer = Answer(value: value, area: area)
            let nothing = (value as? PlanResponse)?.itineraries.isEmpty ?? (value as? StopTimesResponse)?.stopTimes.isEmpty
                ?? (value as? [MapStop])?.isEmpty ?? false
            if !nothing { return answer }
            if empty == nil { empty = answer }
        }
        return empty
    }
}

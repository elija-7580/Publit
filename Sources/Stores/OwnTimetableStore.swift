// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// The user's own GTFS timetables (#171): imported from a .zip file (Files or shared to Publit), read on
/// the device, kept in Application Support (`Publit/OwnTimetables`: a list and one index per timetable).
@MainActor
@Observable
final class OwnTimetableStore {
    static let shared = OwnTimetableStore()

    private(set) var feeds: [OwnFeed] = []
    private(set) var isImporting = false
    /// Loaded indexes, by feed ID. Filled on the first query, so the app starts without reading them.
    @ObservationIgnored private var indexes: [String: OwnFeedIndex] = [:]
    @ObservationIgnored private var indexesLoaded = false
    @ObservationIgnored private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? JSONFile<[OwnFeed]>.defaultDirectory.appendingPathComponent("OwnTimetables", isDirectory: true)
        feeds = Self.readList(at: listURL)
    }

    private var listURL: URL { directory.appendingPathComponent("feeds.json") }
    private func indexURL(_ id: String) -> URL { directory.appendingPathComponent("\(id).json") }

    // MARK: Adding and removing

    /// Imports a .zip file picked in Files or shared to Publit.
    @discardableResult
    func add(file url: URL) async throws -> OwnFeed {
        isImporting = true
        defer { isImporting = false }
        let data = try await Task.detached(priority: .userInitiated) { () throws -> Data in
            #if os(iOS) || os(macOS)
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            #endif
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= GTFSImport.maxZipBytes else { throw GTFSImport.Failure.tooLarge }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let bytes = try handle.read(upToCount: GTFSImport.maxZipBytes + 1) ?? Data()
            guard bytes.count <= GTFSImport.maxZipBytes else { throw GTFSImport.Failure.tooLarge }
            return bytes
        }.value
        return try await importZip(data, source: url.lastPathComponent)
    }

    /// Reads and saves in the background; the list changes only when everything worked.
    private func importZip(_ data: Data, source: String) async throws -> OwnFeed {
        let id = UUID().uuidString.lowercased()
        let target = indexURL(id)
        let dir = directory
        let index = try await Task.detached(priority: .userInitiated) { () throws -> OwnFeedIndex in
            let trace = PerformanceTrace.begin("Import own timetable")
            defer { PerformanceTrace.end(trace, "Import own timetable") }
            let index = try GTFSImport.index(zip: data, id: id, source: source)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try JSONEncoder().encode(index).write(to: target, options: .atomic)
            return index
        }.value
        indexes[id] = index
        feeds = feeds + [index.feed]
        try saveList()
        HangLog.shared.note("own timetable imported: \(index.feed.stopCount) stops, \(index.feed.tripCount) trips")
        return index.feed
    }

    func remove(_ feed: OwnFeed) {
        feeds = feeds.filter { $0.id != feed.id }
        indexes[feed.id] = nil
        try? saveList()
        try? FileManager.default.removeItem(at: indexURL(feed.id))
    }

    private func saveList() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(feeds).write(to: listURL, options: .atomic)
    }

    private static func readList(at url: URL) -> [OwnFeed] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        do { return try JSONDecoder().decode([OwnFeed].self, from: data) } catch {
            HangLog.shared.note("own timetables: list unreadable")
            return []
        }
    }

    // MARK: Departures

    /// Scheduled departures of own timetables within `radius` metres of `center`, leaving in the next
    /// `window` seconds, by time. Empty (and quick) when there are none.
    func departures(near center: LatLon, radius: Double, from: Date = .now, window: TimeInterval = 3 * 3600,
                    perStop: Int = 12) async -> [StopTime] {
        guard !feeds.isEmpty else { return [] }
        await loadIndexes()
        let list = Array(indexes.values)
        return await Task.detached(priority: .userInitiated) {
            list.flatMap { index in
                index.departures(at: index.stops(near: center, radius: radius), from: from,
                                 until: from.addingTimeInterval(window), perStop: perStop)
            }
            .sorted { $0.departureTime < $1.departureTime }
        }.value
    }

    private func loadIndexes() async {
        guard !indexesLoaded else { return }
        indexesLoaded = true
        let wanted = feeds.map { ($0.id, indexURL($0.id)) }.filter { indexes[$0.0] == nil }
        let loaded = await Task.detached(priority: .userInitiated) { () -> [String: OwnFeedIndex] in
            var found: [String: OwnFeedIndex] = [:]
            for (id, url) in wanted {
                guard let data = try? Data(contentsOf: url) else { continue }
                do { found[id] = try JSONDecoder().decode(OwnFeedIndex.self, from: data) } catch {
                    HangLog.shared.note("own timetable \(id): index unreadable")
                }
            }
            return found
        }.value
        indexes.merge(loaded) { current, _ in current }
    }
}

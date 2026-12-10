// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CryptoKit
import Foundation
import Network
import Observation

/// Whether the phone is really offline: the system reports no path that reaches the network. This, not a failed request, is
/// what lets the offline packs answer: a request can fail with the phone online (a server down, one call too slow), and then
/// the error is shown with Retry.
final class NetworkState: @unchecked Sendable {
    static let shared = NetworkState()

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var satisfied = true
    private var started = false

    /// Until `start()` ran and the first path came in, the phone counts as online, so nothing offline is used by mistake.
    var isOffline: Bool { lock.withLock { started && !satisfied } }

    func start() {
        let first = lock.withLock { () -> Bool in
            defer { started = true }
            return !started
        }
        guard first else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.withLock { self.satisfied = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "publit.network-state"))
    }
}

/// A download under way (or just failed) for one country.
struct PackDownloadState: Sendable, Equatable {
    var part: PackPart
    var done: Int64
    var total: Int64
    /// The rider's sentence when it failed; the row then offers the download again.
    var error: String? = nil
    var running: Bool { error == nil }
}

/// The offline timetables on this phone: one folder per country in Application Support (left out of iCloud and device
/// backups), holding `schedule.sqlite` and `pack.json`. A file is downloaded to a temporary file, checked (size, the
/// catalogue's SHA-256 where given) and only then moved into place; `pack.json` is written last, so a failed or cut download
/// is never shown as installed. The iPhone app downloads timetables only (`MapPacks.downloadsMap`): its maps are Apple's.
///
/// Downloads use the server's short-lived signed link (`map/packs/{id}/schedule-link`), asked anew for each attempt; that
/// storage link is the one address outside our own servers the app reads from.
@MainActor @Observable
final class OfflineMapStore {
    static let shared = OfflineMapStore()

    private(set) var installed: [InstalledPack] = []
    private(set) var downloads: [String: PackDownloadState] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    nonisolated static let scheduleFile = "schedule.sqlite"
    nonisolated static let sidecar = "pack.json"

    nonisolated static var root: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        var dir = base.appendingPathComponent("Publit/MapPacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    nonisolated static func folder(_ id: String) -> URL? { root?.appendingPathComponent(id, isDirectory: true) }

    /// Called at launch: removes half-written files and reads what is installed.
    func start() {
        if let root = Self.root, let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for folder in folders {
                for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                where file.pathExtension == "partial" || file.pathExtension == "tmp" {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
        reload()
    }

    func reload() { installed = Self.readInstalled() }

    /// The packs on the phone: each with its `pack.json` and the files it names, at their recorded sizes.
    nonisolated static func readInstalled() -> [InstalledPack] {
        guard let root, let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        return folders.compactMap { folder -> InstalledPack? in
            guard MapPacks.safeId(folder.lastPathComponent),
                  let data = try? Data(contentsOf: folder.appendingPathComponent(sidecar)),
                  let pack = try? JSONDecoder().decode(InstalledPack.self, from: data), pack.id == folder.lastPathComponent else { return nil }
            func size(_ name: String) -> Int64? {
                (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? NSNumber)?.int64Value
            }
            let scheduleOk = !pack.hasSchedule || size(scheduleFile) == pack.scheduleSizeBytes
            let mapOk = !pack.hasMap || size("\(pack.id).pmtiles") == pack.mapSizeBytes
            return scheduleOk && mapOk && (pack.hasMap || pack.hasSchedule) ? pack : nil
        }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Bytes the offline packs take on the phone.
    func spaceUsed() -> Int64 {
        guard let root = Self.root, let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func delete(_ id: String) {
        guard MapPacks.safeId(id), let folder = Self.folder(id) else { return }
        cancel(id)
        try? FileManager.default.removeItem(at: folder)
        reload()
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        downloads[id] = nil
    }

    func clearError(_ id: String) { if downloads[id]?.error != nil { downloads[id] = nil } }

    /// Downloads what `entry` offers that this phone lacks or has older (`MapPacks.partsToDownload`).
    func download(_ entry: MapPackEntry) {
        guard MapPacks.safeId(entry.id), tasks[entry.id] == nil else { return }
        let old = installed.first { $0.id == entry.id }
        let parts = MapPacks.partsToDownload(entry, installed: old)
        guard !parts.isEmpty else { return }
        let total = MapPacks.downloadBytes(entry, parts: parts)
        let first: PackPart = parts.contains(.map) ? .map : .schedule
        downloads[entry.id] = PackDownloadState(part: first, done: 0, total: total)
        tasks[entry.id] = Task { [weak self] in
            do {
                try await Self.install(entry, old: old, parts: parts) { part, done in
                    await MainActor.run { if self?.downloads[entry.id]?.running == true { self?.downloads[entry.id] = PackDownloadState(part: part, done: done, total: total) } }
                }
                self?.downloads[entry.id] = nil
            } catch is CancellationError {
                self?.downloads[entry.id] = nil
            } catch let error as URLError where error.code == .cancelled {
                self?.downloads[entry.id] = nil
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? L10n.t("The download failed. Try again.")
                self?.downloads[entry.id] = PackDownloadState(part: first, done: 0, total: 0, error: message)
            }
            if let folder = Self.folder(entry.id) {
                for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                where file.pathExtension == "partial" { try? FileManager.default.removeItem(at: file) }
            }
            self?.tasks[entry.id] = nil
            self?.reload()
        }
    }

    private nonisolated static func install(_ entry: MapPackEntry, old: InstalledPack?, parts: Set<PackPart>,
                                            progress: @escaping @Sendable (PackPart, Int64) async -> Void) async throws {
        guard let dir = folder(entry.id) else { throw APIError(message: L10n.t("The download failed. Try again.")) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let total = MapPacks.downloadBytes(entry, parts: parts)
        let free = (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? Int64.max
        if free < total + 50 * 1024 * 1024 { throw APIError(message: L10n.t("Not enough free space for this download.")) }
        var before: Int64 = 0
        var ready: [(URL, URL)] = []
        for part in [PackPart.map, .schedule] where parts.contains(part) {
            let target = dir.appendingPathComponent(part == .map ? "\(entry.id).pmtiles" : scheduleFile)
            let partial = target.appendingPathExtension("partial")
            let path = part == .map ? "map/packs/\(entry.id)/link" : "map/packs/\(entry.id)/schedule-link"
            // A new link for each attempt: links last minutes, and a stored one is never reused.
            let link: MapPackLink = try await TransitGraphClient.shared.get(path)
            guard let url = URL(string: link.url), url.scheme == "https" else { throw APIError(message: L10n.t("The download failed. Try again.")) }
            let offset = before
            try await PackFileDownload.fetch(url, to: partial) { done in await progress(part, offset + done) }
            try Task.checkCancellation()
            let size = (try FileManager.default.attributesOfItem(atPath: partial.path)[.size] as? NSNumber)?.int64Value ?? -1
            if MapPackValidation.size(size, expected: part == .map ? entry.sizeBytes : entry.scheduleSizeBytes) != .ok {
                throw APIError(message: L10n.t("The download was incomplete. Try again."))
            }
            if part == .schedule, MapPackValidation.sha256(try sha256(of: partial), expected: entry.scheduleSha256) != .ok {
                throw APIError(message: L10n.t("The downloaded file is damaged. Try again."))
            }
            before += size
            ready.append((partial, target))
        }
        // Every part passed: into place, then the record that says it is installed.
        for (partial, target) in ready {
            _ = try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: partial, to: target)
        }
        let pack = MapPacks.installed(entry, old: old, parts: parts)
        try JSONEncoder().encode(pack).write(to: dir.appendingPathComponent(sidecar), options: .atomic)
    }

    private nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return MapPackValidation.hex(hasher.finalize())
    }
}

/// One file downloaded to `destination` with progress; cancelling the surrounding task cancels the download.
private final class PackFileDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, Error>?
    private let destination: URL
    private let progress: @Sendable (Int64) async -> Void
    private var moveError: Error?

    private init(destination: URL, progress: @escaping @Sendable (Int64) async -> Void) {
        self.destination = destination
        self.progress = progress
    }

    static func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Int64) async -> Void) async throws {
        let delegate = PackFileDownload(destination: destination, progress: progress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                delegate.continuation = c
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let done = totalBytesWritten
        let report = progress
        Task { await report(done) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            moveError = APIError(message: L10n.t("The download failed. Try again."))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let c = continuation
        continuation = nil
        if let error { c?.resume(throwing: error) } else if let moveError { c?.resume(throwing: moveError) } else { c?.resume() }
    }

    /// No redirects: the signed link names the file itself.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// `OfflineBoards` over the timetables in `OfflineMapStore`.
struct OfflineTimetable: OfflineBoards {
    /// How far ahead an offline board looks.
    static let windowSeconds = 4 * 3600
    static let maxNearbyStops = 20

    func deviceOffline() async -> Bool { NetworkState.shared.isOffline }

    private func schedules() -> [(InstalledPack, SchedulePackReader)] {
        OfflineMapStore.readInstalled().filter(\.hasSchedule).compactMap { pack in
            guard let url = OfflineMapStore.folder(pack.id)?.appendingPathComponent(OfflineMapStore.scheduleFile),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return (pack, SchedulePackReader(url: url))
        }
    }

    func board(stopId: String, from: Date, count: Int, window: Int?) async throws -> StopTimesResponse? {
        for (pack, reader) in schedules() {
            let station: PackStation?
            if let id = Int(stopId) { station = try? reader.station(id: id) }
            else if stopId.hasPrefix("s-") { station = try? reader.station(onestopId: stopId) }
            else { station = nil }
            guard let station else { continue }
            let (zone, meta) = try usable(pack, reader, now: from)
            let until = from.addingTimeInterval(TimeInterval(window ?? Self.windowSeconds))
            let rows = try times(reader, station, zone: zone, from: from, until: until, count: count)
            var response = StopTimesResponse(stopTimes: rows, place: Self.place(station, zone: zone), nextPageCursor: nil)
            response.offlinePack = OfflinePackSource(packName: pack.displayName, built: meta.built)
            return response
        }
        return nil
    }

    func nearby(center: LatLon, radius: Int, count: Int) async throws -> StopTimesResponse? {
        for (pack, reader) in schedules() {
            guard let box = try? reader.stationBox(),
                  center.lat >= box.0, center.lat <= box.2, center.lon >= box.1, center.lon <= box.3 else { continue }
            let now = Date()
            let (zone, meta) = try usable(pack, reader, now: now)
            let dLat = Double(radius) / 111_000
            let dLon = Double(radius) / (111_000 * Swift.max(0.01, cos(center.lat * .pi / 180)))
            let stations = ((try? reader.stations(minLat: center.lat - dLat, minLon: center.lon - dLon,
                                                  maxLat: center.lat + dLat, maxLon: center.lon + dLon)) ?? [])
                .map { ($0, center.distance(to: LatLon(lat: $0.lat, lon: $0.lon))) }
                .filter { $0.1 <= Double(radius) }
                .sorted { $0.1 < $1.1 }
                .prefix(Self.maxNearbyStops)
                .map(\.0)
            let until = now.addingTimeInterval(TimeInterval(Self.windowSeconds))
            var rows: [StopTime] = []
            for station in stations { rows += try times(reader, station, zone: zone, from: now, until: until, count: count) }
            var response = StopTimesResponse(stopTimes: rows.sorted { $0.departureTime < $1.departureTime }, place: nil, nextPageCursor: nil)
            response.offlinePack = OfflinePackSource(packName: pack.displayName, built: meta.built)
            return response
        }
        return nil
    }

    /// The pack's zone, when the pack can answer today; otherwise the reason, in the rider's words.
    private func usable(_ pack: InstalledPack, _ reader: SchedulePackReader, now: Date) throws -> (TimeZone, SchedulePackMeta) {
        let meta = try? reader.meta()
        let zone = meta?.timeZone.flatMap(TimeZone.init(identifier:))
        switch ScheduleBoard.state(meta, today: zone.map { ScheduleBoard.day(of: now, in: $0) }) {
        case .ok:
            return (zone!, meta!)
        case .needsUpdate:
            throw APIError(message: L10n.f("The offline timetable of %@ needs an update. Update it in Settings → Data → Offline maps.", pack.displayName))
        case .expired:
            throw APIError(message: L10n.f("The offline timetable of %@ has run out. Update it in Settings → Data → Offline maps.", pack.displayName))
        case .unreadable:
            throw APIError(message: L10n.f("The offline timetable of %@ can't be read. Download it again in Settings → Data → Offline maps.", pack.displayName))
        }
    }

    private func times(_ reader: SchedulePackReader, _ station: PackStation, zone: TimeZone, from: Date, until: Date, count: Int) throws -> [StopTime] {
        let data = try reader.boardRows(stationId: station.id, days: ScheduleBoard.serviceDays(from: from, zone: zone))
        return ScheduleBoard.departures(data.boardings, services: data.services, exceptions: data.exceptions, zone: zone,
                                        from: from, until: until, limit: count)
            .compactMap { Self.stopTime(station, zone: zone, departure: $0) }
    }

    static func place(_ station: PackStation, zone: TimeZone) -> Place? {
        let wire = TransitGraphMapping.StationWire(id: station.id, globalId: nil, name: station.name, latitude: station.lat, longitude: station.lon, primaryRouteType: nil)
        return try? TransitGraphMapping.decodeModel(Place.self, TransitGraphMapping.placeFor(wire, zone: zone.identifier),
                                                    decoder: TransitousClient.makeDecoder())
    }

    /// An offline row: the timetable time only (no estimate), never live.
    static func stopTime(_ station: PackStation, zone: TimeZone, departure d: ScheduleDeparture) -> StopTime? {
        let wire = TransitGraphMapping.StationWire(id: station.id, globalId: nil, name: station.name, latitude: station.lat, longitude: station.lon, primaryRouteType: nil)
        var place = TransitGraphMapping.placeFor(wire, zone: zone.identifier)
        place["departure"] = DateParsing.format(d.at)
        place["scheduledDeparture"] = DateParsing.format(d.at)
        var object: [String: Any] = [
            "place": place,
            "mode": TransitGraphMapping.mode(forRouteType: ScheduleBoard.routeTypeName(d.routeType)),
            "realTime": false,
            "headsign": d.direction,
            "tripId": "offline:\(d.tripId)",
        ]
        if !d.routeName.isEmpty { object["routeShortName"] = d.routeName }
        return try? TransitGraphMapping.decodeModel(StopTime.self, object, decoder: TransitousClient.makeDecoder())
    }
}

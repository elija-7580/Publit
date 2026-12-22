// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Compression
import CryptoKit
import Foundation
import Observation

/// Settings → Offline timetables: which countries there are, getting, updating and deleting them.
/// The files are built every week by `.github/workflows/offline-timetables.yml`; the timetables themselves
/// are in `OfflineLibrary`.
@MainActor
@Observable
final class OfflineAreaStore {
    static let shared = OfflineAreaStore()

    nonisolated static let catalogURL = URL(string: "https://github.com/elija-7580/Publit/releases/download/offline-timetables/catalog.json")!

    private struct Catalog: Codable { var areas: [OfflineArea] }

    enum Failure: LocalizedError {
        case http(Int), damaged
        var errorDescription: String? {
            switch self {
            case .http(let code): return L10n.f("The download failed (HTTP %lld).", code)
            case .damaged: return L10n.t("The download was incomplete. Try again.")
            }
        }
    }

    private(set) var areas: [OfflineArea] = []
    private(set) var installed: [OfflineArea] = []
    /// Share of a running download, by area.
    private(set) var progress: [String: Double] = [:]
    /// What went wrong, by area; "" is the list itself.
    private(set) var failures: [String: String] = [:]
    private(set) var isLoadingList = false

    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let library: OfflineLibrary
    @ObservationIgnored private let catalogFile = JSONFile<Catalog>(name: "offline-catalog.json")
    @ObservationIgnored private var listedAt: Date?

    init(library: OfflineLibrary = .shared) {
        self.library = library
        installed = library.installed
        areas = (try? JSONDecoder().decode(Catalog.self, from: Data(contentsOf: catalogFile.url)))?.areas ?? []
    }

    /// Countries not on this phone, by name; first those with departures around `here`, the one with the most on top.
    func available(near here: LatLon?) -> [OfflineArea] {
        let own = Set(installed.map(\.id))
        let around: [String: Int] = here.map { p in
            Dictionary(OfflineSuggestion.all.map { ($0.id, $0.departures(near: p)) }, uniquingKeysWith: max)
        } ?? [:]
        let named: [(area: OfflineArea, count: Int, name: String)] = areas.filter { !own.contains($0.id) }.map { area in
            (area, around[area.id] ?? 0, area.name())
        }
        let sorted = named.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return sorted.map(\.area)
    }

    /// The newer edition of a downloaded area, if there is one.
    func update(for area: OfflineArea) -> OfflineArea? {
        areas.first { $0.id == area.id && $0.info.built > area.info.built }
    }

    /// The list of countries; asked again after an hour.
    func loadList() async {
        guard !isLoadingList, listedAt.map({ Date().timeIntervalSince($0) > 3600 }) ?? true else { return }
        isLoadingList = true
        defer { isLoadingList = false }
        do {
            var request = URLRequest(url: Self.catalogURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw Failure.http(status) }
            // Files of a later format are for a later app.
            areas = try JSONDecoder().decode(Catalog.self, from: data).areas.filter(\.isUsable)
            try? JSONEncoder().encode(Catalog(areas: areas)).write(to: catalogFile.url, options: .atomic)
            listedAt = Date()
            failures[""] = nil
        } catch {
            if !(error is CancellationError) { failures[""] = error.localizedDescription }
        }
    }

    func isLoading(_ area: OfflineArea) -> Bool { progress[area.id] != nil }

    func download(_ area: OfflineArea, wifiOnly: Bool = false) {
        guard tasks[area.id] == nil else { return }
        failures[area.id] = nil
        progress[area.id] = 0
        tasks[area.id] = Task {
            do {
                let packed = try await fetch(area, wifiOnly: wifiOnly)
                defer { try? FileManager.default.removeItem(at: packed) }
                let library = library
                let unpacking = Task.detached(priority: .userInitiated) {
                    let file = try OfflineUnpacker.unpack(packed, size: area.unpacked, sha256: area.sha256)
                    defer { try? FileManager.default.removeItem(at: file) }
                    // Cancelled or deleted meanwhile: it must not come back.
                    try library.install(area, from: file) { !Task.isCancelled }
                }
                try await withTaskCancellationHandler { try await unpacking.value } onCancel: { unpacking.cancel() }
                HangLog.shared.note("offline timetable \(area.id) installed")
            } catch {
                // An update nobody asked for stays quiet; the timetable there goes on working.
                if !wifiOnly, !Task.isCancelled { failures[area.id] = error.localizedDescription }
                HangLog.shared.error("offline timetable \(area.id)", error)
            }
            installed = library.installed
            progress[area.id] = nil
            tasks[area.id] = nil
        }
    }

    /// A country offered by the card on Plan: the list with its file is only asked for now.
    func download(suggested id: String) async {
        failures[id] = nil
        await loadList()
        if let area = areas.first(where: { $0.id == id }) {
            download(area)
        } else {
            failures[id] = failures[""] ?? Failure.damaged.localizedDescription
        }
    }

    func cancel(_ area: OfflineArea) { tasks[area.id]?.cancel() }

    func remove(_ area: OfflineArea) {
        cancel(area)
        library.remove(area.id)
        installed = library.installed
    }

    /// New editions of the downloaded areas, on Wi-Fi: every week, as some operators (the Barcelona metro)
    /// publish their timetable only a week or two ahead.
    func updateIfDue(now: Date = Date()) async {
        let due = installed.filter { area in DateParsing.parse(area.info.built).map { now.timeIntervalSince($0) > 6 * 24 * 3600 } ?? true }
        guard !due.isEmpty else { return }
        await loadList()
        for area in due { if let newer = update(for: area) { download(newer, wifiOnly: true) } }
    }

    /// Downloads to a temporary file and says how far it is.
    private func fetch(_ area: OfflineArea, wifiOnly: Bool) async throws -> URL {
        guard let url = URL(string: area.file, relativeTo: Self.catalogURL) else { throw Failure.damaged }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        request.allowsExpensiveNetworkAccess = !wifiOnly
        request.allowsConstrainedNetworkAccess = !wifiOnly
        let running = DownloadBox()
        let watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                if let done = running.received, self?.progress[area.id] != nil { self?.progress[area.id] = min(0.99, Double(done) / Double(max(1, area.bytes))) }
            }
        }
        defer { watcher.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                running.start(URLSession.shared.downloadTask(with: request) { file, response, error in
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard let file, status == 200 else {
                        continuation.resume(throwing: error ?? Failure.http(status))
                        return
                    }
                    // The file is gone when this block ends.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent("offline-\(UUID().uuidString)")
                    continuation.resume(with: Result { try FileManager.default.moveItem(at: file, to: kept); return kept })
                })
            }
        } onCancel: { running.cancel() }
    }
}

/// The running download, for its progress and to stop it from any thread.
private final class DownloadBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var cancelled = false

    var received: Int64? { lock.lock(); defer { lock.unlock() }; return task?.countOfBytesReceived }
    func start(_ t: URLSessionDownloadTask) {
        lock.lock(); task = t; let stop = cancelled; lock.unlock()
        t.resume()
        if stop { t.cancel() }
    }
    func cancel() { lock.lock(); cancelled = true; let t = task; lock.unlock(); t?.cancel() }
}

/// Unpacks a download (raw DEFLATE) piece by piece into a file, so Germany's 180 MB never lie in memory, and checks it.
enum OfflineUnpacker {
    static func unpack(_ packed: URL, size: Int, sha256: String) throws -> URL {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("offline-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: out.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let source = try FileHandle(forReadingFrom: packed), target = try FileHandle(forWritingTo: out)
            defer { try? source.close(); try? target.close() }
            let chunk = 1 << 18
            var hash = SHA256(), written = 0
            let filter = try InputFilter(.decompress, using: .zlib) { (_: Int) in try source.read(upToCount: chunk) }
            while let piece = try filter.readData(ofLength: chunk), !piece.isEmpty {
                try Task.checkCancellation()
                written += piece.count
                // More than announced is not the file from the list.
                guard written <= size else { throw OfflineAreaStore.Failure.damaged }
                hash.update(data: piece)
                try target.write(contentsOf: piece)
            }
            guard written == size, hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256 else { throw OfflineAreaStore.Failure.damaged }
            return out
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error is FilterError ? OfflineAreaStore.Failure.damaged : error
        }
    }
}

import Foundation
import Observation

/// Passes and their original documents, on the device only (file protection: complete).
@MainActor
@Observable
final class PassStore {
    private(set) var passes: [TicketPass] = []

    @ObservationIgnored private let file: JSONFile<[TicketPass]>
    @ObservationIgnored let documentDirectory: URL
    @ObservationIgnored private var commitTail: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    /// IDs of first-version tickets already taken over, also when their pass was deleted later,
    /// so a deleted ticket does not come back on the next launch or update.
    @ObservationIgnored private let importedLegacyFile: JSONFile<[String]>
    @ObservationIgnored private var importedLegacyIds: Set<String> = []
    /// Called with the old ticket's ID when its pass is deleted, so the first-version copy goes too.
    @ObservationIgnored var onRemoveLegacy: ((String) -> Void)?

    /// Documents above this size are rejected; tickets are a few pages at most.
    static let maxDocumentBytes = 25 * 1024 * 1024

    enum Failure: LocalizedError, Equatable {
        case documentTooLarge
        var errorDescription: String? { L10n.t("This file is too large for a ticket.") }
    }

    init(directory: URL? = nil) {
        let dir = directory ?? JSONFile<[TicketPass]>.defaultDirectory
        file = JSONFile(name: "passes.json", directory: dir)
        documentDirectory = dir.appendingPathComponent("passes", isDirectory: true)
        try? FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        passes = file.loadList() ?? []
        importedLegacyFile = JSONFile(name: "imported-legacy-tickets.json", directory: dir)
        importedLegacyIds = Set(importedLegacyFile.load() ?? []).union(passes.compactMap(\.legacyId))
    }

    func pass(_ id: String) -> TicketPass? { passes.first { $0.id == id } }

    /// A pass by its own ID or by the ID of the old ticket it came from (links in calendars and Live Activities).
    func pass(linkedTo id: String) -> TicketPass? { pass(id) ?? passes.first { $0.legacyId == id } }

    func documentURL(_ pass: TicketPass) -> URL? {
        pass.document.map { documentDirectory.appendingPathComponent($0.file) }
    }

    func logoURL(_ pass: TicketPass) -> URL? {
        pass.logo.map { documentDirectory.appendingPathComponent($0.file) }
    }

    /// The file as imported (`.pkpass`, `.ics`, `.eml`) when it is kept beside the shown document.
    func originalURL(_ pass: TicketPass) -> URL? {
        pass.originalFile.map { documentDirectory.appendingPathComponent($0) }
    }

    /// Keeps the imported file of a saved pass (a Wallet pass, calendar file or email), for the account when signed in.
    /// Refused above the document limit; the pass then simply has no kept original.
    func setOriginal(_ data: Data, ext: String, for id: String) async throws {
        guard var pass = pass(id) else { return }
        guard data.count <= Self.maxDocumentBytes else { throw Failure.documentTooLarge }
        let name = "\(id)-original.\(ext)"
        let url = documentDirectory.appendingPathComponent(name)
        try await Task.detached(priority: .utility) {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        }.value
        pass = self.pass(id) ?? pass
        pass.originalFile = name
        update(pass)
    }

    /// Marks a ticket as used (once; the account cannot take it back either).
    func markUsed(_ id: String, at date: Date = .now) {
        guard var pass = pass(id), pass.usedAt == nil else { return }
        pass.usedAt = date
        update(pass)
    }

    /// The AI reading of a pass ended without being checked (dismissed, or its upload is gone): the pass syncs as it is.
    func forgetReading(_ id: String) {
        guard var pass = pass(id), pass.readingKey != nil else { return }
        pass.readingKey = nil
        pass.readingChecked = nil
        update(pass)
    }

    /// Removes the files of a pass (document, logo, kept original).
    private func removeFiles(_ p: TicketPass) {
        for url in [documentURL(p), logoURL(p), originalURL(p)].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Sets or removes (nil) the operator logo of a saved pass. PNG data, already scaled down.
    func setLogo(_ png: Data?, source: String?, for id: String) {
        guard var pass = pass(id) else { return }
        if let old = logoURL(pass) { try? FileManager.default.removeItem(at: old) }
        if let png {
            // A new name each time, so views showing the old file reload.
            let name = "\(id)-logo-\(Int64(Date().timeIntervalSince1970)).png"
            guard (try? png.write(to: documentDirectory.appendingPathComponent(name), options: [.atomic, .completeFileProtection])) != nil
            else { return }
            pass.logo = TicketPass.Logo(file: name, source: source)
        } else {
            pass.logo = nil
        }
        update(pass)
    }

    func grouped(at date: Date = .now) -> [(group: PassGroup, passes: [TicketPass])] { PassGroup.grouped(passes, at: date) }

    /// Expired a day ago or longer, or moved there by hand. Newest first.
    func archived(at date: Date = .now) -> [TicketPass] {
        passes.filter { $0.isArchived(at: date) }.sorted { ($0.archiveDate, $0.createdAt) > ($1.archiveDate, $1.createdAt) }
    }

    func archive(_ id: String, now: Date = .now) {
        guard var pass = pass(id) else { return }
        pass.archivedAt = now
        pass.keptOut = nil
        update(pass, now: now)
    }

    /// Back into the list; an expired ticket then stays there until archived again.
    func unarchive(_ id: String, now: Date = .now) {
        guard var pass = pass(id) else { return }
        pass.archivedAt = nil
        if case .expired = pass.validity(at: now) { pass.keptOut = true } else { pass.keptOut = nil }
        update(pass, now: now)
    }

    /// Deletes every archived ticket with its original and logo. Returns how many.
    @discardableResult
    func removeArchived(at date: Date = .now) -> Int {
        let gone = archived(at: date)
        for p in gone { removeFiles(p) }
        let ids = Set(gone.map(\.id))
        passes.removeAll { ids.contains($0.id) }
        if !gone.isEmpty { persist() }
        return gone.count
    }

    /// What a trip offers (see `TicketPass.offered`).
    func passes(forTrip tripId: String?, at date: Date = .now) -> [TicketPass] {
        TicketPass.offered(passes, forTrip: tripId, at: date)
    }

    /// Saves a checked pass. The document is written away from the main actor before the pass appears.
    @discardableResult
    func add(_ pass: TicketPass, document: Data? = nil, kind: TicketPass.Document.Kind? = nil, page: Int = 0, deduplicate: Bool = false) async throws -> TicketPass {
        try Task.checkCancellation()
        var pass = pass
        var writtenURL: URL?
        if let document, let kind {
            guard document.count <= Self.maxDocumentBytes else { throw Failure.documentTooLarge }
            let fingerprint = await Task.detached(priority: .userInitiated) {
                TicketImportPolicy.fingerprint(document, page: page)
            }.value
            try Task.checkCancellation()
            if deduplicate, let existing = passes.first(where: { $0.document?.fingerprint == fingerprint }) {
                return existing
            }
            let name = "\(pass.id).\(kind == .pdf ? "pdf" : "img")"
            let url = documentDirectory.appendingPathComponent(name)
            try await Task.detached(priority: .userInitiated) {
                try document.write(to: url, options: [.atomic, .completeFileProtection])
            }.value
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: url)
                throw CancellationError()
            }
            // The actor can reenter during file writing; a second import may have finished first.
            if deduplicate, let existing = passes.first(where: { $0.document?.fingerprint == fingerprint }) {
                try? FileManager.default.removeItem(at: url)
                return existing
            }
            pass.document = TicketPass.Document(file: name, kind: kind, page: page, fingerprint: fingerprint)
            writtenURL = url
        }
        let candidate = pass, documentURL = writtenURL, previous = commitTail
        let commit = Task { @MainActor in
            if let previous { await previous.value }
            try Task.checkCancellation()
            if deduplicate, let hash = candidate.document?.fingerprint,
               let existing = passes.first(where: { $0.document?.fingerprint == hash }) {
                if let documentURL { try? FileManager.default.removeItem(at: documentURL) }
                return existing
            }
            // Other saved tickets can be edited during disk I/O. Repeat with their latest state
            // rather than publishing an older snapshot over those edits.
            while true {
                let observed = revision
                var snapshot = passes.filter { $0.id != candidate.id }
                snapshot.append(candidate)
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    file.saveInBackground(snapshot) { continuation.resume(with: $0) }
                }
                if observed == revision {
                    passes = snapshot
                    revision += 1
                    return candidate
                }
            }
        }
        commitTail = Task { _ = try? await commit.value }
        do {
            return try await withTaskCancellationHandler { try await commit.value } onCancel: { commit.cancel() }
        } catch {
            if let writtenURL { try? FileManager.default.removeItem(at: writtenURL) }
            throw error
        }
    }

    /// Adds or replaces a pass that needs no file work (samples, tests, imports).
    func insert(_ pass: TicketPass) {
        if let i = passes.firstIndex(where: { $0.id == pass.id }) { passes[i] = pass } else { passes.append(pass) }
        persist()
    }

    func update(_ pass: TicketPass, now: Date = .now) {
        guard let i = passes.firstIndex(where: { $0.id == pass.id }) else { return }
        var updated = pass
        updated.updatedAt = now
        passes[i] = updated
        persist()
    }

    func remove(_ id: String) {
        let legacyId = pass(id)?.legacyId
        if let p = pass(id) { removeFiles(p) }
        passes.removeAll { $0.id == id }
        persist()
        if let legacyId {
            rememberImported([legacyId])
            onRemoveLegacy?(legacyId)
        }
    }

    /// The tickets after an iCloud sync (`ICloudSync`, wish #59). A ticket deleted on another device takes its
    /// original and logo on this one with it; tickets from another device come without their original.
    func applyCloud(_ new: [TicketPass]) {
        guard new != passes else { return }
        let kept = Set(new.map(\.id))
        for p in passes where !kept.contains(p.id) {
            removeFiles(p)
            if let legacyId = p.legacyId {
                rememberImported([legacyId])
                onRemoveLegacy?(legacyId)
            }
        }
        passes = new
        persist()
    }

    /// Takes over tickets from the first ticket version (screenshot + name + validity). Runs once per ticket:
    /// a ticket deleted after the takeover stays deleted.
    @discardableResult
    func importLegacy(_ tickets: [Ticket], imageDirectory: URL, now: Date = .now) -> Int {
        var count = 0
        for t in tickets where !importedLegacyIds.contains(t.id) && !passes.contains(where: { $0.legacyId == t.id }) {
            var pass = TicketPass(title: t.name, category: t.kind == .pass ? .period : .single, validUntil: t.validUntil,
                                  tripId: t.tripId, legacyId: t.id, createdAt: t.addedAt, updatedAt: now)
            if let file = t.imageFile {
                let source = imageDirectory.appendingPathComponent(file)
                let name = "\(pass.id).img"
                if (try? FileManager.default.copyItem(at: source, to: documentDirectory.appendingPathComponent(name))) != nil {
                    pass.document = TicketPass.Document(file: name, kind: .image, page: 0)
                }
            }
            if let link = t.appLink { pass.notes = link }
            passes.append(pass)
            count += 1
        }
        if count > 0 { persist() }
        rememberImported(tickets.map(\.id))
        return count
    }

    private func rememberImported(_ ids: [String]) {
        let before = importedLegacyIds.count
        importedLegacyIds.formUnion(ids)
        if importedLegacyIds.count != before { importedLegacyFile.saveInBackground(importedLegacyIds.sorted()) }
    }

    private func persist() { revision += 1; file.saveInBackground(passes) }
}

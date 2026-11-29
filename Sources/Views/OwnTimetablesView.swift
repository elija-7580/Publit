// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UniformTypeIdentifiers

/// Settings → Data → Own timetables (#171): add a GTFS timetable by https address or as a .zip file,
/// see what was read, delete it. Its departures appear at their stops in Nearby and on stop boards.
struct OwnTimetablesView: View {
    /// A .zip shared to Publit ("Copy to Publit"): imported as soon as the screen opens.
    var sharedFile: URL? = nil

    @State private var store = OwnTimetableStore.shared
    @State private var address = ""
    @State private var picking = false
    @State private var errorMessage: String?
    @State private var added: OwnFeed?
    @State private var sharedHandled = false

    var body: some View {
        List {
            addSection
            if store.isImporting {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Reading timetable…").foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("ownTimetableImporting")
                }
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.danger)
                        .accessibilityIdentifier("ownTimetableError")
                }
            }
            feedsSection
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Own timetables")
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Own timetables")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url): run { try await store.add(file: url) }
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        .task {
            guard let sharedFile, !sharedHandled else { return }
            sharedHandled = true
            run { try await store.add(file: sharedFile) }
        }
    }

    private var addSection: some View {
        Section {
            TextField("https://example.org/gtfs.zip" as String, text: $address)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(addAddress)
                .accessibilityIdentifier("ownTimetableAddress")
            Button(action: addAddress) {
                Label("Add from address", systemImage: "link.badge.plus")
            }
            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || store.isImporting)
            .accessibilityIdentifier("ownTimetableAddAddress")
            Button { picking = true } label: {
                Label("Import a .zip file", systemImage: "doc.zipper")
            }
            .disabled(store.isImporting)
            .accessibilityIdentifier("ownTimetableImportFile")
        } header: {
            Text("Add a timetable")
        } footer: {
            Text("A GTFS timetable as a .zip file of up to 50 MB, from an https:// address or from Files. Publit reads it on this iPhone; it is not sent anywhere.")
        }
    }

    private var feedsSection: some View {
        Section {
            if store.feeds.isEmpty {
                Text("No own timetables yet.").foregroundStyle(.secondary)
            }
            ForEach(store.feeds) { feed in
                OwnFeedRow(feed: feed, isNew: feed.id == added?.id)
                    .swipeActions {
                        Button(role: .destructive) { store.remove(feed) } label: { Label("Delete", systemImage: "trash") }
                    }
                    .contextMenu {
                        Button(role: .destructive) { store.remove(feed) } label: { Label("Delete", systemImage: "trash") }
                    }
            }
        } header: {
            Text("Your timetables")
        } footer: {
            Text("Departures from your own timetables appear at their stops in Nearby and on stop boards, marked “Own timetable”. They are timetable times only, without live data. Route planning does not use them yet.")
        }
    }

    private func addAddress() {
        let text = address
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, !store.isImporting else { return }
        run {
            let feed = try await store.add(address: text)
            address = ""
            return feed
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> OwnFeed) {
        errorMessage = nil
        Task {
            do { added = try await work() } catch is CancellationError {
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

/// One imported timetable: operator, what is in it, how long it runs, where it came from.
private struct OwnFeedRow: View {
    let feed: OwnFeed
    let isNew: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(verbatim: feed.name).font(.body.weight(.semibold))
                if isNew {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.live).accessibilityHidden(true)
                }
            }
            Text(L10n.f("Stops: %lld · Lines: %lld · Trips: %lld", feed.stopCount, feed.routeCount, feed.tripCount))
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            if let from = Self.date(feed.validFrom, feed.timeZone), let until = Self.date(feed.validUntil, feed.timeZone) {
                Text(L10n.f("Valid %@ – %@", from, until))
                    .font(.subheadline).foregroundStyle(feed.hasExpired() ? Color.danger : .secondary)
            }
            if feed.hasExpired() {
                Text("This timetable has run out.").font(.footnote.weight(.semibold)).foregroundStyle(Color.danger)
            }
            Text(verbatim: URL(string: feed.source)?.host ?? feed.source)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ownTimetableRow")
    }

    /// 20261129 as a short date ("29 Nov 2026" in the user's language).
    static func date(_ day: Int?, _ zone: String) -> String? {
        guard let day else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone) ?? .current
        guard let d = cal.date(from: DateComponents(year: day / 10_000, month: day / 100 % 100, day: day % 100, hour: 12)) else { return nil }
        return d.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: cal.timeZone))
    }
}

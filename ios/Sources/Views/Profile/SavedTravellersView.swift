// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Saved travellers (`profile/travellers`): the list, add, edit, and delete after a confirmation. At most 9 per rider.
struct SavedTravellersView: View {
    @State private var travellers: [SherlaneTraveller] = []
    @State private var loaded = false
    @State private var message: String?
    @State private var pendingDelete: SherlaneTraveller?

    var body: some View {
        List {
            Section {
                ForEach(travellers) { traveller in
                    NavigationLink {
                        TravellerFormView(editing: traveller) { Task { await load() } }
                    } label: {
                        row(traveller)
                    }
                    .inkCard()
                }
                .onDelete { offsets in
                    pendingDelete = offsets.first.map { travellers[$0] }
                }
                if !loaded {
                    LogoLoader()
                        .frame(maxWidth: .infinity)
                        .inkCard()
                }
            } footer: {
                Text("Up to 9 travellers")
            }
            if let message {
                Section {
                    Text(verbatim: message)
                        .foregroundStyle(.red)
                        .inkCard()
                }
            }
        }
        .inkList()
        .navigationTitle("Saved travellers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    TravellerFormView(editing: nil) { Task { await load() } }
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(!SherlaneTravellerRules.canAdd(currentCount: travellers.count))
                .accessibilityLabel(L10n.t("Add traveller"))
                .accessibilityIdentifier("addTraveller")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("Delete this traveller?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let target = pendingDelete
                pendingDelete = nil
                if let target { Task { await delete(target) } }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private func row(_ traveller: SherlaneTraveller) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(traveller.givenName) \(traveller.familyName)")
            Text(verbatim: detail(traveller))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// The kind, then the birth date when there is one: "Child · 4 Mar 2019".
    private func detail(_ traveller: SherlaneTraveller) -> String {
        guard let born = traveller.bornOn.flatMap({ SherlaneTravellerRules.date(from: $0) }) else {
            return traveller.type.title
        }
        return "\(traveller.type.title) · \(born.formatted(date: .abbreviated, time: .omitted))"
    }

    private func load() async {
        do {
            travellers = try await SherlaneProfile.travellers()
            message = nil
        } catch {
            message = AccountMessage.text(for: error)
        }
        loaded = true
    }

    private func delete(_ traveller: SherlaneTraveller) async {
        do {
            try await SherlaneProfile.deleteTraveller(id: traveller.id)
            await load()
        } catch {
            message = AccountMessage.text(for: error)
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Suggested trips on the Saved screen (`GET journeys/suggestions`), only while signed in to the Sherlane account: tickets on
/// the account that are in no trip yet and look like one journey. Each can be saved as a trip on the account (`POST journeys`
/// with its ticket ids) or dismissed (kept on this iPhone). Signed out, nothing is asked and nothing is shown. A failed load
/// shows nothing: these are proposals, never data the rider relies on.
@MainActor
@Observable
final class SuggestedTrips {
    private(set) var shown: [SherlaneJourneySuggestion] = []
    /// The suggestion being saved.
    private(set) var saving: String?
    /// "Saved to your account." or why it was not saved.
    private(set) var note: String?

    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private let defaults: UserDefaults
    /// A tab switch does not ask again within this time.
    static let reloadAfter: TimeInterval = 5 * 60

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var dismissed: [String] { defaults.stringArray(forKey: SherlaneSuggestionRules.dismissedKey) ?? [] }

    func load(signedIn: Bool) async {
        guard signedIn else {
            shown = []
            note = nil
            loadedAt = nil
            return
        }
        if let loadedAt, Date().timeIntervalSince(loadedAt) < Self.reloadAfter { return }
        do {
            let list = try await SherlaneJourneyService.suggestions()
            loadedAt = .now
            shown = SherlaneSuggestionRules.shown(list, dismissed: dismissed)
        } catch {
            if ApiMessages.isCancellation(error) { return }
            HangLog.shared.note("journey suggestions not loaded: \(ApiMessages.code(of: error) ?? "error")")
            shown = []
        }
    }

    func dismiss(_ s: SherlaneJourneySuggestion) {
        defaults.set(SherlaneSuggestionRules.dismissing(s, in: dismissed), forKey: SherlaneSuggestionRules.dismissedKey)
        shown.removeAll { $0.id == s.id }
        note = nil
    }

    func save(_ s: SherlaneJourneySuggestion) async {
        guard saving == nil else { return }
        saving = s.id
        note = nil
        defer { saving = nil }
        do {
            _ = try await SherlaneJourneyService.save(s, fallbackName: L10n.t("Trip from your tickets"))
            shown.removeAll { $0.id == s.id }
            note = L10n.t("Saved to your account.")
        } catch {
            if ApiMessages.isCancellation(error) { return }
            note = ApiMessages.textOr(for: error, screenGeneric: L10n.t("This trip wasn't saved. Please try again."))
        }
    }
}

/// The section itself, under "Upcoming trips". Empty (no rows) when there is nothing to propose.
struct SuggestedTripsSection: View {
    let model: SuggestedTrips

    var body: some View {
        if !model.shown.isEmpty || model.note != nil {
            Section {
                ForEach(model.shown) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: SherlaneSuggestionRules.name(s, fallback: L10n.t("Trip from your tickets")))
                            .font(.subheadline.weight(.semibold))
                        ForEach(Array(s.legs.compactMap(\.title).enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line).font(.footnote).foregroundStyle(.secondary)
                        }
                        if !s.reason.isEmpty {
                            Text(verbatim: s.reason).font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Button {
                                Task { await model.save(s) }
                            } label: {
                                if model.saving == s.id { ProgressView() } else { Text(L10n.t("Save as trip")) }
                            }
                            .buttonStyle(.ink)
                            .disabled(model.saving != nil)
                            Button(L10n.t("Dismiss")) { model.dismiss(s) }
                                .buttonStyle(.soft)
                                .disabled(model.saving != nil)
                        }
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("suggestedTrip")
                }
                if let note = model.note {
                    Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.t("Suggested trips"))
            } footer: {
                if !model.shown.isEmpty {
                    Text(L10n.t("Tickets on your account that are in no trip yet. Saving keeps them together as one trip on your account."))
                }
            }
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// One saved traveller: a new one (`editing` nil) or an existing one. The rules are `SherlaneTravellerRules`; the server's
/// own answer (a 400 or 409 text) is shown when it refuses the form.
struct TravellerFormView: View {
    let editing: SherlaneTraveller?
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var givenName: String
    @State private var familyName: String
    @State private var type: SherlaneTravellerType
    @State private var hasBirthDate: Bool
    @State private var bornOn: Date
    @State private var problem: SherlaneTravellerRules.Problem?
    @State private var busy = false
    @State private var message: String?

    init(editing: SherlaneTraveller?, onSaved: @escaping () -> Void) {
        self.editing = editing
        self.onSaved = onSaved
        let born = editing?.bornOn.flatMap { SherlaneTravellerRules.date(from: $0) }
        _givenName = State(initialValue: editing?.givenName ?? "")
        _familyName = State(initialValue: editing?.familyName ?? "")
        _type = State(initialValue: editing?.type ?? .adult)
        _hasBirthDate = State(initialValue: born != nil)
        _bornOn = State(initialValue: born ?? Date())
    }

    var body: some View {
        Form {
            Section {
                TextField("Given name", text: $givenName)
                    .textContentType(.givenName)
                    .inkCard()
                TextField("Family name", text: $familyName)
                    .textContentType(.familyName)
                    .inkCard()
                Picker(selection: $type) {
                    ForEach(SherlaneTravellerType.allCases) { kind in
                        Text(verbatim: kind.title).tag(kind)
                    }
                } label: {
                    Text("Type")
                }
                .inkCard()
            }
            Section {
                Toggle("Born on", isOn: $hasBirthDate)
                    .disabled(SherlaneTravellerRules.needsBirthDate(type))
                    .inkCard()
                if hasBirthDate {
                    DatePicker("Born on", selection: $bornOn, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                        .inkCard()
                }
            }
            if let problem {
                Section {
                    Text(verbatim: problemText(problem))
                        .foregroundStyle(.red)
                        .inkCard()
                }
            }
            if let message {
                Section {
                    Text(verbatim: message)
                        .foregroundStyle(.red)
                        .inkCard()
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    Text("Save")
                }
                .disabled(busy)
                .inkCard()
            }
        }
        .inkList()
        .navigationTitle(editing == nil ? L10n.t("Add traveller") : L10n.t("Saved travellers"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: type) { _, kind in
            if SherlaneTravellerRules.needsBirthDate(kind) { hasBirthDate = true }
        }
    }

    private func problemText(_ problem: SherlaneTravellerRules.Problem) -> String {
        switch problem {
        case .givenName: return L10n.t("Given name must be 1 to 100 characters.")
        case .familyName: return L10n.t("Family name must be 1 to 100 characters.")
        case .bornOnInFuture: return L10n.t("The birth date cannot be in the future.")
        case .bornOnRequired: return L10n.t("A child or an infant needs a birth date.")
        }
    }

    private func save() {
        let birth: Date? = hasBirthDate ? bornOn : nil
        let found = SherlaneTravellerRules.problem(givenName: givenName, familyName: familyName, type: type,
                                                   bornOn: birth, today: Date())
        problem = found
        guard found == nil else { return }
        let draft = SherlaneTravellerRules.draft(givenName: givenName, familyName: familyName, type: type, bornOn: birth)
        let target = editing?.id
        busy = true
        message = nil
        Task {
            do {
                if let target {
                    try await SherlaneProfile.updateTraveller(id: target, draft)
                } else {
                    try await SherlaneProfile.addTraveller(draft)
                }
                onSaved()
                dismiss()
            } catch {
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
    }
}

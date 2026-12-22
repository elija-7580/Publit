// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// "To my flight" above the routes when the destination is an airport (#381): before a flight is entered one
/// row that opens `FlightSheet`; afterwards the flight, when to be at the airport, when to leave, a neutral
/// flight search and, between cities close enough, the same trip by train to compare.
struct FlightBanner: View {
    let airport: Airport
    let flight: FlightInfo?
    let itineraries: [Itinerary]
    let edit: () -> Void
    let compareTrain: (Airport) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let flight {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: [flight.from.iata, flight.to?.iata].compactMap { $0 }.joined(separator: " → ")
                             + " · " + Fmt.time(flight.departure))
                            .font(.body.weight(.semibold))
                        Text(L10n.f("Be at the airport by %@ (%lld min before)", Fmt.time(flight.arriveBy), flight.leadMinutes))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let best = CalendarTrips.latestOnTime(itineraries, arriveBy: flight.arriveBy) {
                            Text(L10n.f("Leave by %@", Fmt.time(best.startTime, tz: best.legs.first?.from.tz)))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                                .accessibilityIdentifier("flightLeaveBy")
                        } else if !itineraries.isEmpty {
                            Text(L10n.f("No connection arrives before %@", Fmt.time(flight.arriveBy)))
                                .font(.subheadline).foregroundStyle(Color.delay)
                        }
                    }
                    Spacer(minLength: 0)
                    Button(L10n.t("Change"), action: edit).font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("flightEdit")
                }
                HStack(spacing: 8) {
                    Button { openURL(FlightPlan.searchURL(from: flight.from, to: flight.to, on: flight.departure)) } label: {
                        Label("Search flights", systemImage: "airplane").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.soft)
                    if let to = flight.to, FlightPlan.compareTrain(from: flight.from, to: to) {
                        Button { compareTrain(to) } label: {
                            Label(L10n.f("Train to %@", to.city), systemImage: "tram.fill").font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.soft)
                        .accessibilityIdentifier("flightCompareTrain")
                    }
                }
            }
            .padding(.vertical, 4)
        } else {
            Button(action: edit) {
                HStack(spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 2) {
                        Text("To my flight").font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                        Text(L10n.f("Enter your flight from %@ and arrive in good time.", airport.name))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("toMyFlight")
        }
    }

    private var icon: some View {
        Image(systemName: "airplane.departure")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.ink)
            .frame(width: 34, height: 34)
            .background(Color.inkFill, in: Circle())
    }
}

/// When the flight leaves, where to, and hand luggage only. Save plans to arrive early enough.
struct FlightSheet: View {
    let airport: Airport
    let current: FlightInfo?
    let save: (FlightInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var departure: Date
    @State private var to: Airport?
    @State private var text = ""
    @State private var handLuggageOnly: Bool

    init(airport: Airport, current: FlightInfo?, save: @escaping (FlightInfo) -> Void) {
        self.airport = airport
        self.current = current
        self.save = save
        _departure = State(initialValue: current?.departure ?? Date().addingTimeInterval(4 * 3600))
        _to = State(initialValue: current?.to)
        _handLuggageOnly = State(initialValue: current?.handLuggageOnly ?? false)
    }

    private var info: FlightInfo { FlightInfo(departure: departure, from: airport, to: to, handLuggageOnly: handLuggageOnly) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(L10n.t("From"), value: "\(airport.name) (\(airport.iata))")
                    DatePicker(L10n.t("Departure"), selection: $departure, in: Date()...)
                        .accessibilityIdentifier("flightDeparture")
                }
                Section(L10n.t("Flying to (optional)")) {
                    if let to {
                        HStack {
                            Text(verbatim: "\(to.city) · \(to.name) (\(to.iata))")
                            Spacer()
                            Button { self.to = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("Remove"))
                        }
                    } else {
                        TextField(L10n.t("City or airport code"), text: $text)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("flightTo")
                        ForEach(FlightPlan.search(text).filter { $0.iata != airport.iata }) { a in
                            Button { to = a; text = "" } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: "\(a.city) (\(a.iata))").foregroundStyle(Color.ink)
                                    Text(a.name).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section {
                    Toggle(L10n.t("Hand luggage only"), isOn: $handLuggageOnly)
                } footer: {
                    Text(L10n.f("Arrive by %@, %lld min before departure: 2 hours within the Schengen area, 3 hours outside it, 30 minutes less with hand luggage only. Your airline's advice comes first.",
                                Fmt.time(info.arriveBy), info.leadMinutes))
                }
            }
            .navigationTitle(L10n.t("To my flight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(info); dismiss() }
                        .accessibilityIdentifier("flightSave")
                }
            }
        }
        .presentationDetents([.large])
    }
}

import SwiftUI

/// The small line above the route that leaves last and still arrives tonight ("Last connection").
/// The app labels no other route: routes are listed as the planner returns them (owner, 2026-12-09).
struct RouteTagLine: View {
    /// The symbol of the last connection (the jump capsule uses it too).
    static let lastConnectionSymbol = "moon.stars"

    var body: some View {
        (Text(Image(systemName: Self.lastConnectionSymbol)).foregroundStyle(Color.ink)
            + Text(verbatim: " " + L10n.t("Last connection")).foregroundStyle(Color.ink))
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityIdentifier("smartBadges")
    }
}

/// On a route: each change with its minutes to change, the walk and the vehicle that takes over if it is missed.
/// Shown with smart routing off too (feedback on build 98): the changes are information about the route.
struct SmartChangesSection: View {
    let itinerary: Itinerary
    @AppStorage(SmartRouting.enabledKey) private var enabled = true

    var body: some View {
        if !itinerary.isDirect {
            let changes = SmartRouting.changes(itinerary)
            let lastRide = itinerary.legs.lastIndex(where: \.isTransit)
            Section {
                if changes.isEmpty {
                    Label(L10n.t("No change: nothing to miss"), systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(Color.live)
                }
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    ChangeFactsRow(change: change, isLastRide: change.outgoingIndex == lastRide,
                                   record: TripLearning.isEnabled ? TripLearning.record(of: change, in: TripLearning.observations) : nil)
                }
            } header: {
                Text(enabled ? L10n.t("Smart routing") : L10n.t("Changes"))
            }
        }
    }
}

struct ChangeFactsRow: View {
    let change: SmartRouting.Change
    let isLastRide: Bool
    /// The rider's own record of this change, once made 3 times or more ("You made this change 4 of 5 times").
    var record: (made: Int, of: Int)? = nil

    private var tint: Color {
        switch change.state {
        case .cancelled, .missed: return .danger
        case .tight: return .delay
        case .throughRun, .ok: return .secondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: change.state == .cancelled || change.state == .missed ? "exclamationmark.triangle.fill" : "arrow.triangle.swap")
                    .foregroundStyle(tint == .secondary ? Color.ink : tint)
                Text(L10n.f("Change at %@", change.stopName)).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
            }
            Text(verbatim: change.factText)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
            if let record {
                Text(L10n.f("You made this change %lld of %lld times", record.made, record.of))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let backup = SmartRouting.backup(for: change.outgoing), change.source != .throughRun {
                let then = isLastRide ? L10n.f("Arrive %@", Fmt.time(backup.arrival, tz: change.outgoing.to.tz))
                    : L10n.t("still makes the next change")
                Label(L10n.f("If missed: %@ at %@", backup.leg.lineName, Fmt.time(backup.leg.startTime, tz: backup.leg.from.tz)) + " · " + then,
                      systemImage: "arrow.uturn.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.ink)
            } else if change.state != .ok && change.source != .throughRun {
                Text(L10n.t("No backup found if you miss it.")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Settings → Smart routing.
struct SmartRoutingSettingsSection: View {
    @AppStorage(SmartRouting.enabledKey) private var enabled = true
    @AppStorage(SmartRouting.extraTransferKey) private var extraTransfer = 0
    @AppStorage(SmartRouting.ownSpeedKey) private var ownSpeed = false
    @AppStorage(SmartRouting.measuredSpeedKey) private var measuredSpeed = 0.0
    @AppStorage(SmartRouting.ownCyclingSpeedKey) private var ownCyclingSpeed = false
    @AppStorage(SmartRouting.measuredCyclingSpeedKey) private var measuredCyclingSpeed = 0.0
    @State private var measuringBike = false
    @AppStorage(SmartRouting.flatWalksKey) private var flatWalks = false
    @AppStorage(SmartRouting.learnTripsKey) private var learnTrips = false
    @AppStorage(ChangeWatch.enabledKey) private var changeAlerts = true
    @State private var measuring = false
    @State private var learnedChanges = TripLearning.observations.count

    var body: some View {
        Section {
            Toggle(isOn: $enabled) {
                Label(L10n.t("Smart routing"), systemImage: "sparkles")
            }
            .accessibilityIdentifier("smartRouting")
            if enabled {
                Picker(L10n.t("Extra time for changes"), selection: $extraTransfer) {
                    ForEach(SmartRouting.extraTransferChoices, id: \.self) { m in
                        Text(m == 0 ? L10n.t("None") : L10n.f("+%lld min", m)).tag(m)
                    }
                }
                if WalkingPace.isAvailable {
                    Toggle(isOn: $ownSpeed) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("Use my walking speed"))
                                if WalkingPace.healthAvailable {
                                    Text(L10n.t("From Apple Health"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: WalkingPace.healthAvailable ? "heart.fill" : "figure.walk")
                                .foregroundStyle(WalkingPace.healthAvailable ? Color.pink : Color.ink)
                        }
                    }
                    .accessibilityIdentifier("walkingSpeedHealth")
                    .onChange(of: ownSpeed) { _, on in if on { Task { await measure() } } }
                    if ownSpeed {
                        if measuring {
                            ProgressView()
                        } else if measuredSpeed > 0 {
                            LabeledContent(L10n.t("Your walking speed"), value: Self.speedText(measuredSpeed))
                            if let source = WalkingPace.source {
                                Label(source == .health ? L10n.t("From Apple Health") : L10n.t("From the step counter"),
                                      systemImage: source == .health ? "heart.fill" : "figure.walk")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Text(L10n.t("Not enough walking measured yet.")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if CyclingPace.isAvailable {
                    Toggle(isOn: $ownCyclingSpeed) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("Use my cycling speed"))
                                Text(L10n.t("From your bike rides in Apple Health"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "bicycle").foregroundStyle(Color.ink)
                        }
                    }
                    .accessibilityIdentifier("cyclingSpeedHealth")
                    .onChange(of: ownCyclingSpeed) { _, on in if on { Task { await measureBike() } } }
                    if ownCyclingSpeed {
                        if measuringBike {
                            ProgressView()
                        } else if SmartRouting.cyclingSpeedRange.contains(measuredCyclingSpeed) {
                            LabeledContent(L10n.t("Your cycling speed"), value: Self.speedText(measuredCyclingSpeed))
                        } else {
                            Text(L10n.t("No bike rides found in Apple Health yet.")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Toggle(L10n.t("Avoid steep walks"), isOn: $flatWalks)
                Toggle(isOn: $learnTrips) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("Learn from my trips"))
                        Text(learnedChanges > 0 ? L10n.f("Learned from %lld changes. Stays on this iPhone.", learnedChanges)
                             : L10n.t("How long your changes take, from your started trips. Stays on this iPhone."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("learnFromTrips")
                Toggle(L10n.t("Change alerts"), isOn: $changeAlerts)
                    .accessibilityIdentifier("changeAlerts")
                if learnedChanges > 0 {
                    Button(L10n.t("Reset learned preferences")) {
                        TripLearning.reset()
                        learnedChanges = 0
                    }
                }
            }
        } header: {
            Text(L10n.t("Smart routing"))
        } footer: {
            Text(L10n.t("Routes are listed by departure, as the planner returns them."))
        }
        .task {
            if enabled && ownSpeed { await measure() }
            if enabled && ownCyclingSpeed { await measureBike() }
        }
    }

    private func measureBike() async {
        measuringBike = true
        if let v = await CyclingPace.measure() { measuredCyclingSpeed = v }
        measuringBike = false
    }

    private func measure() async {
        measuring = true
        if let v = await WalkingPace.measure() { measuredSpeed = v }
        measuring = false
    }

    static func speedText(_ metersPerSecond: Double) -> String {
        Measurement(value: metersPerSecond * 3.6, unit: UnitSpeed.kilometersPerHour)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}

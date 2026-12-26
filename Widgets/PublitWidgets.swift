import SwiftUI
import WidgetKit
import ActivityKit

/// Picks the bundle at launch: from iOS 18 the Live Activity is also offered to Apple Watch.
@main
enum PublitWidgetsEntry {
    static func main() {
        if #available(iOS 18.0, *) {
            PublitWidgetsWithWatch.main()
        } else {
            PublitWidgets.main()
        }
    }
}

struct PublitWidgets: WidgetBundle {
    var body: some Widget {
        DeparturesWidget()
        NearbyWidget()
        ShortcutsWidget()
        TripLiveActivity()
    }
}

@available(iOS 18.0, *)
struct PublitWidgetsWithWatch: WidgetBundle {
    var body: some Widget {
        DeparturesWidget()
        NearbyWidget()
        ShortcutsWidget()
        WatchTripLiveActivity()
        // Control Center, Lock Screen and Action Button (iOS 18).
        RouteControl()
    }
}

private extension Color {
    init(hexString: String?, fallback: Color) {
        guard var s = hexString, !s.isEmpty else { self = fallback; return }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { self = fallback; return }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

private struct LineChip: View {
    let state: TripActivityAttributes.ContentState
    /// In the compact Dynamic Island the name is cut to 8 characters before layout: the island takes
    /// the views' ideal width, and a frame cap does not lower that.
    var compact = false
    /// The watch card has room for three short lines: a smaller chip without its own height (#309).
    var dense = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if let full = state.lineName {
            let name = compact && full.count > 8 ? String(full.prefix(7)) + "…" : full
            Text(name)
                .font((dense ? Font.caption2 : Font.caption).weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, dense ? 5 : 6).padding(.vertical, dense ? 0 : 2)
                .background(Color(hexString: state.lineColor, fallback: .gray), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(Color(hexString: state.lineTextColor, fallback: .white))
                // Near-black lines on the dark Dynamic Island and lock screen get an edge.
                .overlay {
                    if LineColors.blendsIn(state.lineColor, dark: scheme == .dark) {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
                    }
                }
        } else {
            Image(systemName: "figure.walk")
        }
    }
}

/// The platform of the next departure; orange when it changed.
private struct PlatformChip: View {
    let state: TripActivityAttributes.ContentState
    /// As for `LineChip`: the smaller chip of the watch card.
    var dense = false
    var body: some View {
        if let p = state.platform {
            let changed = state.platformChanged == true
            HStack(spacing: 3) {
                if changed { Image(systemName: "exclamationmark.triangle.fill") }
                Text(p)
            }
            .font((dense ? Font.caption2 : Font.caption).weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, dense ? 5 : 6).padding(.vertical, dense ? 0 : 2)
            .foregroundStyle(changed ? Color.orange : Color.primary)
            .background((changed ? Color.orange : Color.secondary).opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
        }
    }
}

/// The countdown still ahead when the activity is drawn (see `ActivityCue`); the clock time once all are over.
private struct Countdown: View {
    let state: TripActivityAttributes.ContentState
    /// False in the compact island: "60:56" instead of "1:00:56".
    var showsHours = true
    var body: some View {
        // One reading of the clock: with two, the event could fall between them and the range trap.
        let now = Date.now
        switch state.display(at: now) {
        case .cancelled: Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel(Text("Connection cancelled"))
        // Wish #65: on board, the stops to go in place of the time, when chosen and known from the location.
        case .stops(let n): StopsLeft(count: n)
        case .timer(_, let target):
            // Always a live timer (an activity is not redrawn as time passes). Without hours it reads "99:59"
            // at most; 100 min or more away it keeps the hours ("1:40:00"), never "480:12".
            Text(timerInterval: now...target, countsDown: true,
                 showsHours: showsHours || target.timeIntervalSince(now) >= 100 * 60)
                .monospacedDigit()
        case .clock(let time): Text(time, style: .time)
        }
    }
}

/// "3 stops" where there is room, else a stop symbol and the number (the narrow Dynamic Island).
private struct StopsLeft: View {
    let count: Int
    var body: some View {
        ViewThatFits {
            Text(verbatim: Fmt.stops(count))
            HStack(spacing: 2) {
                Image(systemName: "smallcircle.filled.circle")
                Text(verbatim: "\(count)")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Fmt.stops(count)))
        }
        .monospacedDigit()
    }
}

extension TripActivityAttributes.ContentState {
    func display(at now: Date) -> ActivityCue.Display {
        ActivityCue.display(phase: phase, nextEvent: nextEvent, legTime: legTime, boarding: boardAt != nil,
                            arrival: arrival, stopsLeft: stopsLeft, now: now)
    }

    func cue(at now: Date) -> (cue: ActivityCue, at: Date)? {
        ActivityCue.pick(phase: phase, nextEvent: nextEvent, legTime: legTime, boarding: boardAt != nil,
                         arrival: arrival, now: now)
    }
}

/// The same Live Activity, also offered to Apple Watch (Smart Stack) and CarPlay in the small family.
@available(iOS 18.0, *)
struct WatchTripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        TripLiveActivity().body.supplementalActivityFamilies([.small])
    }
}

/// Picks the compact watch layout for the small family, the full one elsewhere.
@available(iOS 18.0, *)
private struct FamilyAdaptiveView: View {
    let attributes: TripActivityAttributes
    let state: TripActivityAttributes.ContentState
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small:
            // The watch draws this card as in dark mode whatever the iPhone is set to. The iPhone's own
            // background is white in light mode, so text and ground are fixed here: light on dark (#176).
            // Three lines fill the card at the standard text size; larger text pushed the third line out
            // at the bottom (wish #55), so the card's text stays this size at most.
            SmallActivityView(state: state).padding(.horizontal, 8).padding(.vertical, 4)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .activityBackgroundTint(Color(hexString: LineColors.smallActivitySurface.hex, fallback: .black))
        default:
            LockScreenView(attributes: attributes, state: state).padding(16)
                .activityBackgroundTint(ActivityContent.lockScreenTint)
        }
    }
}

/// Watch Smart Stack: the countdown with what it counts to, what to do now and the vehicle.
/// The card is about three short lines high (some 70 pt on a 41 mm watch, less with large text) and
/// whatever is taller is cut off at the top and the bottom (#309, wish #55). A Live Activity is laid out
/// at its ideal size, so `ViewThatFits` always took the tallest variant and the card was still cut.
/// The layout is therefore fixed at three lines that never wrap: countdown, headline, vehicle (or the
/// destination on a walk). No progress bar here; the lock screen has it.
private struct SmallActivityView: View {
    let state: TripActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // "Get off in 29:14" on one line; the label shrinks, the time is never cut.
            HStack(alignment: .center, spacing: 5) {
                StepIcon(state: state, size: 18)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    CueLabel(state: state).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    // A running timer takes all the width it can get: kept to the space of "1:23:45".
                    Countdown(state: state).font(.body.weight(.bold)).lineLimit(1)
                        .frame(maxWidth: 70, alignment: .leading).layoutPriority(1)
                }
                Spacer(minLength: 0)
            }
            Text(state.headline).font(.caption.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
            if hasVehicle {
                HStack(spacing: 4) {
                    if state.lineName != nil { LineChip(state: state, dense: true) }
                    PlatformChip(state: state, dense: true)
                    DelayText(state: state).font(.caption2.weight(.semibold))
                    if let direction = state.direction {
                        Text(verbatim: direction).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .lineLimit(1)
            } else if let destination = state.destination {
                Text(verbatim: destination).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Whether there is anything to say about the vehicle (a walk to the destination has no such line).
    private var hasVehicle: Bool {
        state.phase != "arrived" && (state.lineName != nil || state.platform != nil || state.delayMinutes > 0)
    }
}

/// The step under way as an icon: walking in grey, a ride in the colour of its line.
private struct StepIcon: View {
    let state: TripActivityAttributes.ContentState
    var size: CGFloat = 30
    var body: some View {
        let mode = state.stepMode ?? (state.lineName == nil ? "WALK" : "BUS")
        let ride = ModeStyle.isTransit(mode) && state.lineName != nil
        let symbol = state.phase == "arrived" ? "flag.checkered"
            : state.phase == "cancelled" ? "exclamationmark.triangle.fill" : ModeStyle.symbol(mode)
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(ride ? Color(hexString: state.lineTextColor, fallback: .white) : Color.primary)
            .frame(width: size, height: size)
            .background(ride ? Color(hexString: state.lineColor, fallback: .gray) : Color.secondary.opacity(0.22), in: Circle())
            .accessibilityHidden(true)
    }
}

/// What the countdown counts to: "Leave in", "Departs in", "Get off in", "Arrive in".
private struct CueLabel: View {
    let state: TripActivityAttributes.ContentState
    var body: some View {
        switch state.cue(at: .now)?.cue {
        case .leave: Text("Leave in")
        case .departs: Text("Departs in")
        case .getOff: Text("Get off in")
        case .arrive: Text("Arrive in")
        case nil: EmptyView()
        }
    }
}

private struct DelayText: View {
    let state: TripActivityAttributes.ContentState
    var body: some View {
        if state.delayMinutes > 0 {
            Text(verbatim: "+\(state.delayMinutes) min").foregroundStyle(.orange)
        }
    }
}

/// From the start of the trip to its arrival. Runs by itself between updates (no redraws needed).
private struct TripProgressBar: View {
    let state: TripActivityAttributes.ContentState
    var body: some View {
        if let start = state.tripStart, start < state.arrival, state.phase != "cancelled" {
            ProgressView(timerInterval: start...state.arrival, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(Color(hexString: state.lineColor, fallback: .primary))
            .labelsHidden()
        }
    }
}

/// The vehicle that matters: line, direction, platform and its time (departure while waiting, arrival on board).
private struct VehicleRow: View {
    let state: TripActivityAttributes.ContentState
    var body: some View {
        if state.lineName != nil, state.phase != "arrived" {
            HStack(spacing: 6) {
                LineChip(state: state)
                if let direction = state.direction {
                    Text(verbatim: "→ " + direction).font(.subheadline.weight(.medium)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if state.phase != "riding" { PlatformChip(state: state) }
                if let time = state.legTime {
                    Text(time, style: .time).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
    }
}

/// The background is set per family (not once for all): the lock screen follows the iPhone's
/// appearance, the small family has its own fixed dark ground.
private struct ActivityContent: View {
    let attributes: TripActivityAttributes
    let state: TripActivityAttributes.ContentState
    /// The design's card surface (white, dark grey in dark mode), opaque: the system grey at 85 % let the
    /// wallpaper through and read as the wrong colour next to Publit's own cards (wish #56).
    static let lockScreenTint = Color(Palette.surface)
    var body: some View {
        if #available(iOS 18.0, *) {
            FamilyAdaptiveView(attributes: attributes, state: state)
        } else {
            LockScreenView(attributes: attributes, state: state).padding(16)
                .activityBackgroundTint(Self.lockScreenTint)
        }
    }
}

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            ActivityContent(attributes: context.attributes, state: context.state)
                .widgetURL(context.attributes.tripURL)
        } dynamicIsland: { context in
            // Long press opens this. iOS gives it at most about 160 pt of height; anything taller and the
            // island does not open at all, so it stays to a short top row and two lines below.
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StepIcon(state: context.state, size: 30).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    // Label and countdown share one right edge. A timer text takes all the width it is offered
                    // and draws its digits at the leading edge unless told otherwise, so "18:42" floated left
                    // of its label and read like a clock time (Elijá's screenshot, build 175). The padding keeps
                    // both off the island's rounded corner, which cut "Get off in" to "Get off i".
                    VStack(alignment: .trailing, spacing: 0) {
                        CueLabel(state: context.state).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Countdown(state: context.state).font(.title3.weight(.semibold)).lineLimit(1)
                            .multilineTextAlignment(.trailing)
                    }
                    .frame(width: 84, alignment: .trailing)
                    .padding(.top, 4).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.headline).font(.subheadline.weight(.semibold))
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        // On board: next stop and stops to go; otherwise the vehicle to catch.
                        if context.state.phase == "riding", !context.state.detail.isEmpty {
                            Text(context.state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            VehicleRow(state: context.state)
                        }
                        TripProgressBar(state: context.state)
                        HStack(spacing: 6) {
                            Image(systemName: "flag.checkered").font(.caption2).foregroundStyle(.secondary)
                            Text(verbatim: context.state.destination ?? context.attributes.title).font(.caption).lineLimit(1)
                                .layoutPriority(-1)
                            Text(context.state.arrival, style: .time).font(.caption.weight(.semibold)).monospacedDigit()
                                .strikethrough(context.state.phase == "cancelled")
                                .fixedSize()
                            Spacer(minLength: 4)
                            if context.attributes.hasTicket {
                                // The place name gives way, never the button.
                                Link(destination: context.attributes.ticketsURL) {
                                    Label("Show ticket", systemImage: "ticket").font(.caption.weight(.semibold)).lineLimit(1)
                                }
                                .fixedSize()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The bottom corners of the island are round: without this, the ticket button and the end
                    // of the progress bar ran into them ("Show ticke").
                    .padding(.horizontal, 10).padding(.bottom, 2)
                }
            } compactLeading: {
                // Only the vehicle's symbol in the line's colour: the line name and the hours made the
                // island span almost the whole width (feedback on build 156: "such a huge Dynamic Island
                // is not needed"). The name is in the expanded island and on the lock screen.
                let transit = context.state.stepMode.map(ModeStyle.isTransit) ?? false
                Image(systemName: ModeStyle.symbol(context.state.stepMode ?? "WALK"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(transit ? Color(hexString: context.state.lineColor, fallback: .white) : .white)
                    .frame(width: 22)
            } compactTrailing: {
                // A fixed width, not maxWidth: a timer text's ideal width is huge, iOS sizes the island by
                // ideal widths, and maxWidth passes that through, so the island spanned the screen.
                // Minutes and seconds ("42:10", up to "99:59"), so it stays narrow; hours only 100 min or more away.
                let far = context.state.cue(at: .now).map { $0.at.timeIntervalSinceNow >= 100 * 60 } ?? false
                Countdown(state: context.state, showsHours: false).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .multilineTextAlignment(.trailing).frame(width: far ? 56 : 46, alignment: .trailing)
            } minimal: {
                // Shown when another app's activity shares the island: a small bubble, about 36 pt.
                Countdown(state: context.state).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    .multilineTextAlignment(.center).frame(width: 36)
            }
            .widgetURL(context.attributes.tripURL)
        }
    }
}

private struct LockScreenView: View {
    let attributes: TripActivityAttributes
    let state: TripActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // What to do now, and the countdown with what it counts to.
            HStack(alignment: .top, spacing: 10) {
                StepIcon(state: state, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.headline).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if state.phase == "beforeLeaving", let stop = state.boardAt {
                        Text(L10n.f("from %@", stop)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else if state.phase == "riding" || state.lineName == nil, !state.detail.isEmpty {
                        Text(state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    CueLabel(state: state).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    Countdown(state: state).font(.title2.weight(.bold)).multilineTextAlignment(.trailing)
                    DelayText(state: state).font(.caption.weight(.semibold))
                }
                .frame(maxWidth: 110, alignment: .trailing)
            }
            VehicleRow(state: state)
            if state.phase == "riding", let then = state.then {
                HStack(spacing: 6) {
                    Text(then).font(.caption.weight(.semibold)).lineLimit(1)
                    PlatformChip(state: state)
                }
            }
            // How far along, where it ends and when, and the ticket.
            VStack(alignment: .leading, spacing: 4) {
                TripProgressBar(state: state)
                HStack(spacing: 6) {
                    Image(systemName: "flag.checkered").font(.caption2).foregroundStyle(.secondary)
                    Text(verbatim: state.destination ?? attributes.title).font(.caption).lineLimit(1)
                    Text(state.arrival, style: .time).font(.caption.weight(.semibold)).monospacedDigit()
                        .strikethrough(state.phase == "cancelled")
                    Spacer(minLength: 4)
                    if attributes.hasTicket {
                        Link(destination: attributes.ticketsURL) {
                            Label("Show ticket", systemImage: "ticket")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .foregroundStyle(Color(Palette.ink))
                                .background(Color(Palette.fill), in: Capsule())
                        }
                    }
                }
            }
        }
    }
}

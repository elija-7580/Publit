// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

// The live demos of the 1.4 story (`ReleaseStory.Demo`), drawn with plain shapes and sample data:
// no network, no location. Like the others in `ReleaseStoryView.swift` they move only while their
// page is on screen (`active`) and show their end state with Reduce Motion.

/// A line through points given in 0…1 of the frame.
struct StoryPolyline: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        func at(_ pt: CGPoint) -> CGPoint { CGPoint(x: rect.minX + pt.x * rect.width, y: rect.minY + pt.y * rect.height) }
        p.move(to: at(first))
        for pt in points.dropFirst() { p.addLine(to: at(pt)) }
        return p
    }
}

/// A line badge in the line's own colour, as in lists and departures.
private struct StoryLineBadge: View {
    let name: String
    let color: Color

    var body: some View {
        Text(verbatim: name)
            .font(.caption.weight(.heavy)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// The live trip in tiles: ride, change, next ride. Swipes on by itself every two seconds (a swipe by
/// hand pauses that), and the minutes to your stop count down.
struct LiveTilesDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var tick = 0
    @State private var drag: CGFloat = 0
    @State private var touched = Date.distantPast

    private struct Tile {
        let badge: String?
        let color: Color
        let kind: String
        let title: String
        let detail: String
        let minutes: Int
    }

    private var tiles: [Tile] {
        let left = max(1, 6 - tick % 6)
        return [
            Tile(badge: "U4", color: Color(hex: "319F49") ?? .green, kind: L10n.t("Ride"), title: "Hütteldorf",
                 detail: L10n.f("Get off at %@", "Längenfeldgasse"), minutes: left),
            Tile(badge: nil, color: Color.signature, kind: "U4 → U6", title: L10n.f("Change at %@", "Längenfeldgasse"),
                 detail: L10n.f("Platform %@", "2"), minutes: 4),
            Tile(badge: "U6", color: Color(hex: "9E6B34") ?? .brown, kind: L10n.t("Ride"), title: "Siebenhirten",
                 detail: L10n.f("Get off at %@", "Philadelphiabrücke"), minutes: left + 9),
        ]
    }

    var body: some View {
        let list = tiles
        VStack(spacing: 12) {
            GeometryReader { geo in
                let width = geo.size.width * 0.84
                HStack(spacing: 10) {
                    ForEach(list.indices, id: \.self) { i in
                        tile(list[i])
                            .frame(width: width)
                            .scaleEffect(i == index ? 1 : 0.94)
                            .opacity(i == index ? 1 : 0.5)
                    }
                }
                .offset(x: -CGFloat(index) * (width + 10) + drag)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .contentShape(Rectangle())
                // Above the page swipe of the story, so swiping moves the tiles instead of the page.
                .highPriorityGesture(DragGesture(minimumDistance: 8)
                    .onChanged { drag = $0.translation.width }
                    .onEnded { value in
                        touched = Date()
                        withAnimation(reduceMotion ? nil : .snappy) {
                            if value.translation.width < -40 { index = min(list.count - 1, index + 1) }
                            if value.translation.width > 40 { index = max(0, index - 1) }
                            drag = 0
                        }
                    })
            }
            .frame(height: 140)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 5) {
                ForEach(list.indices, id: \.self) { i in
                    Capsule().fill(i == index ? Color.ink : Color.ink.opacity(0.2))
                        .frame(width: i == index ? 16 : 6, height: 6)
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(list.map { "\($0.kind), \($0.title)" }.joined(separator: "; "))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: index = min(list.count - 1, index + 1)
            case .decrement: index = max(0, index - 1)
            @unknown default: break
            }
        }
        .task(id: active) { await run() }
    }

    private func tile(_ t: Tile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let badge = t.badge {
                    StoryLineBadge(name: badge, color: t.color)
                } else {
                    Image(systemName: "figure.walk").font(.caption.weight(.bold))
                        .foregroundStyle(Color(white: 0.07))
                        .frame(width: 26, height: 22)
                        .background(t.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Text(verbatim: t.kind).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Text(verbatim: t.title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: t.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 6)
                Text(verbatim: L10n.f("%lld min", t.minutes))
                    .font(.title3.weight(.heavy).monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func run() async {
        guard active, !reduceMotion else {
            index = 0
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(2000))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { tick += 1 }
            if Date().timeIntervalSince(touched) > 4 {
                index = (index + 1) % 3
            }
        }
    }
}

/// Route options as tiles: the three modes and two wishes light up one after the other; a tap
/// switches a tile by hand (and stops the demo from switching it back).
struct RouteTilesDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chosen: Set<Int> = [0, 1, 2]
    @State private var byHand = false

    private let options: [(symbol: String, title: String, value: String)] = [
        ("train.side.front.car", L10n.t("Train"), "S · REX · RJ"),
        ("tram.fill", L10n.t("Tram"), "D · 2 · 71"),
        ("bus.fill", L10n.t("Bus"), "13A · 48A"),
        ("arrow.triangle.swap", L10n.t("Fewer changes"), "≤ 1"),
        ("figure.walk", L10n.t("Less walking"), "≤ " + L10n.f("%lld min", 5)),
    ]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    byHand = true
                    if chosen.contains(i) { chosen.remove(i) } else { chosen.insert(i) }
                } label: {
                    PlanOptionTile(symbol: options[i].symbol, title: options[i].title,
                                   value: options[i].value, active: chosen.contains(i))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(options[i].title)
                .accessibilityAddTraits(chosen.contains(i) ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: chosen)
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            if !byHand { chosen = [0, 1, 3] }
            return
        }
        // Wishes on, a mode off, and back again: the loop ends where it began.
        let steps = [3, 4, 2, 2, 4, 3]
        while !Task.isCancelled {
            for i in steps {
                try? await Task.sleep(for: .milliseconds(1100))
                guard !Task.isCancelled, !byHand else { return }
                if chosen.contains(i) { chosen.remove(i) } else { chosen.insert(i) }
            }
        }
    }
}

/// Hatching for an area without timetable data.
private struct StoryHatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 8
        }
        return p
    }
}

/// The city view: metro lines in their colours, trams as a fine grey net, and every bus as a calm
/// thin line fading in behind them. The mode bar switches them off and on; a hatched corner has no
/// timetable data and says so.
struct CityBusesDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busCount = 0
    @State private var hidden: Set<Int> = []

    private static let metros: [(hex: String, points: [CGPoint])] = [
        ("E3000F", [CGPoint(x: 0.42, y: 0), CGPoint(x: 0.46, y: 0.4), CGPoint(x: 0.5, y: 0.62), CGPoint(x: 0.44, y: 1)]),
        ("A762A3", [CGPoint(x: 0.12, y: 0.3), CGPoint(x: 0.36, y: 0.38), CGPoint(x: 0.52, y: 0.3), CGPoint(x: 0.7, y: 0.12)]),
        ("EE7D00", [CGPoint(x: 0, y: 0.52), CGPoint(x: 0.3, y: 0.5), CGPoint(x: 0.5, y: 0.47), CGPoint(x: 0.86, y: 0.58)]),
        ("319F49", [CGPoint(x: 0.08, y: 0.86), CGPoint(x: 0.3, y: 0.66), CGPoint(x: 0.52, y: 0.42), CGPoint(x: 0.6, y: 0.08)]),
        ("9E6B34", [CGPoint(x: 0.22, y: 0), CGPoint(x: 0.25, y: 0.42), CGPoint(x: 0.3, y: 0.7), CGPoint(x: 0.24, y: 1)]),
    ]
    private static let trams: [[CGPoint]] = [
        [CGPoint(x: 0.3, y: 0.2), CGPoint(x: 0.56, y: 0.2), CGPoint(x: 0.64, y: 0.44), CGPoint(x: 0.5, y: 0.7), CGPoint(x: 0.32, y: 0.62), CGPoint(x: 0.3, y: 0.2)],
        [CGPoint(x: 0, y: 0.24), CGPoint(x: 0.3, y: 0.2)],
        [CGPoint(x: 0.64, y: 0.44), CGPoint(x: 1, y: 0.36)],
        [CGPoint(x: 0.5, y: 0.7), CGPoint(x: 0.58, y: 1)],
    ]
    /// Sixteen bus lines across the whole city, alternately running across and down.
    private static let buses: [[CGPoint]] = (0..<16).map { i in
        let t = CGFloat(i / 2) / 7
        let wobble = CGFloat((i * 37) % 11) / 100 - 0.05
        return i.isMultiple(of: 2)
            ? [CGPoint(x: 0, y: 0.06 + t * 0.88), CGPoint(x: 0.4, y: 0.06 + t * 0.88 + wobble),
               CGPoint(x: 0.75, y: 0.1 + t * 0.8 - wobble), CGPoint(x: 1, y: 0.08 + t * 0.84)]
            : [CGPoint(x: 0.04 + t * 0.92, y: 0), CGPoint(x: 0.06 + t * 0.88 + wobble, y: 0.45),
               CGPoint(x: 0.02 + t * 0.94 - wobble, y: 1)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                chip(0, "tram.fill", L10n.t("Metro"))
                chip(1, "lightrail.fill", L10n.t("Tram"))
                chip(2, "bus.fill", L10n.t("Bus"))
            }
            ZStack {
                Color.inkFill.opacity(0.5)
                StoryPolyline(points: [CGPoint(x: 0.55, y: 0), CGPoint(x: 0.72, y: 0.35), CGPoint(x: 1, y: 0.62)])
                    .stroke(Color.routeAhead.opacity(0.18), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                ForEach(Self.buses.indices, id: \.self) { i in
                    StoryPolyline(points: Self.buses[i])
                        .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                        .opacity(!hidden.contains(2) && i < busCount ? 0.55 : 0)
                }
                ForEach(Self.trams.indices, id: \.self) { i in
                    StoryPolyline(points: Self.trams[i])
                        .stroke(Color.gray, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .opacity(hidden.contains(1) ? 0 : 0.8)
                }
                ForEach(Self.metros.indices, id: \.self) { i in
                    StoryPolyline(points: Self.metros[i].points)
                        .stroke(Color(hex: Self.metros[i].hex) ?? .gray, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .opacity(hidden.contains(0) ? 0 : 1)
                }
                GeometryReader { geo in
                    let veil = CGRect(x: geo.size.width * 0.64, y: geo.size.height * 0.66,
                                      width: geo.size.width * 0.36, height: geo.size.height * 0.34)
                    ZStack {
                        Color.surface.opacity(0.94)
                        StoryHatch().stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        Text(verbatim: L10n.t("No timetable data"))
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).minimumScaleFactor(0.7)
                            .padding(6)
                    }
                    .frame(width: veil.width, height: veil.height)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, style: .continuous))
                    .offset(x: veil.minX, y: veil.minY)
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
        }
        .animation(.easeOut(duration: 0.35), value: busCount)
        .animation(.easeInOut(duration: 0.3), value: hidden)
        .task(id: active) { await run() }
    }

    private func chip(_ mode: Int, _ symbol: String, _ title: String) -> some View {
        let on = !hidden.contains(mode)
        return Button {
            if on { hidden.insert(mode) } else { hidden.remove(mode) }
        } label: {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(on ? Color.onInk : Color.ink)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(on ? Color.ink : Color.inkFill, in: Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func run() async {
        guard active, !reduceMotion else {
            busCount = Self.buses.count
            return
        }
        busCount = 0
        try? await Task.sleep(for: .milliseconds(500))
        for _ in Self.buses.indices {
            guard !Task.isCancelled else { return }
            busCount += 1
            try? await Task.sleep(for: .milliseconds(130))
        }
    }
}

/// Lines in their own colours: each badge draws its line in the same colour, one after the other.
struct LineColoursDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = 0

    private let lines: [(name: String, hex: String)] = [
        ("S45", TrainBrand.viennaS45),
        ("S1", TrainBrand.austrianSBahn),
        ("RJ", TrainBrand.oebbRed),
        ("U6", "9E6B34"),
        ("13A", "2C5AA0"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines.indices, id: \.self) { i in
                let color = Color(hex: lines[i].hex) ?? .gray
                let lift: CGFloat = i.isMultiple(of: 2) ? 0.3 : -0.3
                HStack(spacing: 12) {
                    StoryLineBadge(name: lines[i].name, color: color)
                        .frame(width: 48, alignment: .leading)
                    StoryPolyline(points: [CGPoint(x: 0, y: 0.5), CGPoint(x: 0.3, y: 0.5 - lift),
                                           CGPoint(x: 0.65, y: 0.5 + lift), CGPoint(x: 1, y: 0.5)])
                        .trim(from: 0, to: i < drawn ? 1 : 0)
                        .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .frame(height: 22)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.map { $0.name }.joined(separator: ", "))
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            drawn = lines.count
            return
        }
        while !Task.isCancelled {
            drawn = 0
            for _ in lines.indices {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.6)) { drawn += 1 }
            }
            try? await Task.sleep(for: .milliseconds(2400))
        }
    }
}

// MARK: - Demos of the 1.3 store story (build 177)

/// One row of the 1.3 demos: a line badge (or a symbol), a title and something on the right.
private struct StoryRow<Trailing: View>: View {
    let badge: String?
    let color: Color
    let title: String
    var struck = false
    var highlighted = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            if let badge { StoryLineBadge(name: badge, color: color) }
            Text(verbatim: title).font(.subheadline.weight(.semibold))
                .strikethrough(struck, color: Color.danger)
                .foregroundStyle(struck ? Color.secondary : (highlighted ? Color(white: 0.07) : Color.primary))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(highlighted ? Color.signature : Color.inkFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A saved commute from Home to Work: "Leave in" counts down, then the S45 runs late and the time
/// to leave moves back by the delay.
struct CommuteDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var minutes = 6
    @State private var late = false

    private let delay = 4
    private let s45 = Color(hex: TrainBrand.viennaS45) ?? .green

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.caption.weight(.bold))
                Text(verbatim: L10n.t("Commute")).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Text(verbatim: L10n.t("Home") + " → " + L10n.t("Work")).font(.caption).foregroundStyle(.secondary)
            }
            StoryRow(badge: "S45", color: s45, title: "Handelskai") {
                Text(verbatim: L10n.f("Leave in %lld min", minutes))
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .contentTransition(.numericText())
            }
            if late {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(verbatim: L10n.f("%@ is %lld min late", "S45", delay))
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .snappy, value: late)
        .animation(reduceMotion ? nil : .snappy, value: minutes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("Commute") + ", " + L10n.f("Leave in %lld min", minutes)
                            + (late ? ", " + L10n.f("%@ is %lld min late", "S45", delay) : ""))
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            late = true
            minutes = 3 + delay
            return
        }
        while !Task.isCancelled {
            late = false
            minutes = 6
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(1000))
                guard !Task.isCancelled else { return }
                minutes -= 1
            }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            late = true
            minutes += delay
            try? await Task.sleep(for: .milliseconds(3200))
        }
    }
}

/// The live trip ahead: the bus after the change is cancelled, and a better way from the next stop
/// appears with "Switch to this connection".
struct RerouteDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    private let u4 = Color(hex: "319F49") ?? .green
    private let bus = Color(hex: "2C5AA0") ?? .blue
    private let u6 = Color(hex: "9E6B34") ?? .brown

    var body: some View {
        VStack(spacing: 8) {
            StoryRow(badge: "U4", color: u4, title: L10n.f("Change at %@", "Längenfeldgasse")) {
                Text(verbatim: "08:12").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            StoryRow(badge: "12A", color: bus, title: "Eichenstraße", struck: step >= 1) {
                Text(verbatim: step >= 1 ? L10n.t("Cancelled") : "08:16")
                    .font(.subheadline.weight(step >= 1 ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(step >= 1 ? Color.danger : Color.secondary)
            }
            if step >= 2 {
                StoryRow(badge: "U6", color: u6, title: L10n.t("Switch to this connection"), highlighted: true) {
                    Text(verbatim: "08:15").font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(Color(white: 0.07))
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("12A " + L10n.t("Cancelled") + ", U6, " + L10n.t("Switch to this connection"))
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            step = 2
            return
        }
        while !Task.isCancelled {
            step = 0
            for next in 1...2 {
                try? await Task.sleep(for: .milliseconds(1300))
                guard !Task.isCancelled else { return }
                step = next
            }
            try? await Task.sleep(for: .milliseconds(3000))
        }
    }
}

/// Your own numbers: trips, kilometres and the time delays cost you count up, and six months grow
/// as bars.
struct StatisticsDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var share: Double = 1

    private let months: [Double] = [0.45, 0.6, 0.5, 0.8, 0.7, 1]

    var body: some View {
        let trips = Int((38 * share).rounded())
        let km = Int((412 * share).rounded())
        let lost = Int((47 * share).rounded())
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                number("\(trips)", L10n.t("Trips"))
                number("\(km)", L10n.t("Kilometres"))
                number(L10n.f("%lld min", lost), L10n.t("Lost time"))
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(months.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(i == months.count - 1 ? Color.signature : Color.ink.opacity(0.25))
                        .frame(height: max(4, 70 * months[i] * share))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 70, alignment: .bottom)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(L10n.t("Trips")) 38, \(L10n.t("Kilometres")) 412, \(L10n.t("Lost time")) \(L10n.f("%lld min", 47))")
        .task(id: active) { await run() }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.title3.weight(.heavy).monospacedDigit())
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func run() async {
        guard active, !reduceMotion else {
            share = 1
            return
        }
        while !Task.isCancelled {
            share = 0
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 1.4)) { share = 1 }
            try? await Task.sleep(for: .milliseconds(4200))
        }
    }
}

/// "I'm already on board": the vehicles passing where you are, one after the other in focus, until
/// the one you sit in is picked and "Where to now?" follows.
struct OnBoardDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus = -1
    @State private var picked = false

    private let vehicles: [(line: String, hex: String, towards: String)] = [
        ("D", "C8102E", "Nußdorf"),
        ("71", "C8102E", "Kaiserebersdorf"),
        ("U1", "E3000F", "Leopoldau"),
    ]
    private let mine = 1

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "tram.fill").font(.caption.weight(.bold))
                Text(verbatim: L10n.t("I'm already on board")).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
            }
            ForEach(vehicles.indices, id: \.self) { i in
                StoryRow(badge: vehicles[i].line, color: Color(hex: vehicles[i].hex) ?? .red,
                         title: vehicles[i].towards, highlighted: i == focus) {
                    if picked && i == mine {
                        Image(systemName: "checkmark").font(.subheadline.weight(.heavy))
                            .foregroundStyle(Color(white: 0.07))
                    }
                }
            }
            if picked {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text(verbatim: L10n.t("Where to now?"))
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.ink.opacity(0.25), lineWidth: 1))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: focus)
        .animation(reduceMotion ? nil : .snappy, value: picked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("I'm already on board") + ": " + vehicles.map { "\($0.line) \($0.towards)" }.joined(separator: ", "))
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            focus = mine
            picked = true
            return
        }
        while !Task.isCancelled {
            picked = false
            focus = -1
            for i in [0, 1] {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                focus = i
            }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            picked = true
            try? await Task.sleep(for: .milliseconds(3000))
        }
    }
}

/// Offline timetables: a country downloads, the phone goes into airplane mode and a route still
/// comes in, from the timetable on the phone.
struct OfflineDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 before the download, 1 downloading, 2 downloaded, 3 airplane mode, 4 the route is there.
    @State private var step = 0
    @State private var progress: Double = 0

    private let rjx = Color(hex: TrainBrand.oebbRed) ?? .red
    private var country: String { Locale.current.localizedString(forRegionCode: "AT") ?? "Österreich" }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle").font(.caption.weight(.bold))
                Text(verbatim: L10n.t("Offline timetables")).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: step >= 3 ? "airplane" : "wifi")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(step >= 3 ? Color.signature : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            HStack(spacing: 10) {
                Text(verbatim: "🇦🇹").font(.title3)
                Text(verbatim: country).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 6)
                switch step {
                case 0:
                    Text(verbatim: L10n.t("Download")).font(.footnote.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.signature, in: Capsule()).foregroundStyle(Color(white: 0.07))
                case 1:
                    ProgressView(value: progress).tint(Color.signature).frame(width: 84)
                default:
                    Label(L10n.t("Downloaded"), systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.live)
                        .labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if step >= 4 {
                StoryRow(badge: "RJX", color: rjx, title: "Wien Hbf → Salzburg Hbf", highlighted: true) {
                    Text(verbatim: "08:30").font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(Color(white: 0.07))
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("Offline timetables") + ", " + country + ", " + L10n.t("Downloaded")
                            + ", RJX Wien Hbf → Salzburg Hbf 08:30")
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            step = 4
            progress = 1
            return
        }
        while !Task.isCancelled {
            step = 0
            progress = 0
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            step = 1
            withAnimation(.easeInOut(duration: 1.4)) { progress = 1 }
            for next in 2...4 {
                try? await Task.sleep(for: .milliseconds(next == 2 ? 1500 : 1000))
                guard !Task.isCancelled else { return }
                step = next
            }
            try? await Task.sleep(for: .milliseconds(3200))
        }
    }
}

/// To my flight: the flight comes in, Publit works out when to be at the airport and the latest
/// connection that gets you there lights up.
struct FlightDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    private let s7 = Color(hex: TrainBrand.austrianSBahn) ?? .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "airplane").font(.caption.weight(.bold))
                Text(verbatim: L10n.t("To my flight")).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                if step >= 1 {
                    Text(verbatim: "VIE → LHR · 18:30").font(.caption.weight(.semibold).monospacedDigit())
                        .transition(.opacity)
                }
            }
            if step >= 2 {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                    Text(verbatim: L10n.f("Be at the airport by %@ (%lld min before)", "16:30", 120))
                        .lineLimit(2).minimumScaleFactor(0.8)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            StoryRow(badge: "S7", color: s7, title: L10n.f("Leave by %@", "15:47"), highlighted: step >= 3) {
                Text(verbatim: "16:12").font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(step >= 3 ? Color(white: 0.07) : Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .snappy, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("To my flight") + ", VIE → LHR 18:30, "
                            + L10n.f("Be at the airport by %@ (%lld min before)", "16:30", 120) + ", "
                            + L10n.f("Leave by %@", "15:47"))
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            step = 3
            return
        }
        while !Task.isCancelled {
            step = 0
            for next in 1...3 {
                try? await Task.sleep(for: .milliseconds(1100))
                guard !Task.isCancelled else { return }
                step = next
            }
            try? await Task.sleep(for: .milliseconds(3200))
        }
    }
}

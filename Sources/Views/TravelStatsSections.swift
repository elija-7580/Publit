// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI
import Charts

/// "Your statistics" (Dec 2026): the user's own trips this month, this year or in all, drawn with
/// Swift Charts. List sections, so `inkList()` makes each one a card. Ink for amounts, green / orange /
/// red only for on time / late (docs/design §1). Everything is computed on the device.
struct TravelStatsSections: View {
    @Environment(TripStore.self) private var trips
    @State private var period: TravelStats.Period = .year
    @State private var confirmingReset = false
    @State private var reviewing = false

    var body: some View {
        let s = TravelStats.summary(trips.travelLog, lost: trips.lostTime, period: period)
        Section {
            BevelSegmented(selection: $period.animation(.snappy(duration: 0.2)),
                           options: [(.month, L10n.t("Month")), (.year, L10n.t("Year")), (.all, L10n.t("All time"))])
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("statsPeriod")
        }
        if let year = YearReview.year(trips.travelLog) {
            Section {
                Button { reviewing = true } label: {
                    Label(L10n.f("Your %@ in review", String(year)), systemImage: "sparkles")
                        .labelStyle(.cardRow)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityIdentifier("yearReview")
            }
            .fullScreenCover(isPresented: $reviewing) {
                YearReviewView(review: YearReview.make(trips.travelLog, lost: trips.lostTime, year: year)) { reviewing = false }
            }
        }
        Section {
            totals(s)
            if !s.isEmpty { barChart(s) }
        } footer: {
            if s.isEmpty {
                Text("Your statistics fill up as you save or start trips. Every trip that is over counts.")
            }
        }
        if s.punctuality.measured > 0 { punctualitySection(s.punctuality) }
        if !s.modes.isEmpty { modesSection(s.modes) }
        if !s.lines.isEmpty { linesSection(Array(s.lines.prefix(5))) }
        if !s.isEmpty { heatSection(s) }
        if !s.countries.isEmpty { countriesSection(s.countries) }
        Section {
            EmptyView()
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("CO₂ against the same distance by car, with the German Environment Agency's averages per passenger kilometre (car 154 g, long-distance trains 29 g, local trains, trams and metros 54 g, buses 83 g). Computed and kept on this device only.")
                if !trips.travelLog.isEmpty {
                    Button(L10n.t("Reset statistics"), role: .destructive) { confirmingReset = true }
                        .font(.footnote)
                        .accessibilityIdentifier("resetStatistics")
                }
            }
        }
        .confirmationDialog(L10n.t("Reset statistics?"), isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(L10n.t("Reset statistics"), role: .destructive) { trips.resetStatistics() }
            Button(L10n.t("Cancel"), role: .cancel) {}
        } message: {
            Text("Trips you still have saved are counted again.")
        }
    }

    // MARK: Totals

    private func totals(_ s: TravelStats.Summary) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                figure(String(s.trips), nil, s.trips == 1 ? L10n.t("Trip") : L10n.t("Trips"))
                figure(Self.number(s.meters / 1000), "km", L10n.t("by public transport"))
            }
            GridRow {
                figure(Self.number(s.rideSeconds / 3600), "h", L10n.t("on board"))
                figure(Self.number(s.savedGrams / 1000), "kg", L10n.t("CO₂ saved against the car"), tint: s.savedGrams > 0 ? .live : nil)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("statsTotals")
    }

    private func figure(_ value: String, _ unit: String?, _ label: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: value).font(.title2.weight(.bold).monospacedDigit())
                if let unit { Text(verbatim: unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
            .foregroundStyle(tint ?? Color.ink)
            .lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "3,180", "12.4" (one decimal under 100).
    static func number(_ v: Double) -> String {
        v < 100 && v.rounded() != v ? v.formatted(.number.precision(.fractionLength(1))) : Int(v.rounded()).formatted()
    }

    private func barChart(_ s: TravelStats.Summary) -> some View {
        // Categorical x (one string per bar, in order): numeric x with .ratio widths drew no bars.
        let keys = s.bars.map { String($0.index) }
        let ticks = Set(axisValues(s.bars).map(String.init))
        return Chart(s.bars) { bar in
            BarMark(x: .value("Period", String(bar.index)), y: .value("Trips", bar.trips), width: .ratio(0.7))
                .foregroundStyle(bar.isCurrent ? Color.ink : Color.ink.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
        .chartXScale(domain: keys)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: keys.filter { ticks.contains($0) }) { value in
                AxisValueLabel { if let k = value.as(String.self), let i = Int(k) { Text(verbatim: label(i)) } }.font(.caption2)
            }
        }
        .frame(height: 110)
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Trips over time"))
    }

    private func label(_ index: Int) -> String {
        switch period {
        case .year: return Calendar.current.shortMonthSymbols[max(0, min(11, index - 1))]
        case .month, .all: return String(index)
        }
    }

    private func axisValues(_ bars: [TravelStats.Bar]) -> [Int] {
        switch period {
        case .year: return [1, 4, 7, 10]
        case .month: return [1, 8, 15, 22, 29].filter { $0 <= bars.count }
        case .all: return bars.map(\.index)
        }
    }

    // MARK: Punctuality

    private func punctualitySection(_ p: TravelStats.Punctuality) -> some View {
        let parts: [(String, Int, Color)] = [(L10n.t("On time"), p.onTime, .live),
                                            (L10n.t("1–10 min late"), p.slightlyLate, .delay),
                                            (L10n.t("Over 10 min late"), p.late, .danger)]
        return Section {
            HStack(spacing: 20) {
                PunctualityRing(punctuality: p)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(parts, id: \.0) { part in
                        HStack(spacing: 8) {
                            Circle().fill(part.2).frame(width: 9, height: 9)
                            Text(part.0).font(.subheadline)
                            Spacer(minLength: 4)
                            Text(verbatim: String(part.1)).font(.subheadline.monospacedDigit())
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("statsPunctuality")
        } header: {
            Text("Punctuality")
        } footer: {
            Text("Arrivals at your destination with live times. Under 1 min late counts as on time.")
        }
    }

    // MARK: Modes

    private func modesSection(_ modes: [TravelStats.ModeShare]) -> some View {
        let total = max(1, modes.reduce(0) { $0 + $1.meters })
        return Section {
            ModeShareBar(modes: modes)
                .padding(.vertical, 4)
            ForEach(Array(modes.enumerated()), id: \.element.group) { i, m in
                HStack(spacing: 10) {
                    Circle().fill(Color.ink.opacity(ModeShareBar.shade(i))).frame(width: 9, height: 9)
                    Label(m.group.title, systemImage: m.group.symbol).font(.subheadline)
                    Spacer()
                    Text(verbatim: "\(Self.number(m.meters / 1000)) km").font(.subheadline.monospacedDigit())
                    Text(verbatim: (m.meters / total).formatted(.percent.precision(.fractionLength(0))))
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(minWidth: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("By mode")
        }
    }

    // MARK: Lines

    private func linesSection(_ lines: [TravelStats.LineCount]) -> some View {
        Section {
            ForEach(lines) { line in
                HStack(spacing: 10) {
                    LineBadge(line.ride, compact: true)
                    Text(line.rides == 1 ? L10n.t("1 ride") : L10n.f("%lld rides", line.rides))
                        .font(.subheadline)
                    Spacer()
                    if let p = line.punctuality {
                        Text(L10n.f("%@ on time", p.formatted(.percent.precision(.fractionLength(0)))))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(p >= 0.9 ? Color.live : Color.delay)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Your lines")
        }
    }

    // MARK: When

    private func heatSection(_ s: TravelStats.Summary) -> some View {
        Section {
            TravelHeatGrid(heat: s.heat)
                .padding(.vertical, 4)
        } header: {
            Text("When you travel")
        }
    }

    /// Monday first, short names in the user's language.
    static func weekdays(calendar: Calendar = .current) -> [String] {
        let s = calendar.shortWeekdaySymbols   // Sunday first
        return Array(s[1...]) + [s[0]]
    }

    // MARK: Countries

    private func countriesSection(_ countries: [TravelStats.CountryCount]) -> some View {
        Section {
            ForEach(countries.prefix(8)) { c in
                HStack {
                    Text(verbatim: "\(TravelStats.flag(c.code))  \(Locale.current.localizedString(forRegionCode: c.code) ?? c.code.uppercased())")
                        .font(.subheadline)
                    Spacer()
                    Text(c.trips == 1 ? L10n.t("1 trip") : L10n.f("%lld trips", c.trips))
                        .font(.subheadline.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Countries")
        }
    }
}

/// The weekday × time-of-day grid of "Your statistics" (Monday first; 6–9, 9–16, 16–19, evening), a cell
/// darker the more trips started then. A plain grid: Swift Charts' RectangleMark with two categorical
/// axes drew thin bars under the labels.
struct TravelHeatGrid: View {
    let heat: [[Int]]
    var cellHeight: CGFloat = 22

    var body: some View {
        let days = TravelStatsSections.weekdays()
        let parts = [L10n.t("6–9"), L10n.t("9–16"), L10n.t("16–19"), L10n.t("Evening")]
        let top = max(1, heat.flatMap { $0 }.max() ?? 0)
        Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(days.indices, id: \.self) { d in
                    Text(verbatim: days[d]).font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(parts.indices, id: \.self) { p in
                GridRow {
                    Text(verbatim: parts[p]).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                    ForEach(days.indices, id: \.self) { d in
                        let n = heat[p][d]
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(n == 0 ? Color.inkFill : Color.ink.opacity(0.15 + 0.85 * Double(n) / Double(top)))
                            .frame(height: cellHeight)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("When you travel"))
    }
}

/// One bar split by mode, each share as wide as its distance, in shades of ink.
struct ModeShareBar: View {
    let modes: [TravelStats.ModeShare]
    var height: CGFloat = 14

    static func shade(_ i: Int) -> Double {
        let shades: [Double] = [1, 0.7, 0.5, 0.35, 0.22, 0.14, 0.08]
        return shades[min(i, shades.count - 1)]
    }

    var body: some View {
        let total = max(1, modes.reduce(0) { $0 + $1.meters })
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(modes.enumerated()), id: \.element.group) { i, m in
                    Rectangle().fill(Color.ink.opacity(Self.shade(i)))
                        .frame(width: max(2, (geo.size.width - CGFloat(modes.count - 1) * 2) * m.meters / total))
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// The on-time ring: green on time, orange 1–10 min late, red more, the on-time share in the middle.
struct PunctualityRing: View {
    let punctuality: TravelStats.Punctuality
    var size: CGFloat = 92
    var font: Font = .headline

    var body: some View {
        let p = punctuality
        let parts: [(String, Int, Color)] = [("onTime", p.onTime, .live), ("slight", p.slightlyLate, .delay), ("late", p.late, .danger)]
        Chart(parts, id: \.0) { part in
            SectorMark(angle: .value("Arrivals", part.1), innerRadius: .ratio(0.72), angularInset: 1.5)
                .foregroundStyle(part.2)
        }
        .chartLegend(.hidden)
        .frame(width: size, height: size)
        .overlay {
            Text(verbatim: (p.share ?? 0).formatted(.percent.precision(.fractionLength(0))))
                .font(font.monospacedDigit())
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Charts
import SwiftUI

/// "Your year in review" (Dec 2026): the year of "Your statistics" as a story, one fact per page, with
/// the same frame as "What's new" (`StoryHeader`, `StoryFooter`). The last page is a picture of the year
/// to share. Everything comes from the travel log on the device; the picture leaves it only when shared.
struct YearReviewView: View {
    let review: YearReview
    let onClose: () -> Void

    @State private var page = 0
    @State private var picture: Image?
    @Environment(\.displayScale) private var displayScale

    private var pages: [YearReview.Page] { review.pages }
    private var s: TravelStats.Summary { review.summary }
    private var year: String { String(review.year) }

    var body: some View {
        VStack(spacing: 0) {
            StoryHeader(title: L10n.f("Your %@ in review", year), page: page, count: pages.count, onClose: onClose)
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                    ScrollView {
                        content(item, active: index == page)
                            .padding(.horizontal, 24)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                            .frame(maxWidth: 560, alignment: .leading)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.25), value: page)
            StoryFooter(page: $page, count: pages.count,
                        next: page == 0 ? L10n.t("Let's go") : (page == pages.count - 1 ? L10n.t("Done") : L10n.t("Next")),
                        onDone: onClose) {
                if pages[page] == .share, let picture {
                    ShareLink(item: picture, preview: SharePreview(L10n.f("My %@", year), image: picture)) {
                        Label(L10n.t("Share"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("yearReviewShare")
                }
            }
        }
        .background(Color.ground.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("yearReview")
        .task { render() }
    }

    /// The picture to share, always light so it looks the same wherever it is posted.
    @MainActor private func render() {
        let renderer = ImageRenderer(content: YearReviewPicture(review: review).environment(\.colorScheme, .light))
        renderer.scale = max(3, displayScale)
        if let ui = renderer.uiImage { picture = Image(uiImage: ui) }
    }

    // MARK: Pages

    @ViewBuilder
    private func content(_ item: YearReview.Page, active: Bool) -> some View {
        switch item {
        case .intro: intro(active)
        case .distance: distance(active)
        case .time: time(active)
        case .months: months(active)
        case .lines: lines(active)
        case .modes: modes(active)
        case .when: when
        case .countries: countries(active)
        case .punctuality: punctuality(active)
        case .co2: co2(active)
        case .share: share
        }
    }

    private func storyPage<Visual: View>(_ chip: String, highlighted: Bool = false, id: YearReview.Page,
                                    @ViewBuilder _ visual: () -> Visual) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            StoryChip(text: chip, highlighted: highlighted)
            visual()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("yearReview-\(id.rawValue)")
    }

    private func headline(_ value: Double, active: Bool, tint: Color = .ink, _ format: @escaping (Double) -> String) -> some View {
        RollingFigure(value: value, active: active, format: format)
            .font(.system(size: 60, weight: .heavy))
            .foregroundStyle(tint)
            .lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
    }

    private func lead(_ text: String) -> some View {
        Text(verbatim: text).font(.title3).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.top, 6)
    }

    private static func km(_ meters: Double) -> String { "\(TravelStatsSections.number(meters / 1000)) km" }
    private static func percent(_ v: Double) -> String { v.formatted(.percent.precision(.fractionLength(0))) }

    private func intro(_ active: Bool) -> some View {
        storyPage(L10n.t("Year in review"), highlighted: true, id: .intro) {
            Text(L10n.f("Your %@", year))
                .font(.system(size: 54, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                StoryStat(value: s.trips.formatted(), label: s.trips == 1 ? L10n.t("Trip") : L10n.t("Trips"))
                StoryStat(value: TravelStatsSections.number(s.meters / 1000), label: L10n.t("Kilometres"))
                StoryStat(value: review.daysWithTrips.formatted(), label: L10n.t("Days with a trip"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        }
    }

    private func distance(_ active: Bool) -> some View {
        let share = review.earthShare
        return storyPage(L10n.t("Distance"), id: .distance) {
            headline(s.meters, active: active) { Self.km($0) }
            lead(share >= 1
                 ? L10n.f("%@ times around the Earth", share.formatted(.number.precision(.fractionLength(1))))
                 : L10n.f("%@ of the way around the Earth", Self.percent(max(0.01, share))))
            card {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Color.inkFill, lineWidth: 10)
                        Circle().trim(from: 0, to: active ? min(1, max(0.02, share)) : 0)
                            .stroke(Color.ink, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 1.1), value: active)
                        Image(systemName: "globe.europe.africa.fill").font(.system(size: 30)).foregroundStyle(Color.ink)
                    }
                    .frame(width: 84, height: 84)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Longest trip").font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: Self.km(review.longestMeters)).font(.title2.weight(.bold).monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func time(_ active: Bool) -> some View {
        storyPage(L10n.t("On board"), id: .time) {
            headline(s.rideSeconds / 3600, active: active) { "\(TravelStatsSections.number($0)) h" }
            lead(review.daysWithTrips == 1 ? L10n.t("on 1 day") : L10n.f("on %lld days", review.daysWithTrips))
            card {
                YearDaysGrid(days: review.days, firstWeekday: review.firstWeekday)
            }
        }
    }

    private func months(_ active: Bool) -> some View {
        let busiest = review.busiestMonth
        let names = Calendar.current.standaloneMonthSymbols
        let short = Calendar.current.veryShortStandaloneMonthSymbols
        return storyPage(L10n.t("Busiest month"), id: .months) {
            Text(verbatim: busiest.map { names[max(0, min(11, $0.index - 1))] } ?? "–")
                .font(.system(size: 54, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            if let busiest { lead(L10n.f("%lld trips", busiest.trips)) }
            card {
                Chart(s.bars) { bar in
                    BarMark(x: .value("Month", String(bar.index)), y: .value("Trips", active ? bar.trips : 0), width: .ratio(0.7))
                        .foregroundStyle(bar.index == busiest?.index ? Color.ink : Color.ink.opacity(0.3))
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                }
                .chartXScale(domain: s.bars.map { String($0.index) })
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: s.bars.map { String($0.index) }) { value in
                        AxisValueLabel {
                            if let k = value.as(String.self), let i = Int(k) { Text(verbatim: short[max(0, min(11, i - 1))]) }
                        }
                        .font(.caption2)
                    }
                }
                .frame(height: 150)
                .animation(.snappy(duration: 0.7), value: active)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Trips over time"))
            }
        }
    }

    private func lines(_ active: Bool) -> some View {
        let top = s.lines.first
        return storyPage(L10n.t("Line of the year"), highlighted: true, id: .lines) {
            if let top {
                LineBadge(top.ride)
                    .scaleEffect(2, anchor: .leading)
                    .frame(height: 56, alignment: .leading)
                    .padding(.vertical, 6)
                headline(Double(top.rides), active: active) { $0.rounded() == 1 ? L10n.t("1 ride") : L10n.f("%lld rides", Int($0.rounded())) }
            }
            if s.lines.count > 1 {
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(s.lines.dropFirst().prefix(4))) { line in
                            HStack(spacing: 10) {
                                LineBadge(line.ride, compact: true)
                                Spacer()
                                Text(line.rides == 1 ? L10n.t("1 ride") : L10n.f("%lld rides", line.rides))
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    private func modes(_ active: Bool) -> some View {
        storyPage(L10n.t("By mode"), id: .modes) {
            if let top = review.topMode {
                Label(top.mode.group.title, systemImage: top.mode.group.symbol)
                    .font(.system(size: 48, weight: .heavy))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
                lead(L10n.f("%@ of your kilometres", Self.percent(top.share)))
            }
            card {
                VStack(alignment: .leading, spacing: 12) {
                    ModeShareBar(modes: s.modes, height: 18)
                    ForEach(Array(s.modes.enumerated()), id: \.element.group) { i, m in
                        HStack(spacing: 10) {
                            Circle().fill(Color.ink.opacity(ModeShareBar.shade(i))).frame(width: 9, height: 9)
                            Label(m.group.title, systemImage: m.group.symbol).font(.subheadline)
                            Spacer()
                            Text(verbatim: Self.km(m.meters)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var when: some View {
        let weekdays = Calendar.current.standaloneWeekdaySymbols   // Sunday first
        let day = weekdays[(review.favouriteWeekday + 1) % 7]
        let parts = ["Mostly in the morning rush", "Mostly during the day", "Mostly in the evening rush", "Mostly in the evening and at night"]
        return storyPage(L10n.t("When you travel"), id: .when) {
            Text(verbatim: day)
                .font(.system(size: 54, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            lead(L10n.t(parts[review.favouritePart]))
            card { TravelHeatGrid(heat: s.heat, cellHeight: 30) }
        }
    }

    private func countries(_ active: Bool) -> some View {
        storyPage(L10n.t("Countries"), id: .countries) {
            headline(Double(s.countries.count), active: active) {
                $0.rounded() == 1 ? L10n.t("1 country") : L10n.f("%lld countries", Int($0.rounded()))
            }
            Text(verbatim: s.countries.prefix(12).map { TravelStats.flag($0.code) }.joined(separator: " "))
                .font(.system(size: 40))
                .accessibilityHidden(true)
            card {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(s.countries.prefix(6)) { c in
                        HStack {
                            Text(verbatim: Locale.current.localizedString(forRegionCode: c.code) ?? c.code.uppercased())
                                .font(.subheadline)
                            Spacer()
                            Text(c.trips == 1 ? L10n.t("1 trip") : L10n.f("%lld trips", c.trips))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func punctuality(_ active: Bool) -> some View {
        let p = s.punctuality
        return storyPage(L10n.t("Punctuality"), id: .punctuality) {
            headline(p.share ?? 0, active: active, tint: (p.share ?? 0) >= 0.9 ? .live : .ink) { Self.percent($0) }
            lead(L10n.t("of your arrivals on time"))
            card {
                HStack(spacing: 20) {
                    PunctualityRing(punctuality: p, size: 110, font: .title3.weight(.bold))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Lost to delays").font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: Duration.seconds(s.lostSeconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                            .font(.title2.weight(.bold).monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func co2(_ active: Bool) -> some View {
        storyPage(L10n.t("CO₂"), id: .co2) {
            headline(s.savedGrams / 1000, active: active, tint: .live) { "\(TravelStatsSections.number($0)) kg" }
            lead(L10n.t("CO₂ saved against the car"))
            card {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.live)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityHidden(true)
            }
        }
    }

    private var share: some View {
        storyPage(L10n.t("Share"), highlighted: true, id: .share) {
            YearReviewPicture(review: review)
                .environment(\.colorScheme, .light)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
                .scaleEffect(0.82, anchor: .top)
                .frame(height: YearReviewPicture.size.height * 0.82, alignment: .top)
                .frame(maxWidth: .infinity)
        }
    }
}

/// A number that rolls up from zero when its page comes on screen (Reduce Motion: shown at once).
private struct RollingFigure: View {
    let value: Double
    let active: Bool
    let format: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        Text(verbatim: format(shown))
            .monospacedDigit()
            .contentTransition(.numericText(value: shown))
            .accessibilityLabel(Text(verbatim: format(value)))
            .task(id: active) {
                guard active, shown != value else { return }
                if reduceMotion { shown = value; return }
                withAnimation(.snappy(duration: 0.9)) { shown = value }
            }
    }
}

/// Every day of the year as a small square, a week per column (Monday on top), darker with more trips. Two
/// rows of half a year each, so the squares stay big enough to see on a phone.
struct YearDaysGrid: View {
    let days: [Int]
    let firstWeekday: Int

    var body: some View {
        let columns = (firstWeekday + days.count + 6) / 7
        let half = (columns + 1) / 2
        let top = Double(max(1, days.max() ?? 1))
        Canvas { context, size in
            let gap: CGFloat = 2
            let cell = (size.width - gap * CGFloat(half - 1)) / CGFloat(half)
            for (i, n) in days.enumerated() {
                let k = i + firstWeekday
                let column = k / 7
                let x = CGFloat(column % half) * (cell + gap)
                let y = CGFloat(k % 7 + (column < half ? 0 : 8)) * (cell + gap)
                let fill = n == 0 ? Color.inkFill : Color.ink.opacity(0.35 + 0.65 * Double(n) / top)
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: cell, height: cell), cornerRadius: cell * 0.25), with: .color(fill))
            }
        }
        .aspectRatio(CGFloat(half) / 15, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The picture of the year to share: a story-sized card in the logo's colours, the big figures, the line
/// of the year and publit.eu.
struct YearReviewPicture: View {
    static let size = CGSize(width: 360, height: 640)
    let review: YearReview

    private static let ink = Color(red: 0.067, green: 0.067, blue: 0.067)
    private static let yellow = Color(red: 1, green: 0.773, blue: 0.192)
    private static let green = Color(red: 0.19, green: 0.82, blue: 0.35)

    var body: some View {
        let s = review.summary
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                mark.frame(width: 34, height: 34)
                Text(verbatim: "Publit").font(.headline.weight(.bold))
            }
            Spacer(minLength: 24)
            Text(L10n.f("My %@", String(review.year)))
                .font(.system(size: 58, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("on public transport")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 24)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 18) {
                GridRow {
                    figure(s.trips.formatted(), s.trips == 1 ? L10n.t("Trip") : L10n.t("Trips"))
                    figure(TravelStatsSections.number(s.meters / 1000), L10n.t("Kilometres"))
                }
                GridRow {
                    figure(TravelStatsSections.number(s.rideSeconds / 3600), L10n.t("Hours on board"))
                    figure(review.daysWithTrips.formatted(), L10n.t("Days with a trip"))
                }
                GridRow {
                    figure(s.countries.count.formatted(), s.countries.count == 1 ? L10n.t("Country") : L10n.t("Countries"))
                    figure(TravelStatsSections.number(s.savedGrams / 1000), L10n.t("kg CO₂ saved"), tint: Self.green)
                }
            }
            Spacer(minLength: 24)
            if let top = s.lines.first {
                HStack(spacing: 10) {
                    LineBadge(top.ride)
                    Text("Line of the year").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 20)
            }
            HStack(spacing: 6) {
                Circle().fill(Self.yellow).frame(width: 7, height: 7)
                Text(verbatim: "publit.eu").font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Self.ink)
    }

    private func figure(_ value: String, _ label: String, tint: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.system(size: 30, weight: .heavy)).monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: label).font(.footnote).foregroundStyle(.white.opacity(0.6))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The app icon: the white "p" on ink with its yellow stop.
    private var mark: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 1024
            ZStack {
                PublitMarkLine()
                    .stroke(.white, style: StrokeStyle(lineWidth: 96 * s, lineCap: .round, lineJoin: .round))
                Circle().fill(Self.yellow)
                    .frame(width: 116 * s, height: 116 * s)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2 + (402 - 512) * s)
            }
        }
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

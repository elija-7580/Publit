// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

#if canImport(CarPlay)
import ActivityKit
import CarPlay
import UIKit

/// Publit in CarPlay (driving task entitlement): for people who drive to a station or a park and ride.
///
/// One start list, read only: the trip under way (from its Live Activity), saved stops and stations near
/// the car. A tap opens the next departures of a stop, or the trip card. Two templates deep at most, as
/// Apple allows driving task apps up to iOS 26.3. Nothing to type, no map, nothing to buy.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interface: CPInterfaceController?
    private var root: CPListTemplate?
    private var timer: Timer?
    /// The pushed template and what it shows, refreshed with the start list.
    private var pushed: (template: CPTemplate, refresh: @MainActor () async -> Void)?
    private var loading = false

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        let list = CPListTemplate(title: "Publit", sections: [])
        list.emptyViewTitleVariants = [L10n.t("Loading…")]
        root = list
        interfaceController.setRootTemplate(list, animated: false, completion: nil)
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: CarPlayBoard.refreshSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        timer?.invalidate()
        timer = nil
        pushed = nil
        root = nil
        interface = nil
    }

    // MARK: Start list

    private func refresh() async {
        guard !loading, let root else { return }
        loading = true
        defer { loading = false }
        var sections: [CPListSection] = []
        if let trip = Self.liveTrip() {
            let row = CarPlayBoard.tripRow(trip)
            let item = CPListItem(text: row.text, detailText: row.detail.isEmpty ? nil : row.detail,
                                  image: UIImage(systemName: Self.symbol(trip.stepMode)))
            item.handler = { [weak self] _, done in
                self?.showTrip()
                done()
            }
            sections.append(CPListSection(items: [item], header: L10n.t("Live trip"), sectionIndexTitle: nil))
        }
        let here = await OneShotLocator.locate(timeout: 5)
        let saved = CarPlayBoard.savedStops(FavoritesStore().stops, near: here)
        if !saved.isEmpty {
            let items = saved.map { p -> CPListItem in
                let distance = here.map { Formatting.distance(meters: LatLon(lat: p.lat, lon: p.lon).distance(to: $0)) }
                return stopItem(id: p.stopId ?? p.id, name: p.name, detail: distance, symbol: "star.fill")
            }
            sections.append(CPListSection(items: items, header: L10n.t("Saved"), sectionIndexTitle: nil))
        }
        if let here {
            let nearby = (try? await NearbyBoard.load(at: here, favorites: [], limit: CarPlayBoard.maxNearby, byStation: true)) ?? []
            let items = nearby.filter { n in !saved.contains { $0.stopId == n.id } }.map { stop -> CPListItem in
                let first = stop.departures.first.map { $0.lineName + " · " + Formatting.time($0.time, tz: $0.tz) }
                let distance = stop.distance.map(Formatting.distance(meters:))
                let detail = [distance, first].compactMap { $0 }.joined(separator: " · ")
                return stopItem(id: stop.id, name: stop.name, detail: detail.isEmpty ? nil : detail, symbol: "tram.fill")
            }
            if !items.isEmpty { sections.append(CPListSection(items: items, header: L10n.t("Nearby"), sectionIndexTitle: nil)) }
        } else if saved.isEmpty {
            let off = CPListItem(text: L10n.t("Location is off"), detailText: L10n.t("Saved stops and stations near you appear here."))
            sections.append(CPListSection(items: [off]))
        }
        root.emptyViewTitleVariants = [L10n.t("Saved stops and stations near you appear here.")]
        root.updateSections(Self.capped(sections))
        // A pushed list or card the driver went back from is no longer refreshed.
        if let p = pushed, interface?.topTemplate !== p.template { pushed = nil }
        if let p = pushed { await p.refresh() }
    }

    private func stopItem(id: String, name: String, detail: String?, symbol: String) -> CPListItem {
        let item = CPListItem(text: name, detailText: detail, image: UIImage(systemName: symbol))
        item.accessoryType = .disclosureIndicator
        item.handler = { [weak self] _, done in
            self?.showDepartures(stopId: id, name: name)
            done()
        }
        return item
    }

    /// At most `CarPlayBoard.maxItems` rows over all sections; the car may limit lists further.
    private static func capped(_ sections: [CPListSection]) -> [CPListSection] {
        var left = min(CarPlayBoard.maxItems, CPListTemplate.maximumItemCount)
        return sections.compactMap { s in
            guard left > 0 else { return nil }
            let items = Array(s.items.prefix(left))
            left -= items.count
            return CPListSection(items: items, header: s.header, sectionIndexTitle: nil)
        }
    }

    // MARK: Departures of a stop

    private func showDepartures(stopId: String, name: String) {
        guard let interface, interface.templates.count < 2 else { return }
        let list = CPListTemplate(title: name, sections: [])
        list.emptyViewTitleVariants = [L10n.t("Loading…")]
        let load: @MainActor () async -> Void = { [weak list] in
            guard let list else { return }
            do {
                let res = try await TransitousClient.shared.departures(stopId: stopId, count: 24, radius: 150)
                let rows = CarPlayBoard.rows(res.stopTimes, limit: CPListTemplate.maximumItemCount)
                let items = rows.map { st in
                    CPListItem(text: CarPlayBoard.title(st), detailText: CarPlayBoard.detail(st), image: Self.badge(st))
                }
                list.emptyViewTitleVariants = [L10n.t("No departures soon")]
                list.updateSections([CPListSection(items: items)])
            } catch {
                list.emptyViewTitleVariants = [L10n.t("Could not load departures. Check your iPhone's connection.")]
                list.updateSections([])
            }
        }
        pushed = (list, load)
        interface.pushTemplate(list, animated: true, completion: nil)
        Task { await load() }
    }

    // MARK: Trip under way

    /// The trip the app keeps on the lock screen: its newest state, if one is running.
    static func liveTrip() -> TripActivityAttributes.ContentState? {
        Activity<TripActivityAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .min { $0.content.state.arrival < $1.content.state.arrival }
            .map { $0.content.state }
    }

    private func showTrip() {
        guard let interface, interface.templates.count < 2, let state = Self.liveTrip() else { return }
        let card = CPInformationTemplate(title: state.headline, layout: .twoColumn,
                                         items: Self.items(state), actions: [])
        let load: @MainActor () async -> Void = { [weak card] in
            guard let card, let s = Self.liveTrip() else { return }
            card.title = s.headline
            card.items = Self.items(s)
        }
        pushed = (card, load)
        interface.pushTemplate(card, animated: true, completion: nil)
    }

    private static func items(_ s: TripActivityAttributes.ContentState) -> [CPInformationItem] {
        CarPlayBoard.facts(s).map { CPInformationItem(title: $0.title, detail: $0.value) }
    }

    private static func symbol(_ mode: String?) -> String {
        switch mode {
        case "WALK": "figure.walk"
        case "BUS", "COACH": "bus.fill"
        case "TRAM", "CABLE_CAR": "tram.fill"
        case "SUBWAY", "METRO": "tram.fill.tunnel"
        case "FERRY": "ferry.fill"
        default: "train.side.front.car"
        }
    }

    /// The line badge in its colours, as in the app.
    private static func badge(_ st: StopTime) -> UIImage {
        let colors = st.lineColors
        let bg = UIColor(rgb: LineColors.RGB(hex: colors.background)) ?? .systemGray
        let fg = UIColor(rgb: LineColors.RGB(hex: colors.text)) ?? .white
        let size = CPListItem.maximumImageSize
        let text = String(st.lineName.prefix(5)) as NSString
        let font = UIFont.systemFont(ofSize: size.height * (text.length > 3 ? 0.30 : 0.40), weight: .bold)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: size.height * 0.2)
            bg.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: rect.height * 0.25).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
            let t = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: rect.midX - t.width / 2, y: rect.midY - t.height / 2), withAttributes: attrs)
        }
    }
}

private extension UIColor {
    convenience init?(rgb: LineColors.RGB?) {
        guard let rgb else { return nil }
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}
#endif

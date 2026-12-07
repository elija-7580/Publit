// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CoreLocation
import SwiftUI
import UIKit
import WebKit

/// The map page (TransitGraphAPI's `/map/public.html`) in a web view, opened with the app session the app earned
/// (`app/session/web?ticket=…&next=…`). It replaces the native map screens. The page is the same one the Android
/// and MAUI apps show (GetThere CLAUDE.md, "The client-side app-session exception").
struct OurMapView: View {
    var plan: OurMapPlan? = nil
    var flaggedStopIDs: [String] = []
    /// A saved trip for "See on map": the URL fragment `#gttrip=<base64url JSON>`, built by the caller. Nil otherwise.
    var savedTripFragment: String? = nil
    var onJourney: (String) -> Void = { _ in }
    var onStopStar: (OurMapStopStar) -> Void = { _ in }
    var onReport: (OurMapStationReport) -> Void = { _ in }
    var onCompare: () -> Void = {}

    @State private var controller = OurMapController()
    @Environment(\.scenePhase) private var scenePhase

    private var request: OurMapRequest {
        OurMapRequest(plan: plan, flaggedStopIDs: flaggedStopIDs, savedTripFragment: savedTripFragment)
    }

    var body: some View {
        ZStack {
            OurMapWebView(controller: controller)
            switch controller.phase {
            case .loading:
                ProgressView()
            case .failed(let message):
                OurMapErrorView(message: message) { controller.retry() }
            case .idle, .ready:
                EmptyView()
            }
        }
        .task(id: request) {
            controller.onJourney = onJourney
            controller.onStopStar = onStopStar
            controller.onReport = onReport
            controller.onCompare = onCompare
            controller.load(request)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { controller.sceneBecameActive() }
        }
        .alert(L10n.t("No offline schedule in this app"), isPresented: alertBinding(.offlineSchedule)) {
            Button(L10n.t("OK"), role: .cancel) {}
        }
        .alert(L10n.t("Location is off"), isPresented: alertBinding(.locationOff)) {
            Button(L10n.t("Open Settings")) { controller.openSettings() }
            Button(L10n.t("Not now"), role: .cancel) {}
        } message: {
            Text(L10n.t("Turn on location for Publit in Settings to see the map around you."))
        }
    }

    private func alertBinding(_ alert: OurMapController.Alert) -> Binding<Bool> {
        Binding(
            get: { controller.alert == alert },
            set: { shown in if !shown, controller.alert == alert { controller.alert = nil } })
    }
}

/// The map page full screen, closed with Done: what the Nearby "Station map" cover shows.
/// "More details" on a planned route opens its tickets and prices (`SherlaneTripPricesView`, the server's `fares/price`).
struct OurMapScreen: View {
    /// "Show alternatives" passes the planner prefill; "See on map" passes the saved trip's fragment. Both are nil by default.
    var plan: OurMapPlan? = nil
    var savedTripFragment: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var pricedTrip: SherlanePricedTrip?
    @State private var reportDraft: SherlaneReportDraft?

    var body: some View {
        NavigationStack {
            OurMapView(
                plan: plan,
                savedTripFragment: savedTripFragment,
                onJourney: { json in
                    guard let legs = try? SherlaneHandoff.legs(fromJSON: json), !legs.isEmpty else { return }
                    pricedTrip = SherlanePricedTrip(legs: legs)
                },
                onStopStar: { star in
                    // Signed in: the favourite goes to the account. Signed out: nothing is kept (the star handoff has no
                    // coordinates, which the device's own favourites need).
                    Task { @MainActor in
                        guard SherlaneAuth.shared.isSignedIn, let onestop = star.onestop, let raw = star.id,
                              let stationId = Int(raw) else { return }
                        let kind = star.kind == "dock" ? SherlaneFavouriteStops.dockKind : SherlaneFavouriteStops.stopKind
                        try? await SherlaneFavouriteStops.add(SherlaneCreateFavouriteStop(
                            stationOnestopId: onestop, stationId: stationId, name: star.name ?? onestop, kind: kind))
                    }
                },
                onReport: { report in
                    reportDraft = SherlaneReportDraft(stationName: report.name)
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .sheet(item: $pricedTrip) { trip in
            NavigationStack { SherlaneTripPricesView(legs: trip.legs) }
        }
        .sheet(item: $reportDraft) { draft in
            NavigationStack { SherlaneFeedbackSheet(stationName: draft.stationName) }
        }
    }
}

/// The web view itself. The controller owns it, so its loads and its page survive a SwiftUI rebuild.
private struct OurMapWebView: UIViewRepresentable {
    let controller: OurMapController

    func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}

/// "Couldn't open the map", with Try again. No substitute page is shown in its place.
private struct OurMapErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
            Button(L10n.t("Try again"), action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}

/// The map's own planner prefill: from and to, with their labels. Coordinates are checked before they go in the URL.
struct OurMapPlan: Equatable {
    var fromLat: Double
    var fromLon: Double
    var fromLabel: String
    var toLat: Double
    var toLon: Double
    var toLabel: String
    /// The first leg's start on its origin's wall clock, `yyyy-MM-ddTHH:mm` (offsetless). Nil to plan from now.
    var departAtLocal: String? = nil
    /// The planner trip ids of the route's transit legs, in order. Nil when any is missing.
    var pickTripIDs: [String]? = nil

    var isValid: Bool {
        [fromLat, toLat].allSatisfy { $0.isFinite && (-90...90).contains($0) }
            && [fromLon, toLon].allSatisfy { $0.isFinite && (-180...180).contains($0) }
    }
}

/// Everything that decides which page the web view loads. A change to it loads the page again (`.task(id:)`).
struct OurMapRequest: Equatable {
    var plan: OurMapPlan?
    var flaggedStopIDs: [String]
    var savedTripFragment: String?
}

/// Builds the map's URLs the way the MAUI app did (`ApiEndpoints.MapPageUrlForBase`, `WebSessionUrl`, `WithPlan`).
enum OurMapURL {
    /// RFC 3986 unreserved characters: what .NET's `Uri.EscapeDataString` leaves alone.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    /// `/map/public.html?…`, the page and its query. `host=app` says the app is hosting it, `askloc=1` and `prices=1`
    /// say this build handles those handoffs. Nothing else is sent to the page.
    static func pagePath(lang: String, flaggedStopIDs: [String], filters: String?, plan: OurMapPlan?) -> String {
        var parts = ["lang=\(escape(lang))", "host=app", "askloc=1", "prices=1"]
        let ids = flaggedStopIDs.filter { !$0.isEmpty }
        if !ids.isEmpty {
            parts.append("flagged=\(escape(ids.joined(separator: ",")))")
        }
        if let filters, !filters.isEmpty {
            parts.append("filters=\(escape(filters))")
        }
        if let plan, plan.isValid {
            parts += planParts(plan)
        }
        return "/map/public.html?" + parts.joined(separator: "&")
    }

    /// `app/session/web?ticket=…&next=<page>`, plus the saved trip's fragment after it (a browser keeps a fragment
    /// through the redirect). Nil when the base is not https, or the ticket is empty.
    static func webSession(base: URL, ticket: String, pagePath: String, fragment: String?) -> URL? {
        guard !ticket.isEmpty, base.scheme?.lowercased() == "https", let host = base.host else { return nil }
        let port = base.port.map { ":\($0)" } ?? ""
        var text = "https://\(host)\(port)/app/session/web?ticket=\(escape(ticket))&next=\(escape(pagePath))"
        if let fragment, fragment.hasPrefix("#gttrip=") {
            text += fragment
        }
        return URL(string: text)
    }

    private static func planParts(_ plan: OurMapPlan) -> [String] {
        var parts = [
            "planfrom=\(coordinate(plan.fromLat, plan.fromLon))",
            "planfromlabel=\(escape(plan.fromLabel))",
            "planto=\(coordinate(plan.toLat, plan.toLon))",
            "plantolabel=\(escape(plan.toLabel))",
        ]
        if let departAt = plan.departAtLocal,
           departAt.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$", options: .regularExpression) != nil {
            parts.append("planat=\(departAt)")
        }
        if let pick = pickValue(plan.pickTripIDs) {
            parts.append("planpick=\(pick)")
        }
        return parts
    }

    private static func coordinate(_ lat: Double, _ lon: Double) -> String {
        String(format: "%.6f,%.6f", lat, lon)
    }

    /// The trip ids escaped and comma-joined, or nil to leave the parameter out: none, any empty or with a comma,
    /// more than 12, or longer than 1500 characters. The page then says so.
    private static func pickValue(_ ids: [String]?) -> String? {
        guard let ids, !ids.isEmpty, ids.count <= 12 else { return nil }
        guard ids.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.contains(",") }) else { return nil }
        let joined = ids.map { escape($0) }.joined(separator: ",")
        return joined.count <= 1500 ? joined : nil
    }
}

/// The map's controller: loads the page with a fresh web ticket, handles every handoff, and holds the phase the
/// screen shows. One per map on screen.
@MainActor @Observable
final class OurMapController {
    enum Phase: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    enum Alert: Equatable {
        case offlineSchedule
        case locationOff
    }

    static let loadFailedMessage = "Couldn't open the map. Check your connection and try again."
    static let sessionFailedMessage = "Couldn't verify this app. Try again."

    private(set) var phase: Phase = .idle
    var alert: Alert?
    var onJourney: (String) -> Void = { _ in }
    var onStopStar: (OurMapStopStar) -> Void = { _ in }
    var onReport: (OurMapStationReport) -> Void = { _ in }
    var onCompare: () -> Void = {}

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored let parser: OurMapHandoffParser
    @ObservationIgnored private let base: URL
    @ObservationIgnored private let navigation: OurMapNavigation
    @ObservationIgnored private let locationAsk = OurMapLocationAsk()
    @ObservationIgnored private var request: OurMapRequest?
    /// The page's filter snapshot, from the last `filters` handoff. Handed back on the next load.
    @ObservationIgnored private var filters: String?
    @ObservationIgnored private var refreshes = OurMapRefreshGuard()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var waitingForSettings = false

    init(base: URL = AppConfig.mapBaseURL) {
        self.base = base
        self.parser = OurMapHandoffParser(trustedOrigin: base)
        let navigation = OurMapNavigation()
        self.navigation = navigation
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = navigation
        webView.allowsBackForwardNavigationGestures = false
        self.webView = webView
        navigation.owner = self
    }

    func load(_ request: OurMapRequest) {
        self.request = request
        start()
    }

    func retry() {
        refreshes.reset()
        start()
    }

    /// Asks for a web ticket and loads the page with it. Each load uses a new ticket, as the MAUI app did.
    private func start() {
        guard let request else { return }
        generation += 1
        let current = generation
        phase = .loading
        let page = OurMapURL.pagePath(
            lang: Self.language, flaggedStopIDs: request.flaggedStopIDs, filters: filters, plan: request.plan)
        let fragment = request.savedTripFragment
        Task { [weak self] in
            do {
                let ticket = try await AppSession.shared.webTicket()
                guard let self, current == self.generation else { return }
                guard let url = OurMapURL.webSession(base: self.base, ticket: ticket, pagePath: page, fragment: fragment) else {
                    self.phase = .failed(Self.loadFailedMessage)
                    return
                }
                self.webView.load(URLRequest(url: url))
            } catch {
                guard let self, current == self.generation else { return }
                self.phase = .failed(Self.loadFailedMessage)
            }
        }
    }

    /// The page's language, two letters, as the page's own labels read it.
    private static var language: String {
        Locale.current.language.languageCode?.identifier ?? "en"
    }

    /// Routes one navigation: the handoff it is, or a page to show, or one to open outside the map.
    func decide(_ url: URL) -> OurMapNavigationVerdict {
        parser.verdict(for: url)
    }

    func handle(_ handoff: OurMapHandoff) {
        switch handoff {
        case .journey(let legsJSON):
            onJourney(legsJSON)
        case .prices(let priceRequest):
            answerPrices(priceRequest)
        case .stop(let star):
            onStopStar(star)
        case .filters(let state):
            filters = state
        case .compare:
            onCompare()
        case .offlineBoard:
            alert = .offlineSchedule
        case .report(let report):
            onReport(report)
        case .session:
            renewSession()
        case .location:
            askForLocation()
        case .ignored:
            break
        }
    }

    /// The one call that puts anything into the page: the `gtSetPrices` answer, with ids, keys, totals and counts only.
    private func answerPrices(_ priceRequest: OurMapPriceRequest) {
        let signedIn = SherlaneAuth.shared.isSignedIn
        Task { [weak self] in
            let answer = await OurMapPrices.answer(for: priceRequest, signedIn: signedIn)
            guard let script = OurMapPrices.script(for: answer), let self else { return }
            _ = try? await self.webView.evaluateJavaScript(script)
        }
    }

    /// The page's data calls were refused for want of a session. A new session and a reload, at most twice a minute;
    /// after that the error with Retry.
    private func renewSession() {
        guard refreshes.tryBegin(now: Date()) else {
            phase = .failed(Self.sessionFailedMessage)
            return
        }
        Task { [weak self] in
            await AppSession.shared.invalidate()
            self?.start()
        }
    }

    /// The locate button was refused. Asks for location while the system still allows it; otherwise offers Settings.
    private func askForLocation() {
        locationAsk.ask { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .granted: self.start()
            case .refused: self.alert = .locationOff
            }
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        waitingForSettings = true
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    /// Back in the app: when the rider has allowed location in Settings, the map reloads so it can centre on them.
    func sceneBecameActive() {
        guard waitingForSettings else { return }
        locationAsk.ask { [weak self] outcome in
            guard let self, outcome == .granted else { return }
            self.waitingForSettings = false
            self.start()
        }
    }

    fileprivate func didFinishLoading() {
        if phase == .loading { phase = .ready }
    }

    /// A failed load is shown as a failure with Retry. A cancelled one (the web view superseded it) is not.
    fileprivate func loadFailed(_ error: Error?) {
        if let nsError = error as? NSError, nsError.code == NSURLErrorCancelled { return }
        phase = .failed(Self.loadFailedMessage)
    }
}

/// The web view's navigation delegate. It holds its controller weakly: the controller owns the web view and this object.
@MainActor
final class OurMapNavigation: NSObject, WKNavigationDelegate {
    weak var owner: OurMapController?

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url, let owner else {
            decisionHandler(.cancel)
            return
        }
        switch owner.decide(url) {
        case .allow:
            decisionHandler(.allow)
        case .cancel:
            decisionHandler(.cancel)
        case .openInBrowser(let page):
            decisionHandler(.cancel)
            UIApplication.shared.open(page, options: [:], completionHandler: nil)
        case .handOff(let handoff):
            decisionHandler(.cancel)
            owner.handle(handoff)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        owner?.didFinishLoading()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        owner?.loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        owner?.loadFailed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        owner?.loadFailed(nil)
    }
}

/// Asks for location when the page's locate button was refused. Completes once: granted, or refused (Settings is the way back).
@MainActor
final class OurMapLocationAsk: NSObject, CLLocationManagerDelegate {
    enum Outcome: Equatable {
        case granted
        case refused
    }

    private let manager = CLLocationManager()
    private var completion: ((Outcome) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
    }

    func ask(_ completion: @escaping (Outcome) -> Void) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            completion(.granted)
        case .notDetermined:
            self.completion = completion
            manager.requestWhenInUseAuthorization()
        default:
            completion(.refused)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let completion else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            self.completion = nil
            completion(.granted)
        case .denied, .restricted:
            self.completion = nil
            completion(.refused)
        default:
            break
        }
    }
}

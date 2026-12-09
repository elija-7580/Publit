import Foundation
import Observation

/// The place search shared by Plan (From/To), Nearby ("Where to now?"), saved places and the map:
/// stops, addresses and places from the map's search (TransitGraph), in one list ordered by
/// `PlaceSearchRanking`.
@MainActor
@Observable
final class PlaceSearchModel {
    private(set) var hits: [PlaceHit] = []
    private(set) var isSearching = false
    private(set) var errorMessage: String?
    /// Text and scope the current hits belong to: "No matches" only after a real search.
    private(set) var searched: String?
    /// The suggestion being looked up after a tap.
    private(set) var resolving: String?

    @ObservationIgnored private var token = UUID()

    static func key(_ text: String, _ scope: PlaceSearchScope) -> String {
        text.trimmingCharacters(in: .whitespaces) + "|" + scope.rawValue
    }

    func clear() {
        token = UUID()
        hits = []
        errorMessage = nil
        searched = nil
        isSearching = false
    }

    /// Call from `.task(id:)` with the text: a new text cancels the running search.
    func search(_ raw: String, scope: PlaceSearchScope, near location: LatLon?) async {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard text.count >= MapSearch.minLength else { clear(); return }
        let mine = UUID()
        token = mine
        // Short pause while typing: the map's search is asked once.
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled, token == mine else { return }
        isSearching = true
        defer { if token == mine { isSearching = false } }
        let key = Self.key(text, scope)

        // A pasted link from Google Maps, Apple Maps or OpenStreetMap: the place it points to.
        var query = text
        if let link = MapLink.parse(text: text) {
            let place = MapLink.resolve(link)
            guard !Task.isCancelled, token == mine else { return }
            if let place, let lat = place.lat, let lon = place.lon {
                hits = [.match(GeocodeMatch.picked(name: place.name ?? L10n.t("Place from the link"), at: LatLon(lat: lat, lon: lon)))]
                errorMessage = nil
                searched = key
                return
            }
            if let name = place?.name ?? link.name, name != text { query = name }
        }

        let near = SearchBias.position(for: query, location: location)
        let transit: Result<[GeocodeMatch], Error>
        do {
            transit = .success(try await Self.transit(query, near: near, scope: scope))
        } catch {
            transit = .failure(error)
        }
        guard !Task.isCancelled, token == mine else { return }

        switch transit {
        case .success(let found):
            hits = PlaceSearchRanking.order(transit: SearchBias.combine(found, [], query: query, limit: 40),
                                            suggestions: [], query: query, scope: scope, near: near)
            errorMessage = nil
            searched = key
        case .failure(let error):
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            hits = []
            errorMessage = error.localizedDescription
        }
    }

    /// Stops (and for Transitous-only searches its addresses and places), with a wider second
    /// search when nothing near you carries every word (a big street across town).
    private static func transit(_ text: String, near: LatLon?, scope: PlaceSearchScope) async throws -> [GeocodeMatch] {
        let type = scope.apiType
        // Timetables often write "Friedrichstr.": that spelling finds the stops a full "Friedrichstraße"
        // misses (Berlin, #112). Asked at the same time, for stops only.
        let short: Task<[GeocodeMatch], Never>? = scope == .addresses || scope == .places ? nil
            : SearchBias.abbreviated(text).map { short in
                Task { (try? await TransitousClient.shared.geocode(short, near: near, type: "STOP")) ?? [] }
            }
        var r: [GeocodeMatch]
        do {
            r = try await withTaskCancellationHandler {
                try await TransitousClient.shared.geocode(text, near: near, type: type)
            } onCancel: { short?.cancel() }
        } catch {
            short?.cancel()
            throw error
        }
        if let short { r = SearchBias.adding(await short.value, to: r) }
        if near != nil, SearchBias.needsWiderSearch(text, results: r),
           let wide = try? await TransitousClient.shared.geocode(text, near: nil, type: type) {
            r = SearchBias.merge(r, wide.filter { !SearchBias.needsWiderSearch(text, results: [$0]) })
        }
        return r
    }

    /// The place behind a suggestion. Every hit of the map's search already has coordinates, so no
    /// suggestion is made any more; one that still arrives cannot be looked up.
    func resolve(_ s: PlaceSuggestion) async -> GeocodeMatch? {
        errorMessage = L10n.t("No matches.")
        return nil
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Loads the live times of the trip on screen: at once when the live trip opens or the app comes
/// back, then every 30 s while it stays open. The app's own loop does it only every one to two
/// minutes while riding, and a failed load used to leave the old times without a word.
@MainActor @Observable
final class LiveTripRefresher {
    static let interval: TimeInterval = 30
    /// The last load that failed after the last good one; nil when the last one worked.
    private(set) var failedAt: Date?
    private(set) var isLoading = false

    /// Runs until the task is cancelled (screen closed, app in the background) or the trip is over.
    func run(tripId: String, trips: TripStore) async {
        while !Task.isCancelled {
            guard let trip = trips.trip(tripId), trip.itinerary.endTime.addingTimeInterval(15 * 60) > .now else { return }
            // Just loaded by the app's own loop: no second request for the same times.
            if Date().timeIntervalSince(trip.refreshedAt ?? .distantPast) >= Self.interval - 5 {
                await refresh(trip, in: trips)
            }
            try? await Task.sleep(for: .seconds(Energy.interval(Self.interval)))
        }
    }

    /// Loads now (also on a tap on the line). Reminders, change alerts and the Live Activity follow.
    func refresh(_ trip: SavedTrip, in trips: TripStore) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await TripRefreshCoordinator.shared.refresh(route: trip.itinerary)
            failedAt = nil
            if trips.update(trip.id, with: fresh, replacing: trip.itinerary), let updated = trips.trip(trip.id) {
                await TripSession.follow(trip, to: updated)
            }
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { return }
            failedAt = .now
        }
    }
}

/// One small line over the stage card: how current the times are. Green while live, grey for
/// timetable times, orange when they are old or could not be loaded. A tap loads them again.
struct LiveFreshnessLine: View {
    let freshness: LiveGlance.Freshness
    let isLoading: Bool
    let onRefresh: () -> Void

    static let height: CGFloat = 22

    var body: some View {
        Button(action: onRefresh) {
            HStack(spacing: 6) {
                switch freshness {
                case .live, .timetable:
                    Circle().fill(tint).frame(width: 7, height: 7)
                case .stale, .offline:
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2.weight(.bold))
                }
                Text(verbatim: Self.text(freshness)).lineLimit(1).minimumScaleFactor(0.8)
                if isLoading {
                    ProgressView().controlSize(.mini)
                } else if freshness.isProblem {
                    Image(systemName: "arrow.clockwise").font(.caption2.weight(.bold))
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tint)
            .frame(height: Self.height)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        // Centred over the tile pager, whose cards sit in the middle with their neighbours peeking in at
        // both sides; on the leading edge it sat beside the card (feedback on build 156).
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityHint(Text(verbatim: L10n.t("Tap to update now.")))
        .accessibilityIdentifier("liveFreshness")
    }

    private var tint: Color {
        switch freshness {
        case .live: return .live
        case .timetable: return .secondary
        case .stale, .offline: return .delay
        }
    }

    static func text(_ f: LiveGlance.Freshness) -> String {
        switch f {
        case .live(let minutes):
            return minutes < 1 ? L10n.t("Live · updated just now") : L10n.f("Live · updated %lld min ago", minutes)
        case .timetable:
            return L10n.t("Timetable times · no live data")
        case .stale(let since):
            return L10n.f("Not current · as of %@", Fmt.time(since))
        case .offline(let since):
            return L10n.f("No connection · as of %@", Fmt.time(since))
        }
    }
}

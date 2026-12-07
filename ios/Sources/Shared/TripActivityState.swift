// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What a trip's Live Activity and the CarPlay board show: the content of `TripActivityAttributes`. Kept apart from
/// ActivityKit so the Linux core tests and CarPlay's board (no ActivityKit) can read it.
struct TripActivityState: Codable, Hashable {
    /// TripStatus.Phase raw value.
    var phase: String
    var headline: String
    var detail: String
    /// Countdown target (leave, departure or arrival).
    var nextEvent: Date
    var delayMinutes: Int
    var arrival: Date
    var lineName: String?
    var lineColor: String?
    var lineTextColor: String?
    var updatedAt: Date
    /// "Pl. 5" of the departure that matters now (waited for, or the next one).
    var platform: String? = nil
    /// The platform is not the planned one.
    var platformChanged: Bool? = nil
    /// During a ride: the next vehicle ("Then: U3 at 12:45").
    var then: String? = nil
    /// Mode of the step under way (`WALK`, `BUS`, …): the icon in front of the headline.
    var stepMode: String? = nil
    /// Direction of the vehicle that matters now ("Wien Simmering").
    var direction: String? = nil
    /// Start of the trip: with `arrival` it draws the progress bar, which runs on its own without updates.
    var tripStart: Date? = nil
    /// Where the trip ends.
    var destination: String? = nil
    /// Waiting for the vehicle: the stop to get on at. Nil on board.
    var boardAt: String? = nil
    /// When the vehicle that matters leaves (waiting) or arrives (on board).
    var legTime: Date? = nil
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import CoreMotion
import Foundation

/// The motion sensors on board while GPS is gone (#237): how much the phone shakes (accelerometer,
/// no permission needed) and, if Motion & Fitness is allowed, the coprocessor's "in a vehicle" or
/// "not moving". Read a few times a second, kept as one `MotionSample` every three seconds, for
/// the last half hour only and only in memory. Runs only while a started ride has no GPS fix.
@MainActor
final class RideMotion {
    static let shared = RideMotion()

    private let motion = CMMotionManager()
    private let activity = CMMotionActivityManager()
    private(set) var samples: [MotionSample] = []
    private(set) var isRunning = false
    private var magnitudes: [Double] = []
    private var lastActivity: CMMotionActivity?

    /// Readings per second while running (enough for vibration, little battery).
    private static let rate = 10.0
    /// One sample from this many readings (three seconds).
    private static let window = 30
    /// Samples older than this are dropped.
    private static let keep: TimeInterval = 30 * 60

    /// Called with each new sample (on the main actor).
    var onSample: (() -> Void)?

    static var isAvailable: Bool { CMMotionManager().isDeviceMotionAvailable }

    func start() {
        guard !isRunning, motion.isDeviceMotionAvailable else { return }
        isRunning = true
        magnitudes = []
        motion.deviceMotionUpdateInterval = 1 / Self.rate
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.userAcceleration
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            MainActor.assumeIsolated { self?.add(magnitude) }
        }
        // Only with Motion & Fitness already allowed: no permission prompt in the middle of a ride.
        if CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized {
            activity.startActivityUpdates(to: .main) { [weak self] a in
                MainActor.assumeIsolated { self?.lastActivity = a }
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        motion.stopDeviceMotionUpdates()
        activity.stopActivityUpdates()
        lastActivity = nil
        magnitudes = []
    }

    /// Forget the readings (trip ended).
    func reset() {
        stop()
        samples = []
    }

    private func add(_ magnitude: Double) {
        magnitudes.append(magnitude)
        guard magnitudes.count >= Self.window else { return }
        let a = lastActivity
        let state = MotionClassifier.state(automotive: a.map { $0.automotive && $0.confidence != .low },
                                           stationary: a.map { $0.stationary && $0.confidence != .low },
                                           vibration: MotionClassifier.vibration(magnitudes))
        magnitudes = []
        let now = Date()
        samples = (samples + [MotionSample(time: now, state: state)]).filter { now.timeIntervalSince($0.time) <= Self.keep }
        onSample?()
    }
}

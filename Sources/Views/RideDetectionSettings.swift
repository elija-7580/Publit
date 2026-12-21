// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Settings → Travel preferences: optional automatic ride detection (#239), off by default.
struct RideDetectionSettingsSection: View {
    @AppStorage(RideDetection.defaultsKey) private var enabled = false

    var body: some View {
        Section {
            Toggle(L10n.t("Detect rides automatically"), systemImage: "sensor.tag.radiowaves.forward", isOn: Binding(get: { enabled }, set: { on in
                AutoRideDetector.shared.setEnabled(on)
                enabled = on
            }))
            .disabled(!AutoRideDetector.motionAvailable)
            .accessibilityIdentifier("settingDetectRides")
            if enabled, !AutoRideDetector.shared.backgroundAllowed {
                Text(L10n.t("Location is not set to “Always”: Publit checks only when you open it."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } footer: {
            Text(L10n.t("When you set off in a bus or train, Publit suggests following that ride as a Live Trip, without planning it. It uses Motion & Fitness and, to notice it with Publit closed, location “Always” (visits and large moves only, no GPS in the background). With “While using” it checks when you open Publit. Worked out on your iPhone; nothing is recorded."))
            + Text(verbatim: " ")
            + Text(L10n.t("To find the ride, Publit asks the timetable server for departures near a rounded position (about 100 m), as for Nearby."))
        }
    }
}
